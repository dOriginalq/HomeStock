import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/config/repository_providers.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/constants/route_names.dart';
import '../../../movement/domain/entities/movement_record.dart';
import '../../../movement/domain/repositories/movement_repository.dart';
import '../../../rooms/domain/entities/room.dart';
import '../../../storage/domain/entities/storage_unit.dart';
import '../../domain/entities/item.dart';
import '../../../home/presentation/controllers/home_controller.dart';
import '../../../storage/presentation/screens/storage_detail_screen.dart';

final movementRepositoryProvider = Provider<MovementRepository>((ref) {
  return ref.watch(appMovementRepositoryProvider);
});

class ItemDetailScreen extends ConsumerStatefulWidget {
  const ItemDetailScreen({required this.itemId, super.key});

  final String itemId;

  @override
  ConsumerState<ItemDetailScreen> createState() => _ItemDetailScreenState();
}

class _ItemDetailScreenState extends ConsumerState<ItemDetailScreen> {
  Item? _item;
  StorageUnit? _currentStorage;
  Room? _currentRoom;
  List<StorageUnit> _allStorageUnits = [];
  Map<String, Room> _roomsById = {};
  Map<String, StorageUnit> _storageById = {};
  List<MovementRecord> _history = [];
  bool _isLoading = true;
  StreamSubscription<List<MovementRecord>>? _historySub;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _historySub?.cancel();
    super.dispose();
  }

  Future<void> _loadData() async {
    final homeId = ref.read(activeHomeIdProvider);
    final itemRepo = ref.read(itemRepositoryProvider);
    final storageRepo = ref.read(storageRepositoryProvider);
    final roomRepo = ref.read(roomRepositoryProvider);
    final moveRepo = ref.read(movementRepositoryProvider);

    final roomsRes = await roomRepo.getRooms(homeId);
    final roomsList = roomsRes.valueOrNull ?? [];
    final roomsMap = {for (final r in roomsList) r.id: r};

    final allUnits = await storageRepo.watchAllStorageUnits(homeId).first;
    final storageMap = {for (final s in allUnits) s.id: s};

    final itemRes = await itemRepo.getItem(
      homeId: homeId,
      itemId: widget.itemId,
    );

    if (!mounted) return;
    setState(() {
      _roomsById = roomsMap;
      _allStorageUnits = allUnits;
      _storageById = storageMap;
    });

    itemRes.when(
      success: (item) async {
        setState(() {
          _item = item;
          _currentStorage = storageMap[item.currentStorageId];
          _currentRoom = _currentStorage != null
              ? roomsMap[_currentStorage!.roomId]
              : null;
        });

        if (_currentStorage == null) {
          final sRes = await storageRepo.getStorageUnit(
            homeId: homeId,
            storageId: item.currentStorageId,
          );
          if (mounted && sRes.isSuccess) {
            final storage = sRes.valueOrNull!;
            setState(() {
              _currentStorage = storage;
              _currentRoom = roomsMap[storage.roomId];
            });
          }
        }

        await _historySub?.cancel();
        _historySub = moveRepo
            .watchItemHistory(homeId: homeId, itemId: item.id)
            .listen((history) {
          if (mounted) setState(() => _history = history);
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

  String _storageLabel(String storageId) {
    final unit = _storageById[storageId];
    if (unit == null) return storageId;
    final roomName = _roomsById[unit.roomId]?.name;
    return roomName != null ? '$roomName › ${unit.name}' : unit.name;
  }

  void _showMoveDialog(BuildContext context, Item item) {
    final availableStorage = _allStorageUnits
        .where((s) => s.id != item.currentStorageId)
        .toList();

    if (availableStorage.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No other storage units available to move this item to.'),
        ),
      );
      return;
    }

    String selectedDest = availableStorage.first.id;
    final noteController = TextEditingController();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(
            top: 24,
            left: 24,
            right: 24,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Move Item',
                style: AppTypography.titleLarge.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                'Transfer "${item.name}" to another storage unit.',
                style: AppTypography.bodySmall.copyWith(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                value: selectedDest,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Destination Storage Unit',
                  prefixIcon: Icon(Icons.drive_file_move_outline),
                ),
                items: availableStorage.map((s) {
                  final roomName = _roomsById[s.roomId]?.name;
                  final label = roomName != null
                      ? '$roomName › ${s.name} (${s.qrId})'
                      : '${s.name} (${s.qrId})';
                  return DropdownMenuItem(
                    value: s.id,
                    child: Text(label, overflow: TextOverflow.ellipsis),
                  );
                }).toList(),
                onChanged: (val) {
                  if (val != null) setModalState(() => selectedDest = val);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: noteController,
                decoration: const InputDecoration(
                  labelText: 'Movement Note (Optional)',
                  hintText: 'e.g. Moved to study desk for remote work',
                  prefixIcon: Icon(Icons.notes_rounded),
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () async {
                    Navigator.pop(ctx);
                    final homeId = ref.read(activeHomeIdProvider);
                    final moveRepo = ref.read(movementRepositoryProvider);
                    final destUnit = _storageById[selectedDest];
                    final result = await moveRepo.moveItem(
                      homeId: homeId,
                      itemId: item.id,
                      fromStorageId: item.currentStorageId,
                      toStorageId: selectedDest,
                      fromRoomId: _currentStorage?.roomId,
                      toRoomId: destUnit?.roomId,
                      note: noteController.text.trim().isNotEmpty
                          ? noteController.text.trim()
                          : null,
                    );
                    if (!mounted) return;
                    result.when(
                      success: (updated) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Item successfully moved!'),
                            backgroundColor: AppColors.success,
                          ),
                        );
                        _loadData();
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
                  },
                  child: const Text('Confirm Move'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showEditDialog(BuildContext context, Item item) async {
    final nameCtrl = TextEditingController(text: item.name);
    final descCtrl = TextEditingController(text: item.description ?? '');
    final tagsCtrl = TextEditingController(text: item.tags.join(', '));
    int qty = item.quantity;
    String category = AppConstants.itemCategories.contains(item.category)
        ? item.category!
        : AppConstants.itemCategories.first;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('Edit Item'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Item Name'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: category,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: AppConstants.itemCategories
                      .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDialogState(() => category = v);
                  },
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Quantity', style: TextStyle(fontWeight: FontWeight.w600)),
                    Row(
                      children: [
                        IconButton(
                          onPressed: qty > 1 ? () => setDialogState(() => qty--) : null,
                          icon: const Icon(Icons.remove_circle_outline),
                        ),
                        Text('$qty', style: const TextStyle(fontWeight: FontWeight.bold)),
                        IconButton(
                          onPressed: () => setDialogState(() => qty++),
                          icon: const Icon(Icons.add_circle_outline),
                        ),
                      ],
                    ),
                  ],
                ),
                TextField(
                  controller: descCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Description'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: tagsCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Tags (comma-separated)',
                  ),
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
                final updated = item.copyWith(
                  name: newName,
                  quantity: qty,
                  category: category,
                  description: descCtrl.text.trim().isNotEmpty ? descCtrl.text.trim() : null,
                  tags: tagsCtrl.text
                      .split(',')
                      .map((t) => t.trim())
                      .where((t) => t.isNotEmpty)
                      .toList(),
                  updatedAt: DateTime.now(),
                );
                await ref.read(itemRepositoryProvider).updateItem(updated);
                if (mounted) _loadData();
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, Item item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Delete Item?'),
        content: Text('Remove "${item.name}" from your inventory?'),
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
    final res = await ref.read(itemRepositoryProvider).deleteItem(
          homeId: homeId,
          itemId: item.id,
        );
    if (!mounted) return;
    res.when(
      success: (_) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Deleted "${item.name}".')),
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

    final item = _item;
    if (item == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Item Details')),
        body: const Center(child: Text('Item not found.')),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(item.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'Edit Item',
            onPressed: () => _showEditDialog(context, item),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline, color: AppColors.error),
            tooltip: 'Delete Item',
            onPressed: () => _confirmDelete(context, item),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Current Location Card
              Container(
                padding: const EdgeInsets.all(AppSpacing.lg),
                decoration: BoxDecoration(
                  color: AppColors.primaryLighter,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFFC8E6C9)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.location_on_rounded, color: AppColors.primary),
                        const SizedBox(width: 8),
                        Text(
                          'Current Location',
                          style: AppTypography.titleSmall.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _buildBreadcrumbChip(
                          icon: Icons.meeting_room_outlined,
                          label: _currentRoom?.name ?? 'Room',
                        ),
                        const Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 14,
                          color: AppColors.primary,
                        ),
                        GestureDetector(
                          onTap: _currentStorage != null
                              ? () => context.push(
                                    '${RouteNames.storageDetail}/${_currentStorage!.id}',
                                  )
                              : null,
                          child: _buildBreadcrumbChip(
                            icon: Icons.inventory_2_outlined,
                            label: _currentStorage != null
                                ? '${_currentStorage!.name} (${_currentStorage!.qrId})'
                                : 'Storage',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),

              // Item Info Card
              SizedBox(
                width: double.infinity,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
                          style: AppTypography.titleLarge.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Category: ${item.category ?? "General"}  •  Quantity: ${item.quantity}',
                          style: AppTypography.bodyMedium.copyWith(color: AppColors.textSecondary),
                        ),
                        if (item.description != null && item.description!.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(
                            item.description!,
                            style: AppTypography.bodyMedium,
                          ),
                        ],
                        if (item.tags.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: item.tags
                                .map((t) => Chip(label: Text('#$t')))
                                .toList(),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),

              // Move Item Action Button
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => _showMoveDialog(context, item),
                  icon: const Icon(Icons.drive_file_move_outlined),
                  label: const Text('Move to Another Storage Unit'),
                ),
              ),
              const SizedBox(height: AppSpacing.xl),

              // Movement History Audit Trail
              Text(
                'Movement History',
                style: AppTypography.titleMedium.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),

              if (_history.isEmpty)
                Container(
                  padding: const EdgeInsets.all(16),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceVariant,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text('No location transfers recorded for this item yet.'),
                )
              else
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _history.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final rec = _history[index];
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.history_rounded, color: AppColors.primary),
                        title: Text(
                          '${_storageLabel(rec.fromStorageId)} → ${_storageLabel(rec.toStorageId)}',
                        ),
                        subtitle: Text(
                          '${rec.note ?? "Transfer"}\n${rec.movedAt.toLocal().toString().split('.')[0]}',
                        ),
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

  Widget _buildBreadcrumbChip({required IconData icon, required String label}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: AppColors.primary),
          const SizedBox(width: 4),
          Text(
            label,
            style: AppTypography.labelMedium.copyWith(
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
