import 'package:flutter/material.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../auth/data/auth_models.dart';
import '../../auth/data/auth_provider.dart';
import '../data/finance_provider.dart';
import '../data/finance_repository.dart';
import 'finance_billing_page.dart';
import 'finance_dashboard_page.dart';
import 'finance_operations_pages.dart';
import 'finance_payments_pages.dart';
import 'secretary_authenticated_shell.dart';
import 'treasurer_authenticated_shell.dart';

class FinanceRoleShell extends StatefulWidget {
  const FinanceRoleShell({
    super.key,
    required this.membership,
    required this.user,
  });

  final SocietyMembership membership;
  final AuthUser user;

  @override
  State<FinanceRoleShell> createState() => _FinanceRoleShellState();
}

class _FinanceRoleShellState extends State<FinanceRoleShell> {
  int _selectedIndex = 0;
  int _refreshKey = 0;
  bool _paymentSelectionMode = false;

  @override
  void didUpdateWidget(covariant FinanceRoleShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.membership.id != widget.membership.id ||
        oldWidget.membership.societyId != widget.membership.societyId ||
        oldWidget.membership.shopIds.join(',') !=
            widget.membership.shopIds.join(',') ||
        oldWidget.membership.role != widget.membership.role) {
      _selectedIndex = 0;
      _paymentSelectionMode = false;
      _refreshKey++;
    }
  }

  bool get _isResident => widget.membership.role == 'resident';
  bool get _isTreasurer => widget.membership.role == 'treasurer';
  bool get _isSecretary => widget.membership.role == 'secretary';

  List<_RoleDestination> get _destinations {
    if (_isResident) {
      return const [
        _RoleDestination('Home', Icons.home_outlined),
        _RoleDestination('Bills', Icons.receipt_long_outlined),
        _RoleDestination('Payments', Icons.payments_outlined),
        _RoleDestination('Receipts', Icons.description_outlined),
        _RoleDestination('Profile', Icons.person_outline),
      ];
    }
    if (_isTreasurer) {
      return const [
        _RoleDestination('Home', Icons.home_outlined),
        _RoleDestination('Flats', Icons.apartment_outlined),
        _RoleDestination('Bills', Icons.receipt_long_outlined),
        _RoleDestination('Verify', Icons.fact_check_outlined),
        _RoleDestination('Rates', Icons.tune_outlined),
      ];
    }
    return const [
      _RoleDestination('Home', Icons.home_outlined),
      _RoleDestination('Flats', Icons.apartment_outlined),
      _RoleDestination('Bills', Icons.receipt_long_outlined),
      _RoleDestination('Reports', Icons.bar_chart_outlined),
      _RoleDestination('Rates', Icons.tune_outlined),
    ];
  }

  void _refresh() => setState(() => _refreshKey++);

  void _navigateTo(int index) {
    if (index < 0 || index >= _destinations.length) return;
    setState(() {
      _selectedIndex = index;
      _paymentSelectionMode = false;
      _refreshKey++;
    });
  }

  void _openPaymentSelection() {
    setState(() {
      _selectedIndex = 1;
      _paymentSelectionMode = true;
      _refreshKey++;
    });
  }

  void _onFinanceChanged() {
    setState(() {
      _paymentSelectionMode = false;
      _refreshKey++;
    });
  }

  Future<void> _signOut() async {
    try {
      await AuthProvider.of(context).logout();
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Signed out locally. ${error.message}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final repository = FinanceRepositoryProvider.of(context);
    if (_isTreasurer) {
      return TreasurerAuthenticatedShell(
        key: ValueKey(
          '${widget.membership.id}:${widget.membership.societyId}:${widget.membership.role}',
        ),
        membership: widget.membership,
        user: widget.user,
        repository: repository,
        onSignOut: _signOut,
      );
    }
    if (_isSecretary) {
      return SecretaryAuthenticatedShell(
        key: ValueKey(
          '${widget.membership.id}:${widget.membership.societyId}:${widget.membership.role}',
        ),
        membership: widget.membership,
        user: widget.user,
        repository: repository,
        onSignOut: _signOut,
      );
    }
    final destination = _destinations[_selectedIndex];
    final page = _buildPage(repository);
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(destination.label),
            Text(
              widget.membership.societyName,
              style: Theme.of(
                context,
              ).textTheme.labelSmall?.copyWith(color: AppColors.textSecondary),
            ),
          ],
        ),
        actions: [
          if (widget.membership.dashboardRoles.length > 1)
            PopupMenuButton<String>(
              tooltip: 'Switch dashboard',
              icon: const Icon(Icons.swap_horiz),
              onSelected: AuthProvider.of(context).chooseDashboardRole,
              itemBuilder: (context) => [
                for (final role in widget.membership.dashboardRoles)
                  PopupMenuItem(
                    value: role,
                    child: Text(
                      '${role[0].toUpperCase()}${role.substring(1)} dashboard',
                    ),
                  ),
              ],
            ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Sign out',
            onPressed: _signOut,
            icon: const Icon(Icons.logout_outlined),
          ),
        ],
      ),
      body: KeyedSubtree(
        key: ValueKey(
          '${widget.membership.id}:${widget.membership.societyId}:${widget.membership.role}:$_refreshKey',
        ),
        child: page,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        onDestinationSelected: (index) {
          setState(() {
            _selectedIndex = index;
            _paymentSelectionMode = false;
            _refreshKey++;
          });
        },
        destinations: [
          for (final item in _destinations)
            NavigationDestination(icon: Icon(item.icon), label: item.label),
        ],
      ),
    );
  }

  Widget _buildPage(FinanceRepository repository) {
    final role = widget.membership.role;
    final destination = _destinations[_selectedIndex].label;
    if (_selectedIndex == 0) {
      return FinanceDashboardPage(
        repository: repository,
        membership: widget.membership,
        user: widget.user,
        onRefresh: _refresh,
        onNavigate: _navigateTo,
        onMakePayment: _openPaymentSelection,
      );
    }
    if (destination == 'Flats') {
      return FlatDirectoryPage(
        repository: repository,
        societyId: widget.membership.societyId,
        role: role,
        canEditRates: role == 'treasurer' || role == 'secretary',
        onChanged: _refresh,
      );
    }
    if (destination == 'Bills') {
      return FinanceBillingPage(
        repository: repository,
        membership: widget.membership,
        onChanged: _onFinanceChanged,
        canGenerateBills: role == 'treasurer',
        startPayment: _paymentSelectionMode,
      );
    }
    if (destination == 'Verify') {
      return PaymentVerificationPage(
        repository: repository,
        societyId: widget.membership.societyId,
        role: role,
        onChanged: _refresh,
      );
    }
    if (destination == 'Rates') {
      return MaintenanceConfigurationPage(
        repository: repository,
        societyId: widget.membership.societyId,
        role: role,
        onChanged: _refresh,
      );
    }
    if (destination == 'Payments') {
      return PaymentHistoryPage(
        repository: repository,
        membership: widget.membership,
      );
    }
    if (destination == 'Receipts') {
      return ReceiptsPage(
        repository: repository,
        membership: widget.membership,
        user: widget.user,
      );
    }
    if (destination == 'Profile') {
      return AccountPage(
        membership: widget.membership,
        user: widget.user,
        onSignOut: _signOut,
      );
    }
    if (destination == 'Reports') {
      return PaymentHistoryPage(
        repository: repository,
        membership: widget.membership,
        officerView: true,
      );
    }
    return const SizedBox.shrink();
  }
}

class _RoleDestination {
  const _RoleDestination(this.label, this.icon);

  final String label;
  final IconData icon;
}
