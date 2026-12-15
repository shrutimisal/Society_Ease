import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../auth/data/auth_models.dart';
import '../../auth/data/auth_provider.dart';
import '../../finance/data/finance_repository.dart';
import '../data/resident_finance_state.dart';
import 'bills_list_screen.dart';
import 'payment_history_screen.dart';
import 'receipt_list_screen.dart';
import 'resident_dashboard_screen.dart';
import 'resident_profile_screen.dart';

class ResidentShell extends StatefulWidget {
  const ResidentShell({super.key, this.membership, this.repository});

  final SocietyMembership? membership;
  final FinanceRepository? repository;

  @override
  State<ResidentShell> createState() => _ResidentShellState();
}

class _ResidentShellState extends State<ResidentShell> {
  ResidentFinanceController? _finance;
  int _currentIndex = 0;
  int _refreshKey = 0;

  @override
  void initState() {
    super.initState();
    _bindFinance(widget.membership, widget.repository);
  }

  @override
  void didUpdateWidget(covariant ResidentShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldMembership = oldWidget.membership;
    final membership = widget.membership;
    final scopeChanged =
        oldMembership?.id != membership?.id ||
        oldMembership?.societyId != membership?.societyId ||
        oldMembership?.flatId != membership?.flatId ||
        oldMembership?.shopIds.join(',') != membership?.shopIds.join(',') ||
        oldMembership?.role != membership?.role ||
        !identical(oldWidget.repository, widget.repository);
    if (!scopeChanged) return;

    _currentIndex = 0;
    _refreshKey++;
    _bindFinance(membership, widget.repository);
  }

  void _bindFinance(
    SocietyMembership? membership,
    FinanceRepository? repository,
  ) {
    _finance?.removeListener(_onFinanceUpdate);
    _finance?.dispose();
    _finance = null;
    if (membership != null && repository != null) {
      _finance = ResidentFinanceController(
        repository: repository,
        membership: membership,
      )..addListener(_onFinanceUpdate);
      unawaited(_finance!.refresh());
    }
  }

  @override
  void dispose() {
    _bindFinance(null, null);
    super.dispose();
  }

  void _onFinanceUpdate() {
    if (mounted) setState(() {});
  }

  Future<void> _refresh() async {
    await _finance?.refresh();
    if (mounted) setState(() => _refreshKey++);
  }

  @override
  Widget build(BuildContext context) {
    final finance = _finance;
    final membership = widget.membership;
    if (finance == null || membership == null) {
      return const Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Resident information is available after authenticated sign-in.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    return ResidentFinanceProvider(
      controller: finance,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _AuthenticatedRoleBar(
                membership: membership,
                onRefresh: _refresh,
              ),
              Expanded(
                child: finance.data == null
                    ? _ResidentLoadState(controller: finance)
                    : IndexedStack(
                        index: _currentIndex,
                        key: ValueKey(_refreshKey),
                        children: [
                          ResidentDashboardScreen(
                            key: const ValueKey('resident-dashboard'),
                            onTabChange: _onTabChange,
                          ),
                          const BillsListScreen(
                            key: ValueKey('resident-bills'),
                          ),
                          const PaymentHistoryScreen(
                            key: ValueKey('resident-payments'),
                          ),
                          const ReceiptListScreen(
                            key: ValueKey('resident-receipts'),
                          ),
                          const ResidentProfileScreen(
                            key: ValueKey('resident-profile'),
                          ),
                        ],
                      ),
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
      ),
    );
  }

  void _onTabChange(int index) => setState(() => _currentIndex = index);
}

class _AuthenticatedRoleBar extends StatelessWidget {
  const _AuthenticatedRoleBar({
    required this.membership,
    required this.onRefresh,
  });

  final SocietyMembership membership;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final auth = AuthProvider.of(context);
    final isShopOwner = membership.role == 'shop_owner';
    return Material(
      color: AppColors.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(
          children: [
            Icon(
              isShopOwner
                  ? Icons.storefront_outlined
                  : Icons.apartment_outlined,
              color: AppColors.navy,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isShopOwner ? 'Shop Owner' : 'Resident',
                    style: const TextStyle(
                      color: AppColors.navy,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    membership.societyName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            if (membership.dashboardRoles.length > 1)
              PopupMenuButton<String>(
                tooltip: 'Switch dashboard',
                icon: const Icon(Icons.swap_horiz),
                onSelected: auth.chooseDashboardRole,
                itemBuilder: (context) => [
                  for (final role in membership.dashboardRoles)
                    PopupMenuItem(
                      value: role,
                      child: Text('${_roleLabel(role)} dashboard'),
                    ),
                ],
              ),
            IconButton(
              tooltip: isShopOwner
                  ? 'Refresh shop data'
                  : 'Refresh resident data',
              onPressed: onRefresh,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
      ),
    );
  }
}

String _roleLabel(String role) => switch (role) {
  'resident' => 'Resident',
  'shop_owner' => 'Shop Owner',
  'treasurer' => 'Treasurer',
  'secretary' => 'Secretary',
  _ => role,
};

class _ResidentLoadState extends StatelessWidget {
  const _ResidentLoadState({required this.controller});

  final ResidentFinanceController controller;

  @override
  Widget build(BuildContext context) {
    final isShopOwner = controller.isShopOwnerOnly;
    if (controller.isLoading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 12),
            Text(
              isShopOwner
                  ? 'Loading your shop information…'
                  : 'Loading your resident information…',
            ),
          ],
        ),
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_outlined, size: 42),
            const SizedBox(height: 12),
            Text(
              controller.error?.toString() ??
                  (isShopOwner
                      ? 'Your shop information is unavailable.'
                      : 'Your resident information is unavailable.'),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: controller.refresh,
              icon: const Icon(Icons.refresh),
              label: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}
