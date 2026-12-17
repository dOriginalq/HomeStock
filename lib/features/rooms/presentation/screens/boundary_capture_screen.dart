import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/config/repository_providers.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/services/location_service.dart';
import '../../../../core/services/permission_service.dart';
import '../../../../core/services/spatial_service.dart';
import '../../domain/entities/boundary_point.dart';
import '../../domain/entities/room_boundary.dart';
import '../../../home/presentation/controllers/home_controller.dart';

enum _CaptureMode { precisionGrid, gpsWalk }

/// Screen allowing the user to map a room's physical boundary with either:
/// - **0.1m Precision Grid Mode**: Anchors the room to the phone's real GPS
///   position, then lets the user tap/drag corners on a scaled 1m blueprint
///   grid (0.1m resolution — supports corners < 1m apart indoors).
/// - **GPS Walk Mode**: Acquires a short-burst inverse-variance weighted
///   `bestForNavigation` GPS fix at each corner on demand.
class BoundaryCaptureScreen extends ConsumerStatefulWidget {
  const BoundaryCaptureScreen({required this.roomId, super.key});

  final String roomId;

  @override
  ConsumerState<BoundaryCaptureScreen> createState() =>
      _BoundaryCaptureScreenState();
}

class _BoundaryCaptureScreenState extends ConsumerState<BoundaryCaptureScreen> {
  final List<BoundaryPoint> _capturedPoints = [];
  final _locationService =
      const NativeLocationService(allowSimulatedFallback: false);
  final _spatialService = const SpatialService();

  _CaptureMode _mode = _CaptureMode.precisionGrid;
  bool _autoPredictShape = true;
  double _gridSpanMetres = 8.0; // 8m x 8m blueprint canvas (adjustable)

  double? _anchorLat;
  double? _anchorLng;
  double? _anchorGpsAccuracy;
  int? _draggingIndex;

  bool _isCapturing = false;
  bool _isSaving = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _acquireGpsAnchor();
  }

  /// Acquires the real physical GPS anchor for the room once (single-shot).
  Future<void> _acquireGpsAnchor() async {
    setState(() {
      _isCapturing = true;
      _statusMessage = 'Requesting location permission & locking GPS anchor...';
    });

    final permissions = ref.read(permissionServiceProvider);
    final locStatus = await permissions.request(AppPermission.location);
    if (!mounted) return;
    if (locStatus == AppPermissionStatus.permanentlyDenied) {
      setState(() {
        _isCapturing = false;
        _statusMessage =
            'Location permission permanently denied. Enable it in Settings or tap the grid to use local coordinates.';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Location permission is required to lock room GPS coordinates.',
          ),
          action: SnackBarAction(
            label: 'Settings',
            onPressed: () => permissions.openSettings(),
          ),
        ),
      );
      return;
    }

    final result = await _locationService.getCurrentLocation(
      index: 0,
      pointId: 'anchor-${widget.roomId}',
    );

    if (!mounted) return;
    setState(() => _isCapturing = false);

    result.when(
      success: (point) {
        setState(() {
          _anchorLat = point.latitude;
          _anchorLng = point.longitude;
          _anchorGpsAccuracy = point.accuracyMetres;
          _statusMessage =
              'GPS anchor locked (${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}). '
              'Tap the grid to place corners at 0.1m precision.';
        });
      },
      failure: (failure) {
        setState(() {
          _statusMessage =
              'GPS anchor unavailable (${failure.message}). You can retry or tap grid to use local coordinates.';
        });
      },
    );
  }

  Future<void> _markCurrentCornerGps() async {
    setState(() {
      _isCapturing = true;
      _statusMessage = 'Averaging high-accuracy GPS samples (~2.5s)...';
    });

    final nextIndex = _capturedPoints.length;
    final result = await _locationService.getCurrentLocation(
      index: nextIndex,
      pointId: 'bp-${widget.roomId}-$nextIndex',
    );

    if (!mounted) return;
    setState(() => _isCapturing = false);

    result.when(
      success: (point) {
        setState(() {
          _anchorLat ??= point.latitude;
          _anchorLng ??= point.longitude;
          _anchorGpsAccuracy ??= point.accuracyMetres;
          _capturedPoints.add(point);
          _statusMessage =
              'Corner ${point.index + 1} captured (Weighted GPS ±${point.accuracyMetres?.toStringAsFixed(1) ?? "?"}m)';
        });
      },
      failure: (failure) {
        setState(() => _statusMessage = 'Error: ${failure.message}');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(failure.message),
            backgroundColor: AppColors.error,
          ),
        );
      },
    );
  }

  /// Converts a local canvas tap/drag [localPos] on a [canvasSize] blueprint
  /// into a real WGS-84 [BoundaryPoint] snapped to 0.1m precision relative to
  /// the room's GPS anchor.
  BoundaryPoint _canvasOffsetToPoint({
    required Offset localPos,
    required Size canvasSize,
    required int index,
    String? existingId,
  }) {
    final anchorLat = _anchorLat ?? 0.0;
    final anchorLng = _anchorLng ?? 0.0;

    final minDim = math.min(canvasSize.width, canvasSize.height);
    final pixelsPerMetre = minDim / _gridSpanMetres;

    // Centre of canvas = (0m, 0m) at the GPS anchor
    final rawDx = (localPos.dx - canvasSize.width / 2) / pixelsPerMetre;
    final rawDy = (canvasSize.height / 2 - localPos.dy) / pixelsPerMetre;

    // Snap to 0.1m (10 cm) increments for clean architectural edges
    final dxMetres = (rawDx * 10).round() / 10.0;
    final dyMetres = (rawDy * 10).round() / 10.0;

    final (lat, lng) = _spatialService.offsetCoordinateByMetres(
      anchorLat: anchorLat,
      anchorLng: anchorLng,
      dxMetres: dxMetres,
      dyMetres: dyMetres,
    );

    return BoundaryPoint(
      id: existingId ?? 'bp-${widget.roomId}-$index-${DateTime.now().millisecondsSinceEpoch}',
      latitude: lat,
      longitude: lng,
      accuracyMetres: 0.1,
      index: index,
      capturedAt: DateTime.now(),
    );
  }

  Offset _pointToCanvasOffset(BoundaryPoint p, Size canvasSize) {
    final anchorLat = _anchorLat ?? _capturedPoints.first.latitude;
    final anchorLng = _anchorLng ?? _capturedPoints.first.longitude;
    final (dx, dy) = _spatialService.coordinateToLocalMetres(
      anchorLat: anchorLat,
      anchorLng: anchorLng,
      latitude: p.latitude,
      longitude: p.longitude,
    );
    final minDim = math.min(canvasSize.width, canvasSize.height);
    final pixelsPerMetre = minDim / _gridSpanMetres;
    return Offset(
      canvasSize.width / 2 + dx * pixelsPerMetre,
      canvasSize.height / 2 - dy * pixelsPerMetre,
    );
  }

  void _handleCanvasTap(Offset localPos, Size canvasSize) {
    if (_mode != _CaptureMode.precisionGrid) return;
    final idx = _capturedPoints.length;
    final pt = _canvasOffsetToPoint(
      localPos: localPos,
      canvasSize: canvasSize,
      index: idx,
    );
    setState(() {
      _capturedPoints.add(pt);
      _statusMessage = 'Placed Corner ${idx + 1} (±0.1m local precision). Drag any corner to fine-tune.';
    });
  }

  void _handlePanStart(Offset localPos, Size canvasSize) {
    if (_mode != _CaptureMode.precisionGrid || _capturedPoints.isEmpty) return;
    int? closestIdx;
    double closestDist = 28.0; // touch hit radius in px
    for (var i = 0; i < _capturedPoints.length; i++) {
      final ptOffset = _pointToCanvasOffset(_capturedPoints[i], canvasSize);
      final d = (ptOffset - localPos).distance;
      if (d < closestDist) {
        closestDist = d;
        closestIdx = i;
      }
    }
    _draggingIndex = closestIdx;
  }

  void _handlePanUpdate(Offset localPos, Size canvasSize) {
    final idx = _draggingIndex;
    if (idx == null || idx >= _capturedPoints.length) return;
    final clamped = Offset(
      localPos.dx.clamp(12.0, canvasSize.width - 12.0),
      localPos.dy.clamp(12.0, canvasSize.height - 12.0),
    );
    final updated = _canvasOffsetToPoint(
      localPos: clamped,
      canvasSize: canvasSize,
      index: idx,
      existingId: _capturedPoints[idx].id,
    );
    setState(() {
      _capturedPoints[idx] = updated;
    });
  }

  void _handlePanEnd() {
    _draggingIndex = null;
  }

  void _undoLastPoint() {
    if (_capturedPoints.isNotEmpty) {
      setState(() {
        final removed = _capturedPoints.removeLast();
        _statusMessage = 'Removed Corner ${removed.index + 1}';
      });
    }
  }

  void _resetPoints() {
    setState(() {
      _capturedPoints.clear();
      _statusMessage = _mode == _CaptureMode.precisionGrid
          ? 'Cleared. Tap the blueprint grid to place Corner 1.'
          : 'Cleared. Walk to Corner 1 and tap Mark Corner.';
    });
  }

  Future<void> _finishBoundary() async {
    if (_capturedPoints.length < 3) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content:
              Text('At least 3 corners are required to construct a room polygon.'),
        ),
      );
      return;
    }

    final orderedPoints = _autoPredictShape
        ? _spatialService.predictRoomShape(_capturedPoints).points
        : _spatialService.orderVerticesCounterClockwise(_capturedPoints);

    final boundary = RoomBoundary(
      roomId: widget.roomId,
      points: orderedPoints,
      capturedAt: DateTime.now(),
      isComplete: true,
    );

    final validation = _spatialService.validateBoundary(boundary);
    if (validation.isFailure) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${validation.failureOrNull?.message ?? "Invalid polygon"} '
            'Tip: Spread corners apart or use "Snap Rect".',
          ),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    final roomRepo = ref.read(roomRepositoryProvider);
    final homeId = ref.read(activeHomeIdProvider);
    final result = await roomRepo.saveRoomBoundary(
      homeId: homeId,
      roomId: widget.roomId,
      points: orderedPoints,
    );
    if (!mounted) return;
    setState(() => _isSaving = false);

    result.when(
      success: (room) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Boundary saved for ${room.name}!'),
            backgroundColor: AppColors.success,
          ),
        );
        context.pop();
      },
      failure: (failure) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(failure.message),
            backgroundColor: AppColors.error,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final pointCount = _capturedPoints.length;
    final canFinish = pointCount >= 3;
    final prediction = pointCount >= 3
        ? _spatialService.predictRoomShape(_capturedPoints)
        : null;
    final previewPoints = pointCount >= 3
        ? (_autoPredictShape
            ? prediction!.points
            : _spatialService.orderVerticesCounterClockwise(_capturedPoints))
        : _capturedPoints;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Map Room Boundary'),
        actions: [
          if (pointCount >= 3)
            TextButton.icon(
              onPressed: () =>
                  setState(() => _autoPredictShape = !_autoPredictShape),
              icon: Icon(
                _autoPredictShape
                    ? Icons.auto_fix_high_rounded
                    : Icons.auto_fix_off_rounded,
                size: 18,
              ),
              label: Text(_autoPredictShape ? 'Auto-Shape' : 'Raw'),
            ),
          if (pointCount > 0)
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              tooltip: 'Reset Points',
              onPressed: _resetPoints,
            ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Mode Toggle: 0.1m Precision Grid vs GPS Walk
              Row(
                children: [
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('0.1m Precision Grid')),
                      selected: _mode == _CaptureMode.precisionGrid,
                      onSelected: (_) => setState(
                        () => _mode = _CaptureMode.precisionGrid,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('GPS Walk (Weighted)')),
                      selected: _mode == _CaptureMode.gpsWalk,
                      onSelected: (_) => setState(
                        () => _mode = _CaptureMode.gpsWalk,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Live 2D Blueprint Outline Preview Canvas (interactive in Precision Grid mode!)
              Container(
                height: 240,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: const Color(0xFFFBFDFB),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFFD8EAD9), width: 1.5),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final canvasSize = Size(
                        constraints.maxWidth,
                        constraints.maxHeight,
                      );
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (details) =>
                            _handleCanvasTap(details.localPosition, canvasSize),
                        onPanStart: (details) =>
                            _handlePanStart(details.localPosition, canvasSize),
                        onPanUpdate: (details) =>
                            _handlePanUpdate(details.localPosition, canvasSize),
                        onPanEnd: (_) => _handlePanEnd(),
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: CustomPaint(
                                painter: _LiveBoundaryPreviewPainter(
                                  points: _mode == _CaptureMode.precisionGrid
                                      ? _capturedPoints
                                      : previewPoints,
                                  orderedPolygon: previewPoints,
                                  spatialService: _spatialService,
                                  useMetricGrid:
                                      _mode == _CaptureMode.precisionGrid,
                                  gridSpanMetres: _gridSpanMetres,
                                  anchorLat: _anchorLat ??
                                      (_capturedPoints.isNotEmpty
                                          ? _capturedPoints.first.latitude
                                          : 0.0),
                                  anchorLng: _anchorLng ??
                                      (_capturedPoints.isNotEmpty
                                          ? _capturedPoints.first.longitude
                                          : 0.0),
                                ),
                              ),
                            ),

                            if (pointCount == 0)
                              Center(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xE6FFFFFF),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    _mode == _CaptureMode.precisionGrid
                                        ? 'Tap anywhere on the 1m grid to place corners\n(0.1m precision • drag handles to adjust)'
                                        : 'Walk to Corner 1 and tap "Mark Corner 1"',
                                    textAlign: TextAlign.center,
                                    style: AppTypography.bodySmall.copyWith(
                                      color: AppColors.textSecondary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),

                            // Top-left live metrics badge
                            Positioned(
                              top: 8,
                              left: 10,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xEBFFFFFF),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: const Color(0xFFD3EDD5),
                                  ),
                                ),
                                child: Text(
                                  pointCount < 3
                                      ? '1 square = 1m  •  $pointCount/3+ corners'
                                      : '${_autoPredictShape && prediction != null ? "${prediction.shapeLabel} • " : ""}'
                                          '${_spatialService.polygonAreaMetres(previewPoints).toStringAsFixed(1)} m²',
                                  style: AppTypography.labelSmall.copyWith(
                                    color: AppColors.primary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),

                            // Bottom-right grid scale selector in Precision Grid mode
                            if (_mode == _CaptureMode.precisionGrid)
                              Positioned(
                                bottom: 8,
                                right: 10,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xEBFFFFFF),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: const Color(0xFFD3EDD5),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [4.0, 8.0, 14.0].map((span) {
                                      final sel = _gridSpanMetres == span;
                                      return InkWell(
                                        onTap: () => setState(
                                          () => _gridSpanMetres = span,
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 3,
                                          ),
                                          child: Text(
                                            '${span.toInt()}m',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: sel
                                                  ? FontWeight.w800
                                                  : FontWeight.w500,
                                              color: sel
                                                  ? AppColors.primary
                                                  : AppColors.textTertiary,
                                            ),
                                          ),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 10),

              // Header & Undo
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Captured Corners ($pointCount)',
                    style: AppTypography.titleSmall.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (pointCount > 0)
                    TextButton.icon(
                      onPressed: _undoLastPoint,
                      icon: const Icon(Icons.undo_rounded, size: 18),
                      label: const Text('Undo Last'),
                    ),
                ],
              ),

              // Points List
              Expanded(
                child: pointCount == 0
                    ? Center(
                        child: Text(
                          _anchorLat != null
                              ? 'Anchored to real GPS (${_anchorLat!.toStringAsFixed(5)}, ${_anchorLng!.toStringAsFixed(5)}, raw GPS ±${_anchorGpsAccuracy?.toStringAsFixed(1) ?? "?"}m).\n'
                                  'Corners placed on the grid have ±0.1m relative precision.'
                              : 'Acquiring GPS anchor...',
                          textAlign: TextAlign.center,
                          style: AppTypography.bodySmall.copyWith(
                            color: AppColors.textTertiary,
                          ),
                        ),
                      )
                    : ListView.builder(
                        itemCount: _capturedPoints.length,
                        itemBuilder: (context, index) {
                          final p = _capturedPoints[index];
                          return Card(
                            margin: const EdgeInsets.only(bottom: 6),
                            child: ListTile(
                              dense: true,
                              leading: CircleAvatar(
                                radius: 14,
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.white,
                                child: Text(
                                  '${index + 1}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                              title: Text(
                                'Corner ${index + 1}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                              subtitle: Text(
                                'Lat: ${p.latitude.toStringAsFixed(6)}, Lng: ${p.longitude.toStringAsFixed(6)} (±${p.accuracyMetres?.toStringAsFixed(1) ?? "?"}m)',
                                style: const TextStyle(fontSize: 11),
                              ),
                              trailing: const Icon(
                                Icons.check_circle_rounded,
                                color: AppColors.primary,
                                size: 18,
                              ),
                            ),
                          );
                        },
                      ),
              ),

              if (_statusMessage != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    _statusMessage!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.textSecondary,
                      fontStyle: FontStyle.italic,
                      fontSize: 11,
                    ),
                  ),
                ),

              // Action Buttons
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: ElevatedButton.icon(
                      onPressed: _isCapturing
                          ? null
                          : (_mode == _CaptureMode.gpsWalk
                              ? _markCurrentCornerGps
                              : _acquireGpsAnchor),
                      icon: _isCapturing
                          ? const SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2,
                              ),
                            )
                          : Icon(
                              _mode == _CaptureMode.gpsWalk
                                  ? Icons.add_location_alt_rounded
                                  : Icons.my_location_rounded,
                            ),
                      label: Text(
                        _isCapturing
                            ? 'Averaging GPS...'
                            : (_mode == _CaptureMode.gpsWalk
                                ? 'Mark Corner ${pointCount + 1}'
                                : 'Refresh GPS Anchor'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: OutlinedButton.icon(
                      onPressed: canFinish && !_isSaving ? _finishBoundary : null,
                      icon: _isSaving
                          ? const SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.done_all_rounded),
                      label: const Text('Save'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Live CustomPainter drawing the 1m scaled blueprint grid, closed green room
/// polygon, exact wall lengths in metres, and numbered draggable corner pins.
class _LiveBoundaryPreviewPainter extends CustomPainter {
  _LiveBoundaryPreviewPainter({
    required this.points,
    required this.orderedPolygon,
    required this.spatialService,
    required this.useMetricGrid,
    required this.gridSpanMetres,
    required this.anchorLat,
    required this.anchorLng,
  });

  final List<BoundaryPoint> points;
  final List<BoundaryPoint> orderedPolygon;
  final SpatialService spatialService;
  final bool useMetricGrid;
  final double gridSpanMetres;
  final double anchorLat;
  final double anchorLng;

  Offset _toMetricOffset(BoundaryPoint p, Size size) {
    final (dx, dy) = spatialService.coordinateToLocalMetres(
      anchorLat: anchorLat,
      anchorLng: anchorLng,
      latitude: p.latitude,
      longitude: p.longitude,
    );
    final minDim = math.min(size.width, size.height);
    final ppm = minDim / gridSpanMetres;
    return Offset(size.width / 2 + dx * ppm, size.height / 2 - dy * ppm);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final minDim = math.min(size.width, size.height);
    final step = useMetricGrid ? (minDim / gridSpanMetres) : 28.0;

    // 1. Blueprint 1m grid centered at canvas midpoint
    final gridPaint = Paint()
      ..color = const Color(0xFFE6F0E7)
      ..strokeWidth = 1.0;
    final cx = size.width / 2;
    final cy = size.height / 2;

    for (double x = cx; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double x = cx - step; x > 0; x -= step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = cy; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    for (double y = cy - step; y > 0; y -= step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // Subtle anchor crosshair at center
    if (useMetricGrid) {
      final crossPaint = Paint()
        ..color = const Color(0x552E7D32)
        ..strokeWidth = 1.2;
      canvas.drawLine(Offset(cx - 8, cy), Offset(cx + 8, cy), crossPaint);
      canvas.drawLine(Offset(cx, cy - 8), Offset(cx, cy + 8), crossPaint);
    }

    if (points.isEmpty) return;

    final List<Offset> polyOffsets;
    final List<BoundaryPoint> polySource;

    if (useMetricGrid) {
      polySource = orderedPolygon.length >= 3 ? orderedPolygon : points;
      polyOffsets = polySource.map((p) => _toMetricOffset(p, size)).toList();
    } else {
      polySource = orderedPolygon.length >= 3 ? orderedPolygon : points;
      final norm = spatialService.normaliseAspectPreserving(
        points: polySource,
        canvasWidth: size.width,
        canvasHeight: size.height,
        paddingFraction: 0.22,
      );
      polyOffsets = norm.map((pt) => Offset(pt.$1, pt.$2)).toList();
    }

    final strokePaint = Paint()
      ..color = const Color(0xFF2E7D32)
      ..strokeWidth = 3.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (polyOffsets.length >= 3) {
      final path = Path()..moveTo(polyOffsets.first.dx, polyOffsets.first.dy);
      for (var i = 1; i < polyOffsets.length; i++) {
        path.lineTo(polyOffsets[i].dx, polyOffsets[i].dy);
      }
      path.close();

      canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0xFFEDF7EE)
          ..style = PaintingStyle.fill,
      );
      canvas.drawPath(path, strokePaint);
    } else if (polyOffsets.length == 2) {
      canvas.drawLine(polyOffsets[0], polyOffsets[1], strokePaint);
    }

    // Wall edge length labels in metres
    final edgeCount = polyOffsets.length >= 3
        ? polyOffsets.length
        : (polyOffsets.length == 2 ? 1 : 0);
    for (var i = 0; i < edgeCount; i++) {
      final next = (i + 1) % polyOffsets.length;
      final distM = spatialService.distanceMetres(
        lat1: polySource[i].latitude,
        lng1: polySource[i].longitude,
        lat2: polySource[next].latitude,
        lng2: polySource[next].longitude,
      );
      final mid = Offset(
        (polyOffsets[i].dx + polyOffsets[next].dx) / 2,
        (polyOffsets[i].dy + polyOffsets[next].dy) / 2,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: '${distM.toStringAsFixed(1)}m',
          style: const TextStyle(
            color: Color(0xFF1B5E20),
            fontSize: 10,
            fontWeight: FontWeight.w700,
            backgroundColor: Color(0xDDFFFFFF),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(mid.dx - tp.width / 2, mid.dy - tp.height / 2));
    }

    // Numbered corner handles
    final fillCircle = Paint()
      ..color = const Color(0xFF2E7D32)
      ..style = PaintingStyle.fill;
    final borderCircle = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;

    final handleOffsets = useMetricGrid
        ? points.map((p) => _toMetricOffset(p, size)).toList()
        : polyOffsets;

    for (var i = 0; i < handleOffsets.length; i++) {
      canvas.drawCircle(handleOffsets[i], 10, fillCircle);
      canvas.drawCircle(handleOffsets[i], 10, borderCircle);

      final numTp = TextPainter(
        text: TextSpan(
          text: '${i + 1}',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 10,
            fontWeight: FontWeight.w800,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      numTp.paint(
        canvas,
        Offset(
          handleOffsets[i].dx - numTp.width / 2,
          handleOffsets[i].dy - numTp.height / 2,
        ),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LiveBoundaryPreviewPainter oldDelegate) => true;
}
