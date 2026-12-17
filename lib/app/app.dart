import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/services/permission_service.dart';
import '../features/home/presentation/widgets/research_overlay.dart';
import 'router/app_router.dart';
import 'theme/app_theme.dart';

/// Root application widget.
/// Wires together routing (go_router), theming, runtime permission requests,
/// and the optional Research HUD.
class HomeStockApp extends ConsumerStatefulWidget {
  const HomeStockApp({super.key});

  @override
  ConsumerState<HomeStockApp> createState() => _HomeStockAppState();
}

class _HomeStockAppState extends ConsumerState<HomeStockApp> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(permissionServiceProvider).requestAllRequired();
    });
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(appRouterProvider);
    return MaterialApp.router(
      title: 'HomeStock',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      routerConfig: router,
      builder: (context, child) => ResearchHudOverlay(
        child: child ?? const SizedBox.shrink(),
      ),
    );
  }
}
