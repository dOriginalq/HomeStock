import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/constants/route_names.dart';
import '../../../../core/services/spatial_service.dart';
import '../../../rooms/domain/entities/boundary_point.dart';
import '../../../rooms/domain/entities/room.dart';
import '../../../storage/domain/entities/storage_unit.dart';
import '../controllers/home_controller.dart';

/// Interactive spatial map displaying the room's boundary polygon
/// and storage unit markers, strictly matching the visual reference.
///
/// Features:
/// - Clean polygon visualization (green outline, subtle light green fill)
/// - Green circular corner handles
/// - Custom storage marker pins with icons and item count labels
/// - Floating zoom and recenter controls on the left
/// - Floating layers button on the bottom right
/// - Tapping a marker selects it and allows opening details
class RoomMapWidget extends ConsumerStatefulWidget {
  const RoomMapWidget({super.key});

  @override
  ConsumerState<RoomMapWidget> createState() => _RoomMapWidgetState();
}

class _RoomMapWidgetState extends ConsumerState<RoomMapWidget> {
  double _zoomScale = 1.0;
  bool _showSpatialMetrics = false;
  final _spatialService = const SpatialService();

  void _zoomIn() {
    setState(() {
      _zoomScale = (_zoomScale + 0.15).clamp(0.7, 2.0);
    });
  }

  void _zoomOut() {
    setState(() {
      _zoomScale = (_zoomScale - 0.15).clamp(0.7, 2.0);
    });
  }

  void _recenter() {
    setState(() {
      _zoomScale = 1.0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(homeControllerProvider);
    final room = state.selectedRoom;
    final storageUnits = state.storageUnits;

    return Container(
      height: 380,
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFFFBFDFB),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFEEF2EE), width: 1.5),
        boxShadow: const [
          BoxShadow(
            color: Color(0x06000000),
            blurRadius: 16,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: room == null || !room.hasBoundary
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.crop_free_rounded,
                        size: 52,
                        color: AppColors.primary,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        room == null
                            ? 'No Room Mapped Yet'
                            : '${room.name} Has No Boundary Yet',
                        textAlign: TextAlign.center,
                        style: AppTypography.titleMedium.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        room == null
                            ? 'Create a room and walk its corners with GPS to draw its real spatial boundary.'
                            : 'Walk the corners of ${room.name} with GPS to map its real room polygon.',
                        textAlign: TextAlign.center,
                        style: AppTypography.bodySmall.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton.icon(
                        onPressed: () {
                          if (room == null) {
                            context.push(RouteNames.addRoom);
                          } else {
                            context.push(
                              '${RouteNames.addRoom}/boundary',
                              extra: room.id,
                            );
                          }
                        },
                        icon: const Icon(Icons.add_location_alt_rounded, size: 18),
                        label: Text(
                          room == null ? 'Add First Room' : 'Map Boundary with GPS',
                        ),
                      ),
                    ],
                  ),
                ),
              )
            : LayoutBuilder(
                builder: (context, constraints) {
                  final mapWidth = constraints.maxWidth;
                  final mapHeight = constraints.maxHeight;
                  final activeBoundary = room.boundary!.points;
                  final areaSqM =
                      _spatialService.polygonAreaMetres(activeBoundary);
                  final perimeterM =
                      _spatialService.polygonPerimeterMetres(activeBoundary);

                  return Stack(
                    children: [
                      // 1. Spatial Boundary Canvas
                      Positioned.fill(
                        child: Transform.scale(
                          scale: _zoomScale,
                          child: CustomPaint(
                            painter: _RoomBoundaryPainter(
                              boundaryPoints: activeBoundary,
                              spatialService: _spatialService,
                            ),
                          ),
                        ),
                      ),

                      // 2. Storage Unit Markers
                      ...storageUnits.asMap().entries.map((entry) {
                        return _buildStorageMarker(
                          context,
                          entry.value,
                          room,
                          mapWidth,
                          mapHeight,
                          entry.key,
                          storageUnits.length,
                        );
                      }),

                      // 2b. Optional Spatial Telemetry Layer Badge
                      if (_showSpatialMetrics)
                        Positioned(
                          top: 12,
                          right: 12,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xE6FFFFFF),
                              borderRadius: BorderRadius.circular(10),
                              border:
                                  Border.all(color: const Color(0xFFC8E6C9)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '${activeBoundary.length} corners • ${areaSqM.toStringAsFixed(1)} m²',
                                  style: AppTypography.labelSmall.copyWith(
                                    color: AppColors.primary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  'Perimeter: ${perimeterM.toStringAsFixed(1)} m',
                                  style: AppTypography.bodySmall.copyWith(
                                    color: AppColors.textSecondary,
                                    fontSize: 10,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                      // 3. Left Controls: Recenter, Zoom In, Zoom Out
                      Positioned(
                        left: 14,
                        top: 100,
                        child: Column(
                          children: [
                            _buildFloatingMapButton(
                              icon: Icons.my_location_rounded,
                              onTap: _recenter,
                              tooltip: 'Recenter',
                            ),
                            const SizedBox(height: 10),
                            Container(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0x10000000),
                                    blurRadius: 8,
                                    offset: Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Column(
                                children: [
                                  _buildMapIconAction(
                                    icon: Icons.add_rounded,
                                    onTap: _zoomIn,
                                    tooltip: 'Zoom In',
                                  ),
                                  Container(
                                    width: 24,
                                    height: 1,
                                    color: const Color(0xFFF0F0F0),
                                  ),
                                  _buildMapIconAction(
                                    icon: Icons.remove_rounded,
                                    onTap: _zoomOut,
                                    tooltip: 'Zoom Out',
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),

                      // 4. Right Bottom Layer Button
                      Positioned(
                        right: 14,
                        bottom: 14,
                        child: _buildFloatingMapButton(
                          icon: _showSpatialMetrics
                              ? Icons.layers_rounded
                              : Icons.layers_outlined,
                          onTap: () {
                            setState(
                              () => _showSpatialMetrics = !_showSpatialMetrics,
                            );
                          },
                          tooltip: 'Toggle Spatial Metrics Layer',
                        ),
                      ),
                    ],
                  );
                },
              ),
      ),
    );
  }

  Widget _buildStorageMarker(
    BuildContext context,
    StorageUnit unit,
    Room room,
    double mapWidth,
    double mapHeight,
    int index,
    int totalCount,
  ) {
    // Project real registered GPS position using the exact same aspect-preserving
    // coordinate transform as the drawn room polygon.
    double posX = mapWidth * (0.28 + ((index % 3) * 0.22));
    double posY = mapHeight * (0.26 + ((index ~/ 3) * 0.26));
    bool isOutsideBoundary = false;

    if (unit.position != null && room.boundary != null) {
      final orderedBoundary =
          _spatialService.orderVerticesCounterClockwise(room.boundary!.points);
      final pip = _spatialService.isPointInBoundary(
        latitude: unit.position!.latitude,
        longitude: unit.position!.longitude,
        boundary: room.boundary!,
      );
      isOutsideBoundary = pip.isFailure;

      final norm = _spatialService.normalisePointAspectPreserving(
        latitude: unit.position!.latitude,
        longitude: unit.position!.longitude,
        polygonPoints: orderedBoundary,
        canvasWidth: mapWidth,
        canvasHeight: mapHeight,
        paddingFraction: 0.16,
      );
      if (norm != null) {
        posX = norm.$1.clamp(36.0, mapWidth - 36.0);
        posY = norm.$2.clamp(32.0, mapHeight - 54.0);
      }
    }

    return Positioned(
      top: (posY * _zoomScale).clamp(28.0, mapHeight - 54.0),
      left: (posX * _zoomScale).clamp(36.0, mapWidth - 36.0),
      child: FractionalTranslation(
        translation: const Offset(-0.5, -0.3),
        child: GestureDetector(
          onTap: () {
            ref.read(homeControllerProvider.notifier).selectStorageMarker(unit);
            context.push('${RouteNames.storageDetail}/${unit.id}');
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Marker Pin (green when inside boundary, amber when outside)
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: isOutsideBoundary
                      ? AppColors.warning
                      : const Color(0xFF2E7D32),
                  shape: BoxShape.circle,
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x252E7D32),
                      blurRadius: 6,
                      offset: Offset(0, 3),
                    ),
                  ],
                ),
                child: Center(
                  child: Icon(
                    _getStorageIcon(unit.type),
                    color: Colors.white,
                    size: 16,
                  ),
                ),
              ),
              const SizedBox(height: 4),

              // White Floating Label Card
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: isOutsideBoundary
                      ? Border.all(color: AppColors.warning, width: 1.2)
                      : null,
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x12000000),
                      blurRadius: 8,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      unit.name,
                      style: AppTypography.labelLarge.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                        fontSize: 12,
                      ),
                    ),
                    Text(
                      isOutsideBoundary
                          ? 'Outside room • ${unit.itemCount} ${unit.itemCount == 1 ? 'item' : 'items'}'
                          : '${unit.itemCount} ${unit.itemCount == 1 ? 'item' : 'items'}',
                      style: AppTypography.bodySmall.copyWith(
                        color: isOutsideBoundary
                            ? AppColors.warning
                            : AppColors.textTertiary,
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  IconData _getStorageIcon(String type) {
    switch (type.toLowerCase()) {
      case 'shelf':
        return Icons.shelves;
      case 'drawer':
        return Icons.inbox_outlined;
      case 'wardrobe':
        return Icons.door_sliding_outlined;
      case 'cupboard':
      case 'cabinet':
        return Icons.kitchen_outlined;
      case 'box':
      case 'toolbox':
        return Icons.inventory_2_outlined;
      default:
        return Icons.inventory_2_outlined;
    }
  }

  Widget _buildFloatingMapButton({
    required IconData icon,
    required VoidCallback onTap,
    required String tooltip,
  }) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [
          BoxShadow(
            color: Color(0x12000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Icon(icon, color: AppColors.primary, size: 20),
        ),
      ),
    );
  }

  Widget _buildMapIconAction({
    required IconData icon,
    required VoidCallback onTap,
    required String tooltip,
  }) {
    return SizedBox(
      width: 40,
      height: 38,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Icon(icon, color: AppColors.primary, size: 20),
        ),
      ),
    );
  }
}

/// CustomPainter rendering the room's captured polygon boundary ordered
/// counter-clockwise around its centroid and projected with aspect-ratio
/// preservation, with green border, soft mint fill, and corner vertex handles.
class _RoomBoundaryPainter extends CustomPainter {
  _RoomBoundaryPainter({
    required this.boundaryPoints,
    required this.spatialService,
  });

  final List<BoundaryPoint> boundaryPoints;
  final SpatialService spatialService;

  @override
  void paint(Canvas canvas, Size size) {
    if (boundaryPoints.length < 3) return;

    // Draw the exact saved room boundary (ordered CCW) so the 2D floorplan
    // matches the QR ray-casting containment boundary 1:1.
    final ordered = spatialService.orderVerticesCounterClockwise(boundaryPoints);
    final normalised = spatialService.normaliseAspectPreserving(
      points: ordered,
      canvasWidth: size.width,
      canvasHeight: size.height,
      paddingFraction: 0.16,
    );
    if (normalised.length < 3) return;

    final offsets = normalised.map((pt) => Offset(pt.$1, pt.$2)).toList();
    final path = Path()..moveTo(offsets.first.dx, offsets.first.dy);
    for (var i = 1; i < offsets.length; i++) {
      path.lineTo(offsets[i].dx, offsets[i].dy);
    }
    path.close();

    // 1. Fill Paint (Subtle Light Green)
    final fillPaint = Paint()
      ..color = const Color(0xFFEDF7EE)
      ..style = PaintingStyle.fill;
    canvas.drawPath(path, fillPaint);

    // 2. Stroke Paint (Vibrant Primary Green)
    final strokePaint = Paint()
      ..color = const Color(0xFF2E7D32)
      ..strokeWidth = 3.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, strokePaint);

    // 3. Corner Vertex Handles (Green Circles)
    final cornerHandlePaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    final cornerBorderPaint = Paint()
      ..color = const Color(0xFF2E7D32)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;

    for (final corner in offsets) {
      canvas.drawCircle(corner, 6.0, cornerHandlePaint);
      canvas.drawCircle(corner, 6.0, cornerBorderPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _RoomBoundaryPainter oldDelegate) =>
      oldDelegate.boundaryPoints != boundaryPoints;
}
