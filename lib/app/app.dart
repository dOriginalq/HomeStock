import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/home/presentation/widgets/research_overlay.dart';
import 'router/app_router.dart';
import 'theme/app_theme.dart';

/// Root application widget.
/// Wires together routing (go_router), theming, and the optional Research HUD.
class HomeStockApp extends ConsumerWidget {
  const HomeStockApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
