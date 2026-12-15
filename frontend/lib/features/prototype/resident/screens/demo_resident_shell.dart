import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../shared/widgets/prototype_banner.dart';
import 'demo_bills_list_screen.dart';
import 'demo_payment_history_screen.dart';
import 'demo_receipt_list_screen.dart';
import 'demo_resident_dashboard_screen.dart';
import 'demo_resident_profile_screen.dart';

class DemoResidentShell extends StatefulWidget {
  const DemoResidentShell({super.key});

  @override
  State<DemoResidentShell> createState() => _DemoResidentShellState();
}

class _DemoResidentShellState extends State<DemoResidentShell> {
  int _currentIndex = 0;

  void _onTabChange(int index) {
    setState(() => _currentIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> screens = [
      DemoResidentDashboardScreen(onTabChange: _onTabChange),
      const DemoBillsListScreen(),
      const DemoPaymentHistoryScreen(),
      const DemoReceiptListScreen(),
      const DemoResidentProfileScreen(),
    ];

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const PrototypeBanner(),
            Expanded(
              child: IndexedStack(index: _currentIndex, children: screens),
            ),
          ],
        ),
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: _onTabChange,
        type: BottomNavigationBarType.fixed,
        backgroundColor: AppColors.surface,
        selectedItemColor: AppColors.blue,
        unselectedItemColor: AppColors.textSecondary,
        selectedLabelStyle: const TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
        unselectedLabelStyle: const TextStyle(
          fontWeight: FontWeight.w500,
          fontSize: 11,
        ),
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.dashboard_outlined),
            activeIcon: Icon(Icons.dashboard),
            label: 'Dashboard',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.receipt_long_outlined),
            activeIcon: Icon(Icons.receipt_long),
            label: 'Bills',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.history_outlined),
            activeIcon: Icon(Icons.history),
            label: 'Payments',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.check_circle_outline),
            activeIcon: Icon(Icons.check_circle),
            label: 'Receipts',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.person_outline),
            activeIcon: Icon(Icons.person),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}
