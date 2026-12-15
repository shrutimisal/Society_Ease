import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../auth/data/auth_models.dart';
import '../../shared/widgets/metric_card.dart';
import '../../shared/widgets/status_badge.dart';
import '../data/finance_models.dart';
import '../data/finance_repository.dart';
import 'finance_widgets.dart';
import 'treasurer_bill_management_screen.dart';
import 'treasurer_common.dart';
import 'treasurer_profile_and_ledger_screens.dart';
import 'treasurer_verification_screens.dart';

class TreasurerAuthenticatedDashboard extends StatefulWidget {
  const TreasurerAuthenticatedDashboard({
    super.key,
    required this.repository,
    required this.membership,
    required this.user,
    required this.onTabChange,
    required this.onDataChanged,
    required this.onPendingCountUpdated,
    this.refreshVersion = 0,
  });

  final FinanceRepository repository;
  final SocietyMembership membership;
  final AuthUser user;
  final ValueChanged<int> onTabChange;
  final VoidCallback onDataChanged;
  final ValueChanged<int> onPendingCountUpdated;
  final int refreshVersion;

  @override
  State<TreasurerAuthenticatedDashboard> createState() =>
      _TreasurerAuthenticatedDashboardState();
}

class _TreasurerAuthenticatedDashboardState
    extends State<TreasurerAuthenticatedDashboard> {
  late Future<FinanceDashboard> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void didUpdateWidget(covariant TreasurerAuthenticatedDashboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshVersion != oldWidget.refreshVersion) {
      _future = _load();
    }
  }

  Future<FinanceDashboard> _load() async {
    final dashboard = await widget.repository.getDashboard(
      widget.membership.societyId,
      role: widget.membership.role,
    );
    widget.onPendingCountUpdated(dashboard.pendingVerificationCount);
    return dashboard;
  }

  Future<void> _refresh() async {
    final future = _load();
    setState(() {
      _future = future;
    });
    await future;
  }

  Future<void> _openGenerateBills() async {
    final generated = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => TreasurerGenerateBillsScreen(
          repository: widget.repository,
          membership: widget.membership,
          onRatesUpdated: widget.onDataChanged,
        ),
      ),
    );
    if (generated == true && mounted) {
      await _refresh();
      widget.onDataChanged();
    }
  }

  Future<void> _openRates() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TreasurerRatesScreen(
          repository: widget.repository,
          membership: widget.membership,
          onChanged: widget.onDataChanged,
        ),
      ),
    );
    if (mounted) {
      await _refresh();
    }
  }

  Future<void> _openVerificationDetails(FinancePayment payment) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => TreasurerVerificationDetailsScreen(
          repository: widget.repository,
          membership: widget.membership,
          payment: payment,
        ),
      ),
    );
    if (changed == true && mounted) {
      await _refresh();
      widget.onDataChanged();
    }
  }

  @override
  Widget build(BuildContext context) {
    final flatLabel = treasurerMembershipFlatLabel(widget.membership);
    final headerSubtitle = flatLabel.isNotEmpty
        ? '${widget.user.fullName} · Flat $flatLabel · ${widget.membership.societyName}'
        : '${widget.user.fullName} · ${widget.membership.societyName}';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Treasurer Dashboard',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.navy,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              headerSubtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
              ),
            ),
          ],
        ),
        actions: [
          TreasurerSwitchDashboardButton(membership: widget.membership),
          IconButton(
            tooltip: 'Refresh',
            constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
            padding: const EdgeInsets.all(6),
            icon: const Icon(Icons.refresh, color: AppColors.navy),
            onPressed: () {
              _refresh();
              widget.onDataChanged();
            },
          ),
          IconButton(
            tooltip: 'Notifications',
            constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
            padding: const EdgeInsets.all(6),
            icon: const Icon(
              Icons.notifications_outlined,
              color: AppColors.navy,
            ),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const TreasurerNotificationsScreen(),
              ),
            ),
          ),
        ],
      ),
      body: FutureBuilder<FinanceDashboard>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const FinanceLoadingState(
              label: 'Loading Treasurer dashboard…',
            );
          }
          if (snapshot.hasError && !snapshot.hasData) {
            return FinanceErrorState(
              error: snapshot.error!,
              onRetry: _refresh,
            );
          }
          final dashboard = snapshot.data!;
          if (dashboard.role != widget.membership.role) {
            return FinanceErrorState(
              error: FormatException(
                'The server returned ${dashboard.role} data for the ${widget.membership.role} dashboard.',
              ),
              onRetry: _refresh,
            );
          }

          final totalCollected = dashboard.collectedAmount;
          final totalPending = dashboard.outstandingAmount;
          final totalBilled = dashboard.billedAmount;
          final pendingCount = dashboard.pendingVerificationCount;
          final collectionPercentage = totalBilled > 0
              ? (totalCollected / totalBilled * 100).clamp(0.0, 100.0)
              : 0.0;

          final flatCompliance = dashboard.flatCompliance;
          final shopCompliance = dashboard.shopCompliance;
          final flatsClearedValue = flatCompliance != null
              ? '${flatCompliance.fullyPaidFlats} / ${flatCompliance.billedFlats}'
              : '${dashboard.flatCount}';
          final flatsComplianceSubtitle = flatCompliance != null
              ? '${(flatCompliance.billedFlats > 0 ? (flatCompliance.fullyPaidFlats / flatCompliance.billedFlats * 100) : 0.0).toStringAsFixed(1)}% compliance'
              : 'Registered residential flats';
          final pendingDuesSubtitle = flatCompliance != null
              ? '${flatCompliance.flatsWithOutstanding} flats${shopCompliance != null ? ' · ${shopCompliance.shopsWithOutstanding} shops' : ''} outstanding'
              : 'Unpaid billed balance';

          final pendingRequests = dashboard.recentPayments
              .where((p) => p.status == 'pending_verification')
              .toList(growable: false);
          final recentCompleted = dashboard.recentPayments
              .where((p) => p.status == 'completed')
              .toList(growable: false);
          final transactionsToShow = recentCompleted.isNotEmpty
              ? recentCompleted
              : dashboard.recentPayments;

          return RefreshIndicator(
            onRefresh: _refresh,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (pendingCount > 0) ...[
                    InkWell(
                      onTap: () => widget.onTabChange(3),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppColors.blueSoft,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: AppColors.blue.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: AppColors.blue.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                Icons.warning_amber_rounded,
                                color: AppColors.blue,
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '$pendingCount Offline ${pendingCount == 1 ? 'Payment' : 'Payments'} Pending Verification',
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${AppFormatters.formatCurrency(dashboard.pendingVerificationAmount)} awaiting Treasurer approval.',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.arrow_forward_ios,
                              size: 14,
                              color: AppColors.blue,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: MetricCard(
                            title: 'Total Collected',
                            value: AppFormatters.formatCurrency(totalCollected),
                            subtitle:
                                '${collectionPercentage.toStringAsFixed(1)}% of total billed',
                            icon: Icons.account_balance_wallet_outlined,
                            iconColor: AppColors.success,
                            iconBgColor: AppColors.successSoft,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: MetricCard(
                            title: 'Total Pending Dues',
                            value: AppFormatters.formatCurrency(totalPending),
                            subtitle: pendingDuesSubtitle,
                            icon: Icons.pending_actions_outlined,
                            iconColor: AppColors.error,
                            iconBgColor: const Color(0xFFFFEBEE),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: MetricCard(
                            title: 'Pending Verifications',
                            value: '$pendingCount',
                            subtitle: 'Requires approval / reject',
                            icon: Icons.verified_user_outlined,
                            iconColor: const Color(0xFF1565C0),
                            iconBgColor: const Color(0xFFE3F2FD),
                            onTap: () => widget.onTabChange(3),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: MetricCard(
                            title: 'Flats Cleared',
                            value: flatsClearedValue,
                            subtitle: flatsComplianceSubtitle,
                            icon: Icons.apartment_outlined,
                            iconColor: AppColors.navy,
                            iconBgColor: AppColors.blueSoft,
                            onTap: () => widget.onTabChange(1),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (dashboard.shopCount > 0 ||
                      dashboard.shopSummary != null ||
                      dashboard.residentialSummary != null) ...[
                    const SizedBox(height: 12),
                    _DashboardSplitCard(dashboard: dashboard),
                  ],
                  const SizedBox(height: 10),
                  ListTile(
                    tileColor: AppColors.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: const BorderSide(color: AppColors.border),
                    ),
                    leading: const Icon(Icons.tune, color: AppColors.navy),
                    title: const Text(
                      'Maintenance & Parking Rates',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'Configure flat, parking & commercial shop rates',
                    ),
                    trailing: const Icon(Icons.arrow_forward_ios, size: 14),
                    onTap: _openRates,
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'Treasurer Actions',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _ActionCard(
                        icon: Icons.verified_user_outlined,
                        label: 'Verify Offline\nPayments',
                        badgeCount: pendingCount,
                        onTap: () => widget.onTabChange(3),
                      ),
                      const SizedBox(width: 10),
                      _ActionCard(
                        icon: Icons.add_chart_outlined,
                        label: 'Generate\nMonthly Bills',
                        onTap: _openGenerateBills,
                      ),
                      const SizedBox(width: 10),
                      _ActionCard(
                        icon: Icons.receipt_long_outlined,
                        label: 'Manage\nAll Bills',
                        onTap: () => widget.onTabChange(2),
                      ),
                      const SizedBox(width: 10),
                      _ActionCard(
                        icon: Icons.analytics_outlined,
                        label: 'Collection\nReports',
                        onTap: () => widget.onTabChange(4),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: MetricCard(
                            title: 'Total Billed',
                            value: AppFormatters.formatCurrency(totalBilled),
                            subtitle:
                                '${dashboard.billCount} bills across cycles',
                            icon: Icons.receipt_long_outlined,
                            iconColor: AppColors.navy,
                            iconBgColor: AppColors.blueSoft,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: MetricCard(
                            title: 'Overdue Bills',
                            value: '${dashboard.overdueCount}',
                            subtitle:
                                '${AppFormatters.formatCurrency(dashboard.overdueAmount)} past due date',
                            icon: Icons.event_busy_outlined,
                            iconColor: AppColors.error,
                            iconBgColor: const Color(0xFFFFEBEE),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Pending Verification Requests',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                      ),
                      if (pendingCount > 0)
                        TextButton(
                          onPressed: () => widget.onTabChange(3),
                          child: const Text('View All'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (pendingCount == 0 && pendingRequests.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.check_circle,
                            color: AppColors.success,
                            size: 24,
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'All offline payments verified! No pending requests.',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.success,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (pendingRequests.isEmpty)
                    InkWell(
                      onTap: () => widget.onTabChange(3),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.fact_check_outlined,
                              color: AppColors.blue,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                '$pendingCount payment submission(s) waiting in Verification queue.',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.navy,
                                ),
                              ),
                            ),
                            const Text(
                              'Review ->',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppColors.blue,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    for (final sub in pendingRequests.take(3))
                      Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: AppColors.blueSoft,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                sub.isShopPayment
                                    ? Icons.storefront_outlined
                                    : Icons.receipt_outlined,
                                color: AppColors.navy,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    treasurerPaymentUnitTitle(sub),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.navy,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${treasurerPaymentMethodDisplay(sub)} · Ref: ${sub.transactionReference ?? 'Submitted'}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  AppFormatters.formatCurrency(sub.amount),
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.navy,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                OutlinedButton(
                                  onPressed: () =>
                                      _openVerificationDetails(sub),
                                  style: OutlinedButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    foregroundColor: AppColors.navy,
                                    side: const BorderSide(
                                      color: AppColors.navy,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 2,
                                    ),
                                  ),
                                  child: const Text(
                                    'Review',
                                    style: TextStyle(fontSize: 11),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Recent Transactions',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => TreasurerTransactionLedgerScreen(
                              repository: widget.repository,
                              membership: widget.membership,
                            ),
                          ),
                        ),
                        child: const Text('View Ledger'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (transactionsToShow.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.payments_outlined,
                            color: AppColors.textSecondary,
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'No financial activity recorded yet.',
                              style: TextStyle(
                                fontSize: 13,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    for (final payment in transactionsToShow.take(3))
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              payment.status == 'completed'
                                  ? Icons.check_circle_outline
                                  : Icons.schedule,
                              color: payment.status == 'completed'
                                  ? AppColors.success
                                  : AppColors.blue,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${treasurerPaymentUnitTitle(payment)}${payment.billNumber != null ? ' · ${payment.billNumber}' : ''}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.navy,
                                    ),
                                  ),
                                  Text(
                                    '${treasurerPaymentMethodDisplay(payment)} · ${AppFormatters.formatDate(payment.verificationDate ?? payment.createdAt)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  AppFormatters.formatCurrency(payment.amount),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.navy,
                                  ),
                                ),
                                if (payment.status != 'completed')
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: StatusBadge(status: payment.status),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _DashboardSplitCard extends StatelessWidget {
  const _DashboardSplitCard({required this.dashboard});

  final FinanceDashboard dashboard;

  @override
  Widget build(BuildContext context) {
    final res = dashboard.residentialSummary;
    final shop = dashboard.shopSummary;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.storefront_outlined,
                color: AppColors.navy,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Residential & Commercial Shops (${dashboard.activeShopCount}/${dashboard.shopCount} Active)',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
              ),
            ],
          ),
          if (res != null || shop != null) ...[
            const Divider(height: 18, color: AppColors.border),
            if (res != null)
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Flats (Residential)',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Collected ${AppFormatters.formatCurrency(res.collectedAmount)} · Due ${AppFormatters.formatCurrency(res.outstandingAmount)}',
                      textAlign: TextAlign.end,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.navy,
                      ),
                    ),
                  ),
                ],
              ),
            if (shop != null) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Shops (Commercial)',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Collected ${AppFormatters.formatCurrency(shop.collectedAmount)} · Due ${AppFormatters.formatCurrency(shop.outstandingAmount)}',
                      textAlign: TextAlign.end,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.navy,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.icon,
    required this.label,
    this.badgeCount = 0,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final int badgeCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            children: [
              Stack(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.blueSoft,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(icon, color: AppColors.navy, size: 20),
                  ),
                  if (badgeCount > 0)
                    Positioned(
                      right: 0,
                      top: 0,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                          color: AppColors.error,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '$badgeCount',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.navy,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
