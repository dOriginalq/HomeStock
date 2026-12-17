import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart' as ph;

/// Logical permissions required by HomeStock features.
enum AppPermission {
  /// Required for QR code scanning and capturing item photos.
  camera,

  /// Required for on-demand GPS room boundary capture & storage positioning.
  location,

  /// Required for selecting/saving item photos and opening exported QR PDFs.
  photos,
}

/// Platform-agnostic permission status returned by [PermissionService].
enum AppPermissionStatus {
  granted,
  denied,
  permanentlyDenied,
  restricted,
  unavailable,
}

/// Domain-isolated contract for runtime device permission requests.
///
/// Wraps `permission_handler` behind a clean interface so widgets and
/// controllers remain testable without platform channels.
abstract interface class PermissionService {
  /// Checks the current status of [permission] without prompting the user.
  Future<AppPermissionStatus> check(AppPermission permission);

  /// Requests [permission] from the OS if not already granted.
  Future<AppPermissionStatus> request(AppPermission permission);

  /// Requests all core permissions needed by HomeStock (camera, location, photos).
  Future<Map<AppPermission, AppPermissionStatus>> requestAllRequired();

  /// Opens the OS application settings screen (useful when permanently denied).
  Future<bool> openSettings();
}

/// Native implementation backed by `permission_handler`.
class NativePermissionService implements PermissionService {
  const NativePermissionService();

  bool get _isMobilePlatform {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  ph.Permission _toPlatformPermission(AppPermission permission) {
    switch (permission) {
      case AppPermission.camera:
        return ph.Permission.camera;
      case AppPermission.location:
        return ph.Permission.locationWhenInUse;
      case AppPermission.photos:
        return ph.Permission.photos;
    }
  }

  AppPermissionStatus _mapStatus(ph.PermissionStatus status) {
    if (status.isGranted || status.isLimited || status.isProvisional) {
      return AppPermissionStatus.granted;
    }
    if (status.isPermanentlyDenied) {
      return AppPermissionStatus.permanentlyDenied;
    }
    if (status.isRestricted) {
      return AppPermissionStatus.restricted;
    }
    return AppPermissionStatus.denied;
  }

  @override
  Future<AppPermissionStatus> check(AppPermission permission) async {
    if (!_isMobilePlatform) return AppPermissionStatus.granted;
    try {
      final status = await _toPlatformPermission(permission).status;
      return _mapStatus(status);
    } catch (_) {
      return AppPermissionStatus.unavailable;
    }
  }

  @override
  Future<AppPermissionStatus> request(AppPermission permission) async {
    if (!_isMobilePlatform) return AppPermissionStatus.granted;
    try {
      final target = _toPlatformPermission(permission);
      final current = await target.status;
      if (current.isGranted || current.isLimited || current.isProvisional) {
        return AppPermissionStatus.granted;
      }
      final updated = await target.request();
      return _mapStatus(updated);
    } catch (_) {
      return AppPermissionStatus.unavailable;
    }
  }

  @override
  Future<Map<AppPermission, AppPermissionStatus>> requestAllRequired() async {
    if (!_isMobilePlatform) {
      return const {
        AppPermission.camera: AppPermissionStatus.granted,
        AppPermission.location: AppPermissionStatus.granted,
        AppPermission.photos: AppPermissionStatus.granted,
      };
    }

    try {
      final results = await <ph.Permission>[
        ph.Permission.camera,
        ph.Permission.locationWhenInUse,
        ph.Permission.photos,
      ].request();

      return {
        AppPermission.camera: _mapStatus(
          results[ph.Permission.camera] ?? ph.PermissionStatus.denied,
        ),
        AppPermission.location: _mapStatus(
          results[ph.Permission.locationWhenInUse] ?? ph.PermissionStatus.denied,
        ),
        AppPermission.photos: _mapStatus(
          results[ph.Permission.photos] ?? ph.PermissionStatus.denied,
        ),
      };
    } catch (_) {
      return const {
        AppPermission.camera: AppPermissionStatus.unavailable,
        AppPermission.location: AppPermissionStatus.unavailable,
        AppPermission.photos: AppPermissionStatus.unavailable,
      };
    }
  }

  @override
  Future<bool> openSettings() async {
    if (!_isMobilePlatform) return false;
    try {
      return await ph.openAppSettings();
    } catch (_) {
      return false;
    }
  }
}

/// Global Riverpod provider for [PermissionService].
final permissionServiceProvider = Provider<PermissionService>(
  (ref) => const NativePermissionService(),
);
