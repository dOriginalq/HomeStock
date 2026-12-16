import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/services/spatial_service.dart';
import '../../../rooms/domain/entities/boundary_point.dart';
import '../../../rooms/domain/entities/room.dart';

/// Interactive dialog allowing the user to tap or drag the exact spot of a
/// storage unit inside (or outside) the room's 2D boundary polygon, with live
/// Ray-Casting Point-in-Polygon containment verification (`Inside ✓` / `Outside ⚠`).
///
/// Returns the confirmed `(latitude, longitude)` pair, or `null` if cancelled.
Future<(double latitude, double longitude)?> showStoragePositionPickerDialog({
  required BuildContext context,
  required Room room,
  required String storageName,
  required double initialLat,
  required double initialLng,
}) {
  return showDialog<(double, double)>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => _StoragePositionPickerDialog(
      room: room,
      storageName: storageName,
      initialLat: initialLat,
      initialLng: initialLng,
    ),
  );
}

class _StoragePositionPickerDialog extends StatefulWidget {
  const _StoragePositionPickerDialog({
    required this.room,
    required this.storageName,
    required this.initialLat,
    required this.initialLng,
  });

  final Room room;
  final String storageName;
  final double initialLat;
  final double initialLng;

  @override
  State<_StoragePositionPickerDialog> createState() =>
      _StoragePositionPickerDialogState();
}

class _StoragePositionPickerDialogState
    extends State<_StoragePositionPickerDialog> {
  final _spatialService = const SpatialService();
  late double _lat;
  late double _lng;
  late List<BoundaryPoint> _orderedBoundary;

  @override
  void initState() {
    super.initState();
    _orderedBoundary = _spatialService
        .orderVerticesCounterClockwise(widget.room.boundary!.points);
    _lat = widget.initialLat;
    _lng = widget.initialLng;
  }

  bool get _isInside => _spatialService
      .isPointInBoundary(
        latitude: _lat,
        longitude: _lng,
        boundary: widget.room.boundary!,
      )
      .isSuccess;

  void _updateFromCanvas(Offset localPos, Size canvasSize) {
    final coord = _spatialService.canvasToCoordinateAspectPreserving(
      x: localPos.dx.clamp(12.0, canvasSize.width - 12.0),
      y: localPos.dy.clamp(12.0, canvasSize.height - 12.0),
      polygonPoints: _orderedBoundary,
      canvasWidth: canvasSize.width,
      canvasHeight: canvasSize.height,
      paddingFraction: 0.16,
    );
    if (coord != null) {
      setState(() {
        _lat = coord.$1;
        _lng = coord.$2;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final inside = _isInside;

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: Row(
        children: [
          Icon(
            inside ? Icons.check_circle_rounded : Icons.warning_amber_rounded,
            color: inside ? AppColors.primary : AppColors.warning,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Place ${widget.storageName}',
              style: AppTypography.titleMedium.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: inside
                  ? const Color(0xFFEAF7EB)
                  : const Color(0xFFFFF4E5),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: inside
                    ? const Color(0xFFB7DFBA)
                    : const Color(0xFFFFD599),
              ),
            ),
            child: Text(
              inside
                  ? 'Verified INSIDE ${widget.room.name} boundary ✓'
                  : 'OUTSIDE ${widget.room.name} boundary — tap inside the green box',
              style: AppTypography.labelSmall.copyWith(
                color: inside ? AppColors.primary : const Color(0xFF945200),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Tap or drag the pin to the exact wall/spot of "${widget.storageName}" inside ${widget.room.name}.',
            style: AppTypography.bodySmall.copyWith(
              color: AppColors.textSecondary,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 12),

          // Interactive 2D Room Floorplan
          Container(
            height: 220,
            width: double.infinity,
            decoration: BoxDecoration(
              color: const Color(0xFFFBFDFB),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFD8EAD9), width: 1.5),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final canvasSize = Size(
                    constraints.maxWidth,
                    constraints.maxHeight,
                  );
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) =>
                        _updateFromCanvas(d.localPosition, canvasSize),
                    onPanUpdate: (d) =>
                        _updateFromCanvas(d.localPosition, canvasSize),
                    child: CustomPaint(
                      painter: _PinPlacementPainter(
                        orderedBoundary: _orderedBoundary,
                        pinLat: _lat,
                        pinLng: _lng,
                        isInside: inside,
                        storageName: widget.storageName,
                        spatialService: _spatialService,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Lat: ${_lat.toStringAsFixed(6)}, Lng: ${_lng.toStringAsFixed(6)}',
            style: const TextStyle(
              fontSize: 10,
              fontFamily: 'monospace',
              color: AppColors.textTertiary,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton.icon(
          onPressed: () => Navigator.pop(context, (_lat, _lng)),
          icon: const Icon(Icons.check_rounded, size: 18),
          label: const Text('Save Position'),
        ),
      ],
    );
  }
}

class _PinPlacementPainter extends CustomPainter {
  _PinPlacementPainter({
    required this.orderedBoundary,
    required this.pinLat,
    required this.pinLng,
    required this.isInside,
    required this.storageName,
    required this.spatialService,
  });

  final List<BoundaryPoint> orderedBoundary;
  final double pinLat;
  final double pinLng;
  final bool isInside;
  final String storageName;
  final SpatialService spatialService;

  @override
  void paint(Canvas canvas, Size size) {
    // Subtle blueprint grid
    final gridPaint = Paint()
      ..color = const Color(0xFFEDF3ED)
      ..strokeWidth = 1.0;
    for (double x = 24; x < size.width; x += 24) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 24; y < size.height; y += 24) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final normPoly = spatialService.normaliseAspectPreserving(
      points: orderedBoundary,
      canvasWidth: size.width,
      canvasHeight: size.height,
      paddingFraction: 0.16,
    );
    if (normPoly.length < 3) return;

    final offsets = normPoly.map((p) => Offset(p.$1, p.$2)).toList();
    final path = Path()..moveTo(offsets.first.dx, offsets.first.dy);
    for (var i = 1; i < offsets.length; i++) {
      path.lineTo(offsets[i].dx, offsets[i].dy);
    }
    path.close();

    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFFEDF7EE)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.primary
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke,
    );

    for (final c in offsets) {
      canvas.drawCircle(c, 4.5, Paint()..color = Colors.white);
      canvas.drawCircle(
        c,
        4.5,
        Paint()
          ..color = AppColors.primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }

    // Draw shelf pin at exact projected position
    final pinNorm = spatialService.normalisePointAspectPreserving(
      latitude: pinLat,
      longitude: pinLng,
      polygonPoints: orderedBoundary,
      canvasWidth: size.width,
      canvasHeight: size.height,
      paddingFraction: 0.16,
    );
    if (pinNorm != null) {
      final pos = Offset(
        pinNorm.$1.clamp(14.0, size.width - 14.0),
        pinNorm.$2.clamp(14.0, size.height - 14.0),
      );
      final pinColor = isInside ? AppColors.primary : AppColors.error;
      canvas.drawCircle(
        pos,
        16,
        Paint()..color = pinColor.withValues(alpha: 0.2),
      );
      canvas.drawCircle(pos, 9, Paint()..color = pinColor);
      canvas.drawCircle(
        pos,
        9,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PinPlacementPainter oldDelegate) => true;
}
