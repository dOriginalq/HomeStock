import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/config/repository_providers.dart';
import '../../app/theme/app_colors.dart';
import '../../app/theme/app_typography.dart';
import '../../core/constants/route_names.dart';
import '../../core/utils/dataset_exporter.dart';
import '../../core/utils/geojson_converter.dart';
import '../../features/home/presentation/controllers/home_controller.dart';
import '../../features/home/presentation/widgets/research_overlay.dart';
import '../data/mock_database.dart';

/// Main application shell providing the bottom navigation bar matching the
/// visual reference UI.
class MainShell extends ConsumerWidget {
  const MainShell({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final location = GoRouterState.of(context).matchedLocation;
    final currentIndex = _calculateSelectedIndex(location);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: child,
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Color(0x0A000000),
              blurRadius: 16,
              offset: Offset(0, -4),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildNavItem(
                  context: context,
                  icon: Icons.home_rounded,
                  label: 'Home',
                  isSelected: currentIndex == 0,
                  onTap: () => context.go(RouteNames.home),
                ),
                _buildNavItem(
                  context: context,
                  icon: Icons.search_rounded,
                  label: 'Search',
                  isSelected: currentIndex == 1,
                  onTap: () => context.go(RouteNames.search),
                ),
                _buildCenterAddButton(context),
                _buildNavItem(
                  context: context,
                  icon: Icons.history_rounded,
                  label: 'History',
                  isSelected: currentIndex == 3,
                  onTap: () => context.go(RouteNames.history),
                ),
                _buildNavItem(
                  context: context,
                  icon: Icons.person_outline_rounded,
                  label: 'Profile',
                  isSelected: currentIndex == 4,
                  onTap: () => _showProfileDialog(context, ref),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem({
    required BuildContext context,
    required IconData icon,
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              color: isSelected ? AppColors.primary : AppColors.textTertiary,
              size: 24,
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: AppTypography.labelSmall.copyWith(
                color: isSelected ? AppColors.primary : AppColors.textTertiary,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                fontSize: 11,
              ),
            ),
            const SizedBox(height: 2),
            // Active underline indicator
            Container(
              width: 16,
              height: 2,
              decoration: BoxDecoration(
                color: isSelected ? AppColors.primary : Colors.transparent,
                borderRadius: BorderRadius.circular(1),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCenterAddButton(BuildContext context) {
    return GestureDetector(
      onTap: () => _showAddOptionsSheet(context),
      child: Container(
        width: 48,
        height: 48,
        decoration: const BoxDecoration(
          color: AppColors.primary,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Color(0x302E7D32),
              blurRadius: 10,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: const Center(
          child: Icon(
            Icons.add_rounded,
            color: Colors.white,
            size: 28,
          ),
        ),
      ),
    );
  }

  void _showAddOptionsSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.background,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Quick Create',
                style: AppTypography.titleLarge.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.primaryLighter,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.chat_bubble_outline_rounded,
                    color: AppColors.primary,
                  ),
                ),
                title: const Text('Ask the Assistant'),
                subtitle: const Text('Create several shelves and labels at once'),
                onTap: () {
                  Navigator.pop(ctx);
                  context.push(RouteNames.assistant);
                },
              ),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.primaryLighter,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.meeting_room_outlined, color: AppColors.primary),
                ),
                title: const Text('Add Room'),
                subtitle: const Text('Create a new room with GPS boundary'),
                onTap: () {
                  Navigator.pop(ctx);
                  context.push(RouteNames.addRoom);
                },
              ),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.primaryLighter,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.inventory_2_outlined, color: AppColors.primary),
                ),
                title: const Text('Add Storage Unit'),
                subtitle: const Text('Register a shelf, drawer, or cabinet'),
                onTap: () {
                  Navigator.pop(ctx);
                  context.push(RouteNames.addStorage);
                },
              ),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.primaryLighter,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.category_outlined, color: AppColors.primary),
                ),
                title: const Text('Add Inventory Item'),
                subtitle: const Text('Register a new item inside a storage unit'),
                onTap: () {
                  Navigator.pop(ctx);
                  context.push(RouteNames.addItem);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showProfileDialog(BuildContext context, WidgetRef ref) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Consumer(
        builder: (context, dialogRef, _) {
          final activeHomeId = dialogRef.watch(activeHomeIdProvider);
          final useFirebase = dialogRef.watch(useFirebaseBackendProvider);
          final showHud = dialogRef.watch(showResearchHudProvider);
          final homes = MockDatabase.instance.homes;
          final authRepo = dialogRef.read(appAuthRepositoryProvider);
          final authUser = authRepo.currentUser;

          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: const Row(
              children: [
                Icon(Icons.person_rounded, color: AppColors.primary),
                SizedBox(width: 8),
                Expanded(child: Text('Profile & Settings')),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Signed in as:', style: TextStyle(color: AppColors.textTertiary)),
                  const SizedBox(height: 4),
                  Text(
                    authUser?.displayName ?? 'Demo User',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  Text(
                    authUser?.email ?? 'demo@homestock.io',
                    style: const TextStyle(color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Active Residence:',
                        style: TextStyle(color: AppColors.textTertiary),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _showCreateHomeDialog(context, ref);
                        },
                        icon: const Icon(Icons.add_home_outlined, size: 16),
                        label: const Text('New Home'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  DropdownButton<String>(
                    value: homes.any((h) => h.id == activeHomeId)
                        ? activeHomeId
                        : homes.first.id,
                    isExpanded: true,
                    items: homes
                        .map(
                          (h) => DropdownMenuItem<String>(
                            value: h.id,
                            child: Text('${h.name} (${h.id})'),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) {
                        dialogRef.read(activeHomeIdProvider.notifier).state = value;
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Cloud Firestore Backend'),
                    subtitle: Text(
                      useFirebase
                          ? 'Live Cloud Firestore active'
                          : _storageStatus(dialogRef),
                      style: const TextStyle(fontSize: 12),
                    ),
                    value: useFirebase,
                    onChanged: (val) {
                      dialogRef.read(useFirebaseBackendProvider.notifier).state = val;
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Research Performance HUD'),
                    subtitle: const Text(
                      'Overlay real-time latency metrics',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: showHud,
                    onChanged: (val) {
                      dialogRef.read(showResearchHudProvider.notifier).state = val;
                    },
                  ),
                  const Divider(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _showExportDataDialog(context, ref);
                      },
                      icon: const Icon(Icons.download_rounded, size: 18),
                      label: const Text('Export GeoJSON / JSON / CSV'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.error,
                        side: const BorderSide(color: AppColors.error),
                      ),
                      onPressed: () async {
                        if (!await _confirmClear(context)) return;
                        if (!ctx.mounted || !context.mounted) return;
                        MockDatabase.instance
                            .clearAllData(keepLabelNumbers: true);
                        dialogRef.read(activeHomeIdProvider.notifier).state =
                            'home-001';
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('All rooms, units, and items cleared.'),
                          ),
                        );
                      },
                      icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                      label: const Text('Clear All Data'),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () async {
                  Navigator.pop(ctx);
                  if (authUser != null) {
                    await authRepo.signOut();
                  }
                  if (context.mounted) {
                    context.go(RouteNames.login);
                  }
                },
                child: Text(authUser != null ? 'Sign Out' : 'Sign In'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }

  static String _storageStatus(WidgetRef ref) {
    final store = ref.read(localStoreProvider);
    if (store == null) return 'Not saved: data is lost when the app closes';
    return store.error.value ?? 'Saved on this phone';
  }

  static Future<bool> _confirmClear(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear all data?'),
        content: const Text(
          'This deletes every room, storage unit, item and movement record '
          'saved on this phone. It cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete everything'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  void _showCreateHomeDialog(BuildContext context, WidgetRef ref) {
    final nameCtrl = TextEditingController();
    final addrCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Create New Residence'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Residence Name *',
                hintText: 'e.g. City Apartment',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: addrCtrl,
              decoration: const InputDecoration(
                labelText: 'Address (Optional)',
                hintText: 'e.g. 221B Baker Street',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final name = nameCtrl.text.trim();
              if (name.isEmpty) return;
              final home = MockDatabase.instance.createHome(
                name: name,
                address: addrCtrl.text.trim().isNotEmpty
                    ? addrCtrl.text.trim()
                    : null,
              );
              ref.read(activeHomeIdProvider.notifier).state = home.id;
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Switched to new residence "${home.name}"'),
                  backgroundColor: AppColors.success,
                ),
              );
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }

  void _showExportDataDialog(BuildContext context, WidgetRef ref) {
    final homeState = ref.read(homeControllerProvider);
    final selectedRoom = homeState.selectedRoom;
    String format = 'GeoJSON';

    String buildExport(String fmt) {
      if (fmt == 'GeoJSON' && selectedRoom != null) {
        return GeoJsonConverter.roomToGeoJson(
          room: selectedRoom,
          storageUnits: homeState.storageUnits,
        );
      }
      if (fmt == 'CSV') {
        final homeId = ref.read(activeHomeIdProvider);
        final records = MockDatabase.instance.movementRecords
            .where((m) => m.homeId == homeId)
            .toList();
        return DatasetExporter.exportMovementToCsv(records);
      }
      return DatasetExporter.exportHomeToJson();
    }

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final exportedText = buildExport(format);
          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: const Text('Export Spatial & Inventory Data'),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    children: ['GeoJSON', 'JSON', 'CSV'].map((fmt) {
                      return ChoiceChip(
                        label: Text(fmt),
                        selected: format == fmt,
                        onSelected: (_) => setDialogState(() => format = fmt),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    height: 200,
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF4F6F4),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFDDE5DD)),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        exportedText,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
              ElevatedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: exportedText));
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('$format copied to clipboard!'),
                        backgroundColor: AppColors.success,
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Copy'),
              ),
            ],
          );
        },
      ),
    );
  }

  int _calculateSelectedIndex(String location) {
    if (location.startsWith(RouteNames.search)) return 1;
    if (location.startsWith(RouteNames.history)) return 3;
    if (location.startsWith(RouteNames.profile)) return 4;
    return 0;
  }
}
