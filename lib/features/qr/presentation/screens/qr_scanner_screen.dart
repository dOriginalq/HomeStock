import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../../app/config/repository_providers.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/constants/route_names.dart';
import '../../../../core/services/location_service.dart';
import '../../../../core/services/permission_service.dart';
import '../../../../core/services/spatial_service.dart';
import '../../../rooms/domain/entities/boundary_point.dart';
import '../../../rooms/domain/entities/room.dart';
import '../../../storage/domain/entities/storage_position.dart';
import '../../../storage/presentation/widgets/storage_position_picker_dialog.dart';
import '../../domain/services/qr_identity.dart';
import '../../../home/presentation/controllers/home_controller.dart';

class QrScannerScreen extends ConsumerStatefulWidget {
  const QrScannerScreen({super.key});

  @override
  ConsumerState<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends ConsumerState<QrScannerScreen> {
  final _locationService =
      const NativeLocationService(allowSimulatedFallback: false);
  final _spatialService = const SpatialService();
  final MobileScannerController _scannerController = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    facing: CameraFacing.back,
  );

  bool _isProcessing = false;
  bool _torchEnabled = false;
  bool _useSimulatedViewfinder = false;
  String _statusText = 'Align storage QR code within frame';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _ensureScannerPermissions();
    });
  }

  Future<void> _ensureScannerPermissions() async {
    final permissions = ref.read(permissionServiceProvider);
    final cameraStatus = await permissions.request(AppPermission.camera);
    await permissions.request(AppPermission.location);
    if (!mounted) return;
    if (cameraStatus == AppPermissionStatus.permanentlyDenied) {
      setState(() {
        _statusText = 'Camera permission denied. Open Settings to enable it.';
      });
    }
  }

  Future<void> _handleCameraPermissionAction() async {
    final permissions = ref.read(permissionServiceProvider);
    final status = await permissions.request(AppPermission.camera);
    if (status == AppPermissionStatus.granted) {
      await _scannerController.start();
    } else if (status == AppPermissionStatus.permanentlyDenied) {
      await permissions.openSettings();
    }
  }

  @override
  void dispose() {
    _scannerController.dispose();
    super.dispose();
  }

  Future<void> _handleQrPayload(String rawPayload) async {
    if (_isProcessing) return;
    setState(() {
      _isProcessing = true;
      _statusText = 'Validating QR code...';
    });

    final homeId = ref.read(activeHomeIdProvider);

    // 1. Parse QR payload
    final parseResult = QrIdentity.fromQrPayload(rawPayload);
    if (parseResult.isFailure) {
      setState(() {
        _isProcessing = false;
        _statusText = parseResult.failureOrNull?.message ?? 'Invalid QR payload';
      });
      return;
    }

    final qrId = parseResult.valueOrNull!.id;
    setState(() => _statusText = 'Resolving storage unit $qrId...');

    // 2. Resolve storage unit in database
    final storageRepo = ref.read(storageRepositoryProvider);
    final storageResult = await storageRepo.getStorageUnitByQrId(
      homeId: homeId,
      qrId: qrId,
    );

    if (storageResult.isFailure) {
      setState(() {
        _isProcessing = false;
        _statusText = 'Storage unit ($qrId) not found in system.';
      });
      return;
    }

    final storageUnit = storageResult.valueOrNull!;

    // 3. Capture single-shot GPS position at scan time
    setState(() => _statusText = 'Capturing current physical position...');
    final locResult = await _locationService.getCurrentLocation();
    if (locResult.isFailure) {
      setState(() {
        _isProcessing = false;
        _statusText = locResult.failureOrNull?.message ?? 'GPS unavailable';
      });
      return;
    }

    final point = locResult.valueOrNull!;

    // 4. Point-In-Polygon containment check
    final roomRepo = ref.read(roomRepositoryProvider);
    final roomResult = await roomRepo.getRoom(
      homeId: homeId,
      roomId: storageUnit.roomId,
    );

    var finalLat = point.latitude;
    var finalLng = point.longitude;
    var finalAcc = point.accuracyMetres;

    if (roomResult.isSuccess && roomResult.valueOrNull!.boundary != null) {
      final room = roomResult.valueOrNull!;
      final pipResult = _spatialService.isPointInBoundary(
        latitude: point.latitude,
        longitude: point.longitude,
        boundary: room.boundary!,
      );

      if (pipResult.isFailure && mounted) {
        final action = await _showOutsideBoundaryDialog(
          room: room,
          scannedPoint: point,
          storageName: storageUnit.name,
        );
        if (action == 'rescan' || action == null) {
          if (mounted) {
            setState(() {
              _isProcessing = false;
              _statusText =
                  'Move inside ${room.name} and align the QR code again.';
            });
          }
          return;
        } else if (action == 'pin' && mounted) {
          final (cLat, cLng) =
              _spatialService.polygonCentroid(room.boundary!.points);
          final picked = await showStoragePositionPickerDialog(
            context: context,
            room: room,
            storageName: storageUnit.name,
            initialLat: cLat,
            initialLng: cLng,
          );
          if (picked == null) {
            if (mounted) setState(() => _isProcessing = false);
            return;
          }
          finalLat = picked.$1;
          finalLng = picked.$2;
          finalAcc = 0.1;
        }
      } else if (pipResult.isSuccess && mounted) {
        final picked = await showStoragePositionPickerDialog(
          context: context,
          room: room,
          storageName: storageUnit.name,
          initialLat: point.latitude,
          initialLng: point.longitude,
        );
        if (picked == null) {
          if (mounted) setState(() => _isProcessing = false);
          return;
        }
        finalLat = picked.$1;
        finalLng = picked.$2;
        finalAcc = 0.1;
      }
    }

    // 5. Register physical position
    setState(() => _statusText = 'Registering spatial position...');
    final pos = StoragePosition(
      storageId: storageUnit.id,
      latitude: finalLat,
      longitude: finalLng,
      accuracyMetres: finalAcc,
      registeredAt: DateTime.now(),
    );

    await storageRepo.registerStoragePosition(
      homeId: homeId,
      storageId: storageUnit.id,
      position: pos,
    );

    if (!mounted) return;
    setState(() => _isProcessing = false);

    // 6. Navigate to storage details
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Position registered for ${storageUnit.name}!'),
          backgroundColor: AppColors.success,
        ),
      );
      context.pushReplacement('${RouteNames.storageDetail}/${storageUnit.id}');
    }
  }

  /// Displays a visual 2D comparison of the scanned GPS location vs. the
  /// room's boundary polygon, asking the user to step inside the boundary box
  /// and re-scan (while still allowing non-blocking override per HomeStock design).
  Future<String?> _showOutsideBoundaryDialog({
    required Room room,
    required BoundaryPoint scannedPoint,
    required String storageName,
  }) {
    final boundaryPts = room.boundary!.points;
    final (cLat, cLng) = _spatialService.polygonCentroid(boundaryPts);
    final distFromCenterM = _spatialService.distanceMetres(
      lat1: cLat,
      lng1: cLng,
      lat2: scannedPoint.latitude,
      lng2: scannedPoint.longitude,
    );

    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Row(
          children: [
            const Icon(Icons.wrong_location_rounded, color: AppColors.warning),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Outside ${room.name} Boundary',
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
            Text(
              'Please move inside "${room.name}" and scan $storageName again, or pin its exact spot on the 2D room map.',
              style: AppTypography.bodySmall.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Detected ~${distFromCenterM.toStringAsFixed(1)}m from room center '
              '(GPS accuracy: ±${scannedPoint.accuracyMetres?.toStringAsFixed(1) ?? "?"}m).',
              style: AppTypography.bodySmall.copyWith(
                color: AppColors.textSecondary,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 14),

            // 2D Visual Comparison: Green Room Box vs. Red Scanned Pin
            Container(
              height: 190,
              width: double.infinity,
              decoration: BoxDecoration(
                color: const Color(0xFFF9FBF9),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFDCE7DC)),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: CustomPaint(
                  painter: _OutsideBoundaryComparisonPainter(
                    roomPoints: _spatialService
                        .orderVerticesCounterClockwise(boundaryPts),
                    scannedPoint: scannedPoint,
                    roomName: room.name,
                    distanceMetres: distFromCenterM,
                    spatialService: _spatialService,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.crop_square_rounded, size: 14, color: AppColors.primary),
                SizedBox(width: 4),
                Text('Room Box', style: TextStyle(fontSize: 11)),
                SizedBox(width: 16),
                Icon(Icons.location_on, size: 14, color: AppColors.error),
                SizedBox(width: 4),
                Text('Scanned Position', style: TextStyle(fontSize: 11)),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'save'),
            child: const Text('Save Raw GPS'),
          ),
          OutlinedButton.icon(
            onPressed: () => Navigator.pop(ctx, 'pin'),
            icon: const Icon(Icons.pin_drop_outlined, size: 16),
            label: const Text('Pin Spot'),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(ctx, 'rescan'),
            icon: const Icon(Icons.qr_code_scanner_rounded, size: 16),
            label: const Text('Re-scan'),
          ),
        ],
      ),
    );
  }

  void _showManualEntryDialog() {
    final controller = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Manual QR / Storage ID'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Storage QR ID or JSON Payload',
            hintText: 'e.g. HS-ST-00042 or {"id":"HS-ST-00042","v":"1"}',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final raw = controller.text.trim();
              Navigator.pop(ctx);
              if (raw.isEmpty) return;
              final payload = raw.startsWith('{')
                  ? raw
                  : QrIdentity(id: raw.toUpperCase()).toQrPayload();
              _handleQrPayload(payload);
            },
            child: const Text('Validate & Scan'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        titleTextStyle: AppTypography.titleLarge.copyWith(
          color: Colors.white,
          fontWeight: FontWeight.w700,
        ),
        title: const Text('Scan Storage QR'),
        actions: [
          IconButton(
            tooltip: _useSimulatedViewfinder
                ? 'Switch to Live Camera'
                : 'Switch to Demo Simulation',
            icon: Icon(
              _useSimulatedViewfinder
                  ? Icons.videocam_rounded
                  : Icons.science_outlined,
              color: Colors.white,
            ),
            onPressed: () {
              setState(() {
                _useSimulatedViewfinder = !_useSimulatedViewfinder;
              });
            },
          ),
          if (!_useSimulatedViewfinder)
            IconButton(
              tooltip: 'Toggle Flash',
              icon: Icon(
                _torchEnabled
                    ? Icons.flash_on_rounded
                    : Icons.flash_off_rounded,
                color: Colors.white,
              ),
              onPressed: () async {
                await _scannerController.toggleTorch();
                if (mounted) {
                  setState(() => _torchEnabled = !_torchEnabled);
                }
              },
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Camera + Viewfinder Region (never overlaps bottom controls)
            Expanded(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (!_useSimulatedViewfinder)
                    Positioned.fill(
                      child: MobileScanner(
                        controller: _scannerController,
                        onDetect: (BarcodeCapture capture) {
                          if (_isProcessing) return;
                          for (final barcode in capture.barcodes) {
                            final raw = barcode.rawValue;
                            if (raw != null && raw.isNotEmpty) {
                              _handleQrPayload(raw);
                              break;
                            }
                          }
                        },
                        errorBuilder: (context, error, child) {
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.videocam_off_outlined,
                                    color: Colors.white70,
                                    size: 40,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    'Camera unavailable (${error.errorCode.name}).\n'
                                    'Grant camera permission or use the buttons below.',
                                    textAlign: TextAlign.center,
                                    style: AppTypography.bodySmall.copyWith(
                                      color: Colors.white70,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    alignment: WrapAlignment.center,
                                    children: [
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: Colors.white,
                                          side: const BorderSide(
                                            color: Colors.white54,
                                          ),
                                        ),
                                        onPressed: _handleCameraPermissionAction,
                                        icon: const Icon(
                                          Icons.lock_open_rounded,
                                          size: 18,
                                        ),
                                        label: const Text('Grant Permission'),
                                      ),
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: Colors.white,
                                          side: const BorderSide(
                                            color: Colors.white54,
                                          ),
                                        ),
                                        onPressed: () =>
                                            _scannerController.start(),
                                        icon: const Icon(
                                          Icons.refresh_rounded,
                                          size: 18,
                                        ),
                                        label: const Text('Retry Camera'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),

                  // Viewfinder Frame Overlay
                  Container(
                    width: 240,
                    height: 240,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: AppColors.primary, width: 3),
                    ),
                    child: _useSimulatedViewfinder
                        ? const Center(
                            child: Icon(
                              Icons.qr_code_2_rounded,
                              size: 80,
                              color: Color(0x60FFFFFF),
                            ),
                          )
                        : null,
                  ),
                ],
              ),
            ),

            // Docked Bottom Control Panel (clean separation, zero overlap)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
              color: const Color(0xFF121212),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF222226),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _statusText,
                      textAlign: TextAlign.center,
                      style: AppTypography.bodySmall.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Quick Demo / Fallback Scan Triggers (dynamic for active home)
                  Builder(
                    builder: (context) {
                      final homeState = ref.watch(homeControllerProvider);
                      final demoUnits = homeState.storageUnits.take(2).toList();
                      return Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          ...demoUnits.map(
                            (u) => ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF2E7D32),
                              ),
                              onPressed: _isProcessing
                                  ? null
                                  : () => _handleQrPayload(
                                        QrIdentity(id: u.qrId).toQrPayload(),
                                      ),
                              child: Text('Simulate: ${u.name}'),
                            ),
                          ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: Colors.white),
                            ),
                            onPressed: _isProcessing ? null : _showManualEntryDialog,
                            icon: const Icon(Icons.keyboard_alt_outlined, size: 16),
                            label: const Text('Enter QR ID'),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Visual 2D comparison painter rendering the room's green boundary box and
/// the scanned red pin at its true relative bearing & distance outside the box.
class _OutsideBoundaryComparisonPainter extends CustomPainter {
  _OutsideBoundaryComparisonPainter({
    required this.roomPoints,
    required this.scannedPoint,
    required this.roomName,
    required this.distanceMetres,
    required this.spatialService,
  });

  final List<BoundaryPoint> roomPoints;
  final BoundaryPoint scannedPoint;
  final String roomName;
  final double distanceMetres;
  final SpatialService spatialService;

  @override
  void paint(Canvas canvas, Size size) {
    if (roomPoints.length < 3) return;

    // 1. Subtle background grid
    final gridPaint = Paint()
      ..color = const Color(0xFFEDF3ED)
      ..strokeWidth = 1.0;
    for (double x = 24; x < size.width; x += 24) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 24; y < size.height; y += 24) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // 2. Compute bearing from room centroid to scanned point so even if the
    //    scanned point is 20m or 500m away, both the green room box AND the
    //    red pin remain clearly visible in the comparison diagram.
    final (cLat, cLng) = spatialService.polygonCentroid(roomPoints);
    final (dx, dy) = spatialService.coordinateToLocalMetres(
      anchorLat: cLat,
      anchorLng: cLng,
      latitude: scannedPoint.latitude,
      longitude: scannedPoint.longitude,
    );
    final angle = math.atan2(-dy, dx); // canvas y increases downward

    // Place room box slightly offset opposite to the scanned pin direction
    final roomRectW = size.width * 0.42;
    final roomRectH = size.height * 0.44;
    final roomCenter = Offset(
      size.width / 2 - math.cos(angle) * (size.width * 0.16),
      size.height / 2 - math.sin(angle) * (size.height * 0.14),
    );

    final normRoom = spatialService.normaliseAspectPreserving(
      points: roomPoints,
      canvasWidth: roomRectW,
      canvasHeight: roomRectH,
      paddingFraction: 0.08,
    );
    final roomOffsets = normRoom
        .map(
          (pt) => Offset(
            roomCenter.dx - roomRectW / 2 + pt.$1,
            roomCenter.dy - roomRectH / 2 + pt.$2,
          ),
        )
        .toList();

    final path = Path()..moveTo(roomOffsets.first.dx, roomOffsets.first.dy);
    for (var i = 1; i < roomOffsets.length; i++) {
      path.lineTo(roomOffsets[i].dx, roomOffsets[i].dy);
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

    // Room label centered in box
    final roomTp = TextPainter(
      text: TextSpan(
        text: roomName,
        style: const TextStyle(
          color: AppColors.primary,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: roomRectW - 8);
    roomTp.paint(
      canvas,
      Offset(roomCenter.dx - roomTp.width / 2, roomCenter.dy - roomTp.height / 2),
    );

    // 3. Plot red scanned pin clearly outside the room box along true bearing
    final pinDist = math.min(size.width, size.height) * 0.36;
    final pinPos = Offset(
      (roomCenter.dx + math.cos(angle) * pinDist).clamp(24.0, size.width - 24.0),
      (roomCenter.dy + math.sin(angle) * pinDist).clamp(24.0, size.height - 24.0),
    );

    // Dashed connector line from room center to scanned pin
    final dashPaint = Paint()
      ..color = const Color(0xAAEF5350)
      ..strokeWidth = 1.8;
    const segments = 10;
    for (var i = 0; i < segments; i += 2) {
      final t1 = i / segments;
      final t2 = math.min((i + 1) / segments, 1.0);
      canvas.drawLine(
        Offset.lerp(roomCenter, pinPos, t1)!,
        Offset.lerp(roomCenter, pinPos, t2)!,
        dashPaint,
      );
    }

    // Distance pill midway
    final mid = Offset.lerp(roomCenter, pinPos, 0.58)!;
    final distTp = TextPainter(
      text: TextSpan(
        text: '${distanceMetres.toStringAsFixed(1)}m',
        style: const TextStyle(
          color: AppColors.error,
          fontSize: 10,
          fontWeight: FontWeight.w800,
          backgroundColor: Color(0xEEFFFFFF),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    distTp.paint(
      canvas,
      Offset(mid.dx - distTp.width / 2, mid.dy - distTp.height / 2),
    );

    // Red halo + pin circle
    canvas.drawCircle(
      pinPos,
      14,
      Paint()..color = const Color(0x33D32F2F),
    );
    canvas.drawCircle(
      pinPos,
      7,
      Paint()..color = AppColors.error,
    );
    canvas.drawCircle(
      pinPos,
      7,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    // "You" label next to red pin
    final youTp = TextPainter(
      text: const TextSpan(
        text: 'Scanned Here',
        style: TextStyle(
          color: AppColors.error,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final labelY = pinPos.dy > size.height - 32
        ? pinPos.dy - 24
        : pinPos.dy + 12;
    youTp.paint(
      canvas,
      Offset(
        (pinPos.dx - youTp.width / 2).clamp(6.0, size.width - youTp.width - 6),
        labelY,
      ),
    );
  }

  @override
  bool shouldRepaint(covariant _OutsideBoundaryComparisonPainter oldDelegate) =>
      true;
}
