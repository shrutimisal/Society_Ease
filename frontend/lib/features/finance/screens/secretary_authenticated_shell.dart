import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../auth/data/auth_models.dart';
import '../data/finance_repository.dart';
import 'secretary_authenticated_dashboard.dart';
import 'secretary_pending_dues_screen.dart';
import 'secretary_reports_screens.dart';
import 'secretary_transactions_profile_screens.dart';
import 'secretary_units_directory_screen.dart';

class SecretaryAuthenticatedShell extends StatefulWidget {
  const SecretaryAuthenticatedShell({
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
  State<SecretaryAuthenticatedShell> createState() =>
      _SecretaryAuthenticatedShellState();
}

class _SecretaryAuthenticatedShellState
    extends State<SecretaryAuthenticatedShell> {
  int _currentIndex = 0;
  int _refreshKey = 0;
  final Set<int> _visitedTabs = {0};

  @override
  void didUpdateWidget(covariant SecretaryAuthenticatedShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.membership.id != widget.membership.id ||
        oldWidget.membership.societyId != widget.membership.societyId ||
        oldWidget.membership.role != widget.membership.role) {
      _currentIndex = 0;
      _refreshKey++;
      _visitedTabs
        ..clear()
        ..add(0);
    }
  }

  void _onTabChange(int index) {
    if (index < 0 || index > 4) return;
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

  Widget _buildTab(int index) {
    if (!_visitedTabs.contains(index)) {
      return const SizedBox.shrink();
    }
    return switch (index) {
      0 => SecretaryAuthenticatedDashboard(
        key: const ValueKey('secretary-dashboard'),
        repository: widget.repository,
        membership: widget.membership,
        user: widget.user,
        onTabChange: _onTabChange,
        onDataChanged: _onDataChanged,
        refreshVersion: _refreshKey,
      ),
      1 => SecretaryUnitsDirectoryScreen(
        key: const ValueKey('secretary-units'),
        repository: widget.repository,
        membership: widget.membership,
        onChanged: _onDataChanged,
        refreshVersion: _refreshKey,
      ),
      2 => SecretaryPendingDuesScreen(
        key: const ValueKey('secretary-dues'),
        repository: widget.repository,
        membership: widget.membership,
        refreshVersion: _refreshKey,
      ),
      3 => SecretaryFinancialReportsScreen(
        key: const ValueKey('secretary-reports'),
        repository: widget.repository,
        membership: widget.membership,
        onRatesChanged: _onDataChanged,
        refreshVersion: _refreshKey,
      ),
      _ => SecretaryAuthenticatedProfileScreen(
        key: const ValueKey('secretary-profile'),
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
          children: [for (var i = 0; i < 5; i++) _buildTab(i)],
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
          fontWeight: FontWeight.w600,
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
            icon: Icon(Icons.apartment_outlined),
            activeIcon: Icon(Icons.apartment),
            label: 'All Flats',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.warning_amber_outlined),
            activeIcon: Icon(Icons.warning),
            label: 'Dues',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.assessment_outlined),
            activeIcon: Icon(Icons.assessment),
            label: 'Reports',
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
