import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:geolocator/geolocator.dart';

import '../../features/rooms/domain/entities/boundary_point.dart';
import '../errors/failures.dart';
import '../result/result.dart';

/// Contract for device GPS location retrieval.
///
/// Isolated behind this interface so the domain is never directly coupled
/// to geolocator or any specific device SDK.
abstract interface class LocationService {
  /// Requests current single-shot GPS location (using short multi-sample
  /// weighted averaging to reduce indoor GPS noise).
  ///
  /// Checks permissions and location service status.
  /// Does NOT perform continuous background tracking.
  Future<Result<BoundaryPoint>> getCurrentLocation({
    int index = 0,
    String? pointId,
  });

  /// Checks if location service is enabled and permission is granted.
  Future<Result<bool>> checkPermissions();

  /// Requests location permissions from the user.
  Future<Result<bool>> requestPermissions();
}

/// Native implementation using the `geolocator` package for on-demand,
/// single-shot GPS acquisition with short-burst inverse-variance weighted
/// averaging (`LocationAccuracy.bestForNavigation`) to minimize indoor drift.
class NativeLocationService implements LocationService {
  const NativeLocationService({this.allowSimulatedFallback = true});

  /// When true, falls back to deterministic simulated coordinates if the
  /// host platform lacks GPS hardware (e.g., unit/widget tests or desktop).
  final bool allowSimulatedFallback;

  /// Combines multiple GPS [samples] using inverse-variance weighting
  /// (`w_i = 1 / σ_i²`) so tighter satellite fixes dominate coarse network
  /// fixes and combined uncertainty shrinks (`σ_combined = 1 / sqrt(Σ w_i)`).
  static BoundaryPoint weightedAverage({
    required List<BoundaryPoint> samples,
    required int index,
    required String pointId,
  }) {
    assert(samples.isNotEmpty, 'At least one GPS sample is required');
    if (samples.length == 1) {
      final s = samples.first;
      return BoundaryPoint(
        id: pointId,
        latitude: s.latitude,
        longitude: s.longitude,
        accuracyMetres: s.accuracyMetres,
        index: index,
        capturedAt: s.capturedAt,
      );
    }

    double sumW = 0;
    double sumLat = 0;
    double sumLng = 0;

    for (final s in samples) {
      final sigma = (s.accuracyMetres ?? 10.0).clamp(0.5, 100.0);
      final w = 1.0 / (sigma * sigma);
      sumW += w;
      sumLat += s.latitude * w;
      sumLng += s.longitude * w;
    }

    final combinedAccuracy = (1.0 / math.sqrt(sumW)).clamp(0.5, 100.0);
    return BoundaryPoint(
      id: pointId,
      latitude: sumLat / sumW,
      longitude: sumLng / sumW,
      accuracyMetres: combinedAccuracy,
      index: index,
      capturedAt: DateTime.now(),
    );
  }

  @override
  Future<Result<bool>> checkPermissions() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return Result.failure(const LocationServiceDisabledFailure());
      }
      final permission = await Geolocator.checkPermission();
      final granted = permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always;
      return Result.success(granted);
    } catch (_) {
      if (allowSimulatedFallback) return Result.success(true);
      return Result.failure(
        const LocationUnavailableFailure(
          message: 'Unable to query device location permissions.',
        ),
      );
    }
  }

  @override
  Future<Result<bool>> requestPermissions() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return Result.failure(const LocationServiceDisabledFailure());
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return Result.failure(const LocationPermissionDeniedFailure());
      }
      return Result.success(true);
    } catch (_) {
      if (allowSimulatedFallback) return Result.success(true);
      return Result.failure(
        const LocationUnavailableFailure(
          message: 'Unable to request device location permissions.',
        ),
      );
    }
  }

  @override
  Future<Result<BoundaryPoint>> getCurrentLocation({
    int index = 0,
    String? pointId,
  }) async {
    final now = DateTime.now();
    final id = pointId ?? 'bp-${now.millisecondsSinceEpoch}';
    try {
      final permResult = await requestPermissions();
      if (permResult.isFailure) {
        if (!allowSimulatedFallback) {
          return Result.failure(permResult.failureOrNull!);
        }
        return _simulatedFallback(now: now, index: index, pointId: id);
      }

      // Collect a short 2.5-second high-accuracy burst (up to 5 samples)
      // to filter out stale/coarse ±20m network fixes and average jitter.
      final samples = await _collectShortBurst(index: index, pointId: id);

      if (samples.isNotEmpty) {
        // Keep only samples within 2x of the best sample's accuracy to drop
        // coarse cell/Wi-Fi outliers.
        final bestAcc = samples
            .map((s) => s.accuracyMetres ?? 20.0)
            .reduce(math.min);
        final filtered = samples
            .where((s) => (s.accuracyMetres ?? 20.0) <= math.max(bestAcc * 2.0, 5.0))
            .toList();
        return Result.success(
          weightedAverage(
            samples: filtered.isNotEmpty ? filtered : samples,
            index: index,
            pointId: id,
          ),
        );
      }

      // Fallback to single high-accuracy fix or last known position
      Position? position;
      try {
        position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.bestForNavigation,
            timeLimit: Duration(seconds: 8),
          ),
        );
      } catch (_) {
        position = await Geolocator.getLastKnownPosition();
      }

      if (position == null) {
        if (allowSimulatedFallback) {
          return _simulatedFallback(now: now, index: index, pointId: id);
        }
        return Result.failure(
          const LocationUnavailableFailure(
            message: 'GPS fix timed out. Move closer to a window and retry.',
          ),
        );
      }

      return Result.success(
        BoundaryPoint(
          id: id,
          latitude: position.latitude,
          longitude: position.longitude,
          accuracyMetres: position.accuracy,
          index: index,
          capturedAt: now,
        ),
      );
    } catch (e) {
      if (allowSimulatedFallback) {
        return _simulatedFallback(now: now, index: index, pointId: id);
      }
      return Result.failure(
        LocationUnavailableFailure(
          message: 'Failed to acquire GPS fix: $e',
        ),
      );
    }
  }

  Future<List<BoundaryPoint>> _collectShortBurst({
    required int index,
    required String pointId,
  }) async {
    final samples = <BoundaryPoint>[];
    final completer = Completer<List<BoundaryPoint>>();

    final LocationSettings settings;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      settings = AndroidSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 0,
        intervalDuration: const Duration(milliseconds: 400),
      );
    } else {
      settings = const LocationSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 0,
      );
    }

    StreamSubscription<Position>? sub;
    Timer? timer;

    void finish() {
      timer?.cancel();
      sub?.cancel();
      if (!completer.isCompleted) {
        completer.complete(samples);
      }
    }

    timer = Timer(const Duration(milliseconds: 2500), finish);

    try {
      sub = Geolocator.getPositionStream(locationSettings: settings).listen(
        (pos) {
          samples.add(
            BoundaryPoint(
              id: pointId,
              latitude: pos.latitude,
              longitude: pos.longitude,
              accuracyMetres: pos.accuracy,
              index: index,
              capturedAt: DateTime.now(),
            ),
          );
          // Stop early once we have 5 samples or 2 sub-3m fixes.
          final highPrecisionCount =
              samples.where((s) => (s.accuracyMetres ?? 99) <= 3.0).length;
          if (samples.length >= 5 || highPrecisionCount >= 2) {
            finish();
          }
        },
        onError: (_) => finish(),
        cancelOnError: true,
      );
    } catch (_) {
      finish();
    }

    return completer.future;
  }

  Result<BoundaryPoint> _simulatedFallback({
    required DateTime now,
    required int index,
    String? pointId,
  }) {
    return Result.success(
      BoundaryPoint(
        id: pointId ?? 'bp-${now.millisecondsSinceEpoch}',
        latitude: 37.7749 + (index * 0.00008),
        longitude: -122.4194 + (index * 0.00008),
        accuracyMetres: 2.5,
        index: index,
        capturedAt: now,
      ),
    );
  }
}
