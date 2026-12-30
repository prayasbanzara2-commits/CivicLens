import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../auth/models/app_user.dart';
import 'scanner_home_screen.dart';
import 'widgets/coming_soon_view.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.profile});

  final AppUser profile;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _currentIndex = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [
      ScannerHomeScreen(profile: widget.profile),
      const ComingSoonView(
        icon: Icons.receipt_long_outlined,
        title: 'My Reports',
        subtitle: 'Your submitted road hazard reports and statuses will appear here.',
      ),
      const ComingSoonView(
        icon: Icons.workspace_premium_outlined,
        title: 'Rewards',
        subtitle: 'Redeem your civic points for data packs and servicing perks soon.',
      ),
      const ComingSoonView(
        icon: Icons.person_outline,
        title: 'Account',
        subtitle: 'Profile settings and sign out are on the way.',
      ),
    ];

    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: pages,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (index) => setState(() => _currentIndex = index),
        backgroundColor: AppColors.surface,
        indicatorColor: AppColors.primarySoft,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.document_scanner_outlined, color: AppColors.textMuted),
            selectedIcon: Icon(Icons.document_scanner_outlined, color: AppColors.primary),
            label: 'Scanner',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined, color: AppColors.textMuted),
            selectedIcon: Icon(Icons.receipt_long_outlined, color: AppColors.primary),
            label: 'My Reports',
          ),
          NavigationDestination(
            icon: Icon(Icons.workspace_premium_outlined, color: AppColors.textMuted),
            selectedIcon: Icon(Icons.workspace_premium_outlined, color: AppColors.primary),
            label: 'Rewards',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline, color: AppColors.textMuted),
            selectedIcon: Icon(Icons.person_outline, color: AppColors.primary),
            label: 'Account',
          ),
        ],
      ),
    );
  }
}
