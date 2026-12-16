import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../../app/config/repository_providers.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/constants/route_names.dart';
import '../../../../core/services/spatial_service.dart';
import '../../../inventory/domain/entities/item.dart';
import '../../../inventory/domain/repositories/item_repository.dart';
import '../../../qr/domain/services/qr_pdf_service.dart';
import '../../../qr/presentation/widgets/qr_print_sheet.dart';
import '../../../rooms/domain/entities/room.dart';
import '../../domain/entities/storage_position.dart';
import '../../domain/entities/storage_unit.dart';
import '../widgets/storage_position_picker_dialog.dart';
import '../../../home/presentation/controllers/home_controller.dart';

final itemRepositoryProvider = Provider<ItemRepository>((ref) {
  return ref.watch(appItemRepositoryProvider);
});

class StorageDetailScreen extends ConsumerStatefulWidget {
  const StorageDetailScreen({required this.storageId, super.key});

  final String storageId;

  @override
  ConsumerState<StorageDetailScreen> createState() =>
      _StorageDetailScreenState();
}

class _StorageDetailScreenState extends ConsumerState<StorageDetailScreen> {
  StorageUnit? _storageUnit;
  Room? _room;
  List<Item> _items = [];
  bool _isLoading = true;
  StreamSubscription<List<Item>>? _itemsSub;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _itemsSub?.cancel();
    super.dispose();
  }

  Future<void> _loadData() async {
    final homeId = ref.read(activeHomeIdProvider);
    final storageRepo = ref.read(storageRepositoryProvider);
    final roomRepo = ref.read(roomRepositoryProvider);
    final itemRepo = ref.read(itemRepositoryProvider);

    final sResult = await storageRepo.getStorageUnit(
      homeId: homeId,
      storageId: widget.storageId,
    );

    if (!mounted) return;
    sResult.when(
      success: (unit) async {
        setState(() => _storageUnit = unit);
        final rResult = await roomRepo.getRoom(
          homeId: homeId,
          roomId: unit.roomId,
        );
        if (mounted && rResult.isSuccess) {
          setState(() => _room = rResult.valueOrNull);
        }
        await _itemsSub?.cancel();
        _itemsSub = itemRepo
            .watchItemsForStorage(homeId: homeId, storageId: unit.id)
            .listen((items) {
          if (mounted) setState(() => _items = items);
        });
      },
      failure: (failure) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(failure.message)),
        );
      },
    );

    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _showRelocateDialog(BuildContext context, StorageUnit unit) async {
    final rooms = ref.read(homeControllerProvider).rooms;
    final otherRooms = rooms.where((r) => r.id != unit.roomId).toList();
    if (otherRooms.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Create another room first to relocate this storage unit.'),
        ),
      );
      return;
    }

    String targetRoomId = otherRooms.first.id;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('Relocate Storage Unit'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Moving "${unit.name}" automatically relocates all ${_items.length} item(s) inside it in one O(1) update.',
                style: AppTypography.bodySmall.copyWith(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                value: targetRoomId,
                decoration: const InputDecoration(
                  labelText: 'Destination Room',
                  prefixIcon: Icon(Icons.meeting_room_outlined),
                ),
                items: otherRooms
                    .map((r) => DropdownMenuItem(value: r.id, child: Text(r.name)))
                    .toList(),
                onChanged: (val) {
                  if (val != null) setDialogState(() => targetRoomId = val);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                Navigator.pop(ctx);
                final storageRepo = ref.read(storageRepositoryProvider);
                final updated = unit.copyWith(
                  roomId: targetRoomId,
                  updatedAt: DateTime.now(),
                );
                final res = await storageRepo.updateStorageUnit(updated);
                if (!mounted) return;
                res.when(
                  success: (_) {
                    final destName = otherRooms
                        .firstWhere((r) => r.id == targetRoomId)
                        .name;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Relocated ${unit.name} and all its items to $destName!',
                        ),
                        backgroundColor: AppColors.success,
                      ),
                    );
                    _loadData();
                  },
                  failure: (f) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(f.message),
                        backgroundColor: AppColors.error,
                      ),
                    );
                  },
                );
              },
              child: const Text('Relocate'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showEditDialog(BuildContext context, StorageUnit unit) async {
    final nameCtrl = TextEditingController(text: unit.name);
    final descCtrl = TextEditingController(text: unit.description ?? '');
    final capCtrl = TextEditingController(text: '${unit.capacityItems ?? 50}');
    String selectedType = AppConstants.storageTypes.contains(unit.type)
        ? unit.type
        : AppConstants.storageTypes.first;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('Edit Storage Unit'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Storage Name'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: selectedType,
                  decoration: const InputDecoration(labelText: 'Storage Type'),
                  items: AppConstants.storageTypes
                      .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDialogState(() => selectedType = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: capCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Capacity'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: descCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Description'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final newName = nameCtrl.text.trim();
                if (newName.isEmpty) return;
                Navigator.pop(ctx);
                final storageRepo = ref.read(storageRepositoryProvider);
                final updated = unit.copyWith(
                  name: newName,
                  type: selectedType,
                  capacityItems: int.tryParse(capCtrl.text.trim()) ?? unit.capacityItems,
                  description: descCtrl.text.trim().isNotEmpty ? descCtrl.text.trim() : null,
                  updatedAt: DateTime.now(),
                );
                await storageRepo.updateStorageUnit(updated);
                if (mounted) _loadData();
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, StorageUnit unit) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Delete Storage Unit?'),
        content: Text(
          'Are you sure you want to delete "${unit.name}" (${unit.qrId})?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final homeId = ref.read(activeHomeIdProvider);
    final res = await ref.read(storageRepositoryProvider).deleteStorageUnit(
          homeId: homeId,
          storageId: unit.id,
        );
    if (!mounted) return;
    res.when(
      success: (_) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Deleted "${unit.name}".')),
        );
        context.pop();
      },
      failure: (f) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(f.message), backgroundColor: AppColors.error),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        backgroundColor: AppColors.background,
        body: Center(child: CircularProgressIndicator(color: AppColors.primary)),
      );
    }

    final unit = _storageUnit;
    if (unit == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Storage Unit')),
        body: const Center(child: Text('Storage unit not found.')),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(unit.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.qr_code_2_rounded),
            tooltip: 'View QR Code',
            onPressed: () => _showQrModal(context, unit),
          ),
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'relocate') _showRelocateDialog(context, unit);
              if (value == 'edit') _showEditDialog(context, unit);
              if (value == 'delete') _confirmDelete(context, unit);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'relocate',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.drive_file_move_outline, color: AppColors.primary),
                  title: Text('Relocate to Room'),
                ),
              ),
              PopupMenuItem(
                value: 'edit',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.edit_outlined),
                  title: Text('Edit Storage Unit'),
                ),
              ),
              PopupMenuItem(
                value: 'delete',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.delete_outline, color: AppColors.error),
                  title: Text('Delete', style: TextStyle(color: AppColors.error)),
                ),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header Card
              Container(
                padding: const EdgeInsets.all(AppSpacing.lg),
                decoration: BoxDecoration(
                  color: AppColors.primaryLighter,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFFC8E6C9)),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: const BoxDecoration(
                        color: AppColors.primary,
                        shape: BoxShape.circle,
                      ),
                      child: const Center(
                        child: Icon(
                          Icons.inventory_2_outlined,
                          color: Colors.white,
                          size: 28,
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            unit.name,
                            style: AppTypography.titleLarge.copyWith(
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Stable QR ID: ${unit.qrId}',
                            style: AppTypography.labelMedium.copyWith(
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          Text(
                            'Type: ${unit.type}  •  Capacity: ${unit.capacityItems ?? 50} items',
                            style: AppTypography.bodySmall.copyWith(
                              color: AppColors.textTertiary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),

              // Physical Position & Ray-Casting Containment Status Card
              Builder(
                builder: (context) {
                  const spatial = SpatialService();
                  final room = _room;
                  bool? isInsideBoundary;
                  if (unit.isPositionRegistered &&
                      unit.position != null &&
                      room?.boundary != null) {
                    isInsideBoundary = spatial
                        .isPointInBoundary(
                          latitude: unit.position!.latitude,
                          longitude: unit.position!.longitude,
                          boundary: room!.boundary!,
                        )
                        .isSuccess;
                  }

                  final isHealthy =
                      unit.isPositionRegistered && (isInsideBoundary ?? true);

                  return Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isHealthy
                          ? const Color(0xFFF7FAF7)
                          : const Color(0xFFFFF9E6),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isHealthy
                            ? const Color(0xFFE2EFE3)
                            : const Color(0xFFFFECC4),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              !unit.isPositionRegistered
                                  ? Icons.location_off_outlined
                                  : (isInsideBoundary == false
                                      ? Icons.warning_amber_rounded
                                      : Icons.location_on_rounded),
                              color: isHealthy
                                  ? AppColors.primary
                                  : const Color(0xFFD9822B),
                              size: 28,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    !unit.isPositionRegistered
                                        ? 'Position Not Registered'
                                        : (isInsideBoundary == false
                                            ? 'Outside ${room?.name ?? "Room"} Boundary ⚠'
                                            : 'Inside ${room?.name ?? "Room"} Boundary ✓'),
                                    style: AppTypography.titleSmall.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: isHealthy
                                          ? AppColors.primary
                                          : const Color(0xFF945200),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    unit.isPositionRegistered
                                        ? 'Lat: ${unit.position?.latitude.toStringAsFixed(5)}, Lng: ${unit.position?.longitude.toStringAsFixed(5)} (±${unit.position?.accuracyMetres?.toStringAsFixed(1) ?? "?"}m)'
                                        : 'Scan this unit QR or pin its exact spot on the 2D room map.',
                                    style: AppTypography.bodySmall.copyWith(
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (room?.boundary != null)
                              OutlinedButton.icon(
                                onPressed: () async {
                                  final (cLat, cLng) = spatial.polygonCentroid(
                                    room!.boundary!.points,
                                  );
                                  final picked =
                                      await showStoragePositionPickerDialog(
                                    context: context,
                                    room: room,
                                    storageName: unit.name,
                                    initialLat: unit.position?.latitude ?? cLat,
                                    initialLng:
                                        unit.position?.longitude ?? cLng,
                                  );
                                  if (picked == null || !mounted) return;
                                  final homeId = ref.read(activeHomeIdProvider);
                                  await ref
                                      .read(storageRepositoryProvider)
                                      .registerStoragePosition(
                                        homeId: homeId,
                                        storageId: unit.id,
                                        position: StoragePosition(
                                          storageId: unit.id,
                                          latitude: picked.$1,
                                          longitude: picked.$2,
                                          accuracyMetres: 0.1,
                                          registeredAt: DateTime.now(),
                                        ),
                                      );
                                  if (mounted) _loadData();
                                },
                                icon: const Icon(Icons.pin_drop_outlined, size: 16),
                                label: const Text('Pin on Map'),
                              ),
                            const SizedBox(width: 8),
                            ElevatedButton.icon(
                              onPressed: () =>
                                  context.push(RouteNames.qrScanner),
                              icon: const Icon(
                                Icons.qr_code_scanner_rounded,
                                size: 16,
                              ),
                              label: Text(
                                unit.isPositionRegistered
                                    ? 'Re-scan QR'
                                    : 'Scan QR',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: AppSpacing.xl),

              // Expected Categories
              if (unit.expectedCategories.isNotEmpty) ...[
                Text(
                  'Expected Categories',
                  style: AppTypography.titleSmall.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: unit.expectedCategories
                      .map((cat) => Chip(label: Text(cat)))
                      .toList(),
                ),
                const SizedBox(height: AppSpacing.lg),
              ],

              // Items Section Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Stored Items (${_items.length})',
                    style: AppTypography.titleMedium.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => context.push(
                      RouteNames.addItem,
                      extra: unit.id,
                    ),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Add Item'),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Items List
              if (_items.isEmpty)
                Container(
                  padding: const EdgeInsets.all(AppSpacing.xl),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceVariant,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Text('No items in this storage unit yet.'),
                )
              else
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final item = _items[index];
                    return Card(
                      child: ListTile(
                        leading: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppColors.primaryLighter,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.category_outlined,
                            color: AppColors.primary,
                          ),
                        ),
                        title: Text(
                          item.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          'Qty: ${item.quantity}  •  ${item.category ?? "General"}',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => context.push('${RouteNames.itemDetail}/${item.id}'),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showQrModal(BuildContext context, StorageUnit unit) {
    final qrPayload = '{"id":"${unit.qrId}","v":"1"}';

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                unit.name,
                style: AppTypography.titleLarge.copyWith(fontWeight: FontWeight.w700),
              ),
              Text(
                'QR Identifier: ${unit.qrId}',
                style: AppTypography.labelMedium.copyWith(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 20),
              QrImageView(
                data: qrPayload,
                version: QrVersions.auto,
                size: 180,
                backgroundColor: Colors.white,
              ),
              const SizedBox(height: 16),
              Text(
                'Attach this QR code to the physical ${unit.type.toLowerCase()}. Scanning it registers position and reveals inventory.',
                textAlign: TextAlign.center,
                style: AppTypography.bodySmall.copyWith(color: AppColors.textTertiary),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  showDialog<void>(
                    context: context,
                    builder: (dialogCtx) => AlertDialog(
                      backgroundColor: Colors.white,
                      contentPadding: const EdgeInsets.all(16),
                      content: SingleChildScrollView(
                        child: QrPrintCard(
                          storageUnit: unit,
                          roomName: _room?.name,
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(dialogCtx),
                          child: const Text('Close'),
                        ),
                        ElevatedButton.icon(
                          onPressed: () async {
                            Navigator.pop(dialogCtx);
                            try {
                              final savedPath =
                                  await QrPdfService.saveAndOpenLabelPdf(
                                storageUnit: unit,
                                roomName: _room?.name,
                              );
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Saved & opened PDF: ${savedPath.split('/').last}',
                                  ),
                                  backgroundColor: AppColors.success,
                                ),
                              );
                            } catch (e) {
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Failed to export PDF: $e'),
                                  backgroundColor: AppColors.error,
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.picture_as_pdf_rounded),
                          label: const Text('Save & Open PDF'),
                        ),
                      ],
                    ),
                  );
                },
                icon: const Icon(Icons.print_rounded),
                label: const Text('Print / Share QR'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
