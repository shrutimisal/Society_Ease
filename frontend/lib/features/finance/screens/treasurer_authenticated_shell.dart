import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../auth/data/auth_models.dart';
import '../data/finance_repository.dart';
import 'treasurer_authenticated_dashboard.dart';
import 'treasurer_bill_management_screen.dart';
import 'treasurer_profile_and_ledger_screens.dart';
import 'treasurer_reports_screen.dart';
import 'treasurer_units_directory_screen.dart';
import 'treasurer_verification_screens.dart';

class TreasurerAuthenticatedShell extends StatefulWidget {
  const TreasurerAuthenticatedShell({
    super.key,
    required this.membership,
    required this.user,
    required this.repository,
    required this.onSignOut,
  });

  final SocietyMembership membership;
  final AuthUser user;
  final FinanceRepository repository;
  final VoidCallback onSignOut;

  @override
  State<TreasurerAuthenticatedShell> createState() =>
      _TreasurerAuthenticatedShellState();
}

class _TreasurerAuthenticatedShellState
    extends State<TreasurerAuthenticatedShell> {
  int _currentIndex = 0;
  int _refreshKey = 0;
  final Set<int> _visitedTabs = {0};
  final ValueNotifier<int> _pendingCount = ValueNotifier<int>(0);

  @override
  void dispose() {
    _pendingCount.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant TreasurerAuthenticatedShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.membership.id != widget.membership.id ||
        oldWidget.membership.societyId != widget.membership.societyId ||
        oldWidget.membership.role != widget.membership.role) {
      _currentIndex = 0;
      _refreshKey++;
      _visitedTabs
        ..clear()
        ..add(0);
      _pendingCount.value = 0;
    }
  }

  void _onTabChange(int index) {
    if (index < 0 || index > 5) return;
    setState(() {
      _currentIndex = index;
      _visitedTabs.add(index);
    });
  }

  void _onDataChanged() {
    if (!mounted) return;
    setState(() {
      _refreshKey++;
    });
  }

  void _updatePendingCount(int count) {
    if (_pendingCount.value == count) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _pendingCount.value = count;
    });
  }

  Widget _buildTab(int index) {
    if (!_visitedTabs.contains(index)) {
      return const SizedBox.shrink();
    }
    return switch (index) {
      0 => TreasurerAuthenticatedDashboard(
        key: const ValueKey('treasurer-dashboard'),
        repository: widget.repository,
        membership: widget.membership,
        user: widget.user,
        onTabChange: _onTabChange,
        onDataChanged: _onDataChanged,
        onPendingCountUpdated: _updatePendingCount,
        refreshVersion: _refreshKey,
      ),
      1 => TreasurerUnitsDirectoryScreen(
        key: const ValueKey('treasurer-units'),
        repository: widget.repository,
        membership: widget.membership,
        onChanged: _onDataChanged,
        refreshVersion: _refreshKey,
      ),
      2 => TreasurerBillManagementScreen(
        key: const ValueKey('treasurer-bills'),
        repository: widget.repository,
        membership: widget.membership,
        onChanged: _onDataChanged,
        refreshVersion: _refreshKey,
      ),
      3 => TreasurerVerificationListScreen(
        key: const ValueKey('treasurer-verify'),
        repository: widget.repository,
        membership: widget.membership,
        onChanged: _onDataChanged,
        refreshVersion: _refreshKey,
      ),
      4 => TreasurerReportsScreen(
        key: const ValueKey('treasurer-reports'),
        repository: widget.repository,
        membership: widget.membership,
        refreshVersion: _refreshKey,
      ),
      _ => TreasurerProfileScreen(
        key: const ValueKey('treasurer-profile'),
        repository: widget.repository,
        membership: widget.membership,
        user: widget.user,
        onRatesChanged: _onDataChanged,
        onSignOut: widget.onSignOut,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: IndexedStack(
          index: _currentIndex,
          children: [for (var i = 0; i < 6; i++) _buildTab(i)],
        ),
      ),
      bottomNavigationBar: ValueListenableBuilder<int>(
        valueListenable: _pendingCount,
        builder: (context, pendingCount, _) => BottomNavigationBar(
          currentIndex: _currentIndex,
          onTap: _onTabChange,
          type: BottomNavigationBarType.fixed,
          backgroundColor: AppColors.surface,
          selectedItemColor: AppColors.blue,
          unselectedItemColor: AppColors.textSecondary,
          selectedLabelStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 12,
          ),
          unselectedLabelStyle: const TextStyle(
            fontWeight: FontWeight.w500,
            fontSize: 11,
          ),
          items: [
            const BottomNavigationBarItem(
              icon: Icon(Icons.dashboard_outlined),
              activeIcon: Icon(Icons.dashboard),
              label: 'Dashboard',
            ),
            const BottomNavigationBarItem(
              icon: Icon(Icons.apartment_outlined),
              activeIcon: Icon(Icons.apartment),
              label: 'All Flats',
            ),
            const BottomNavigationBarItem(
              icon: Icon(Icons.receipt_long_outlined),
              activeIcon: Icon(Icons.receipt_long),
              label: 'Bills',
            ),
            BottomNavigationBarItem(
              icon: Stack(
                children: [
                  const Icon(Icons.verified_user_outlined),
                  if (pendingCount > 0)
                    Positioned(
                      right: 0,
                      top: 0,
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: const BoxDecoration(
                          color: AppColors.error,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '$pendingCount',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              activeIcon: const Icon(Icons.verified_user),
              label: 'Verify',
            ),
            const BottomNavigationBarItem(
              icon: Icon(Icons.analytics_outlined),
              activeIcon: Icon(Icons.analytics),
              label: 'Reports',
            ),
            const BottomNavigationBarItem(
              icon: Icon(Icons.person_outline),
              activeIcon: Icon(Icons.person),
              label: 'Profile',
            ),
          ],
        ),
      ),
    );
  }
}
