import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../auth/data/auth_models.dart';
import '../../shared/widgets/metric_card.dart';
import '../../shared/widgets/status_badge.dart';
import '../data/finance_models.dart';
import '../data/finance_repository.dart';
import 'finance_widgets.dart';
import 'secretary_reports_screens.dart';
import 'secretary_transactions_profile_screens.dart';
import 'treasurer_common.dart';
import 'treasurer_profile_and_ledger_screens.dart';

class SecretaryAuthenticatedDashboard extends StatefulWidget {
  const SecretaryAuthenticatedDashboard({
    super.key,
    required this.repository,
    required this.membership,
    required this.user,
    required this.onTabChange,
    required this.onDataChanged,
    this.refreshVersion = 0,
  });

  final FinanceRepository repository;
  final SocietyMembership membership;
  final AuthUser user;
  final ValueChanged<int> onTabChange;
  final VoidCallback onDataChanged;
  final int refreshVersion;

  @override
  State<SecretaryAuthenticatedDashboard> createState() =>
      _SecretaryAuthenticatedDashboardState();
}

class _SecretaryAuthenticatedDashboardState
    extends State<SecretaryAuthenticatedDashboard> {
  late Future<FinanceDashboard> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void didUpdateWidget(covariant SecretaryAuthenticatedDashboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshVersion != oldWidget.refreshVersion) {
      _future = _load();
    }
  }

  Future<FinanceDashboard> _load() => widget.repository.getDashboard(
    widget.membership.societyId,
    role: widget.membership.role,
  );

  Future<void> _refresh() async {
    final future = _load();
    setState(() {
      _future = future;
    });
    await future;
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
              'Secretary Portal',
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
            tooltip: 'Notices & Alerts',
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
              label: 'Loading secretary overview…',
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

          final recoveryRate = dashboard.billedAmount > 0
              ? (dashboard.collectedAmount / dashboard.billedAmount * 100)
                    .clamp(0.0, 100.0)
              : 0.0;
          final flatCompliance = dashboard.flatCompliance;
          final paidFlatsCount = flatCompliance?.fullyPaidFlats ?? 0;
          final billedFlatsCount =
              flatCompliance?.billedFlats ?? dashboard.flatCount;
          final duesFlatsCount = flatCompliance?.flatsWithOutstanding ?? 0;
          final hasShops =
              dashboard.shopCount > 0 || dashboard.shopSummary != null;

          final metricCards = <Widget>[
            MetricCard(
              title: 'Total Collection',
              value: AppFormatters.formatCurrency(dashboard.collectedAmount),
              subtitle: '${recoveryRate.toStringAsFixed(1)}% recovery',
              icon: Icons.account_balance,
              iconColor: AppColors.success,
              iconBgColor: AppColors.successSoft,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SecretaryCollectionScreen(
                    repository: widget.repository,
                    membership: widget.membership,
                  ),
                ),
              ),
            ),
            MetricCard(
              title: 'Pending Dues',
              value: AppFormatters.formatCurrency(dashboard.outstandingAmount),
              subtitle: flatCompliance != null
                  ? '$duesFlatsCount flats with dues'
                  : '${dashboard.billCount} billed records',
              icon: Icons.warning_amber_rounded,
              iconColor: AppColors.error,
              iconBgColor: const Color(0xFFFFEBEE),
              onTap: () => widget.onTabChange(2),
            ),
            MetricCard(
              title: 'Flats Compliance',
              value: '$paidFlatsCount / $billedFlatsCount',
              subtitle: '${dashboard.flatCount} flats in society',
              icon: Icons.apartment,
              iconColor: AppColors.navy,
              iconBgColor: AppColors.blueSoft,
              onTap: () => widget.onTabChange(1),
            ),
            if (hasShops)
              MetricCard(
                title: 'Total shops',
                value: '${dashboard.activeShopCount} / ${dashboard.shopCount}',
                subtitle: 'Active commercial units',
                icon: Icons.storefront_outlined,
                iconColor: AppColors.navy,
                iconBgColor: AppColors.blueSoft,
                onTap: () => widget.onTabChange(1),
              )
            else
              MetricCard(
                title: 'Active Defaulters',
                value: '$duesFlatsCount',
                subtitle: 'Read-only dues tracking',
                icon: Icons.person_off_outlined,
                iconColor: AppColors.error,
                iconBgColor: AppColors.errorSoft,
                onTap: () => widget.onTabChange(2),
              ),
            MetricCard(
              title: 'Total Billed',
              value: AppFormatters.formatCurrency(dashboard.billedAmount),
              subtitle: 'Across billing cycles',
              icon: Icons.receipt_long_outlined,
              iconColor: AppColors.navy,
              iconBgColor: AppColors.blueSoft,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SecretaryBillsOverviewScreen(
                    repository: widget.repository,
                    membership: widget.membership,
                  ),
                ),
              ),
            ),
            MetricCard(
              title: 'Overdue Bills',
              value: '${dashboard.overdueCount}',
              subtitle: AppFormatters.formatCurrency(dashboard.overdueAmount),
              icon: Icons.event_busy_outlined,
              iconColor: AppColors.error,
              iconBgColor: const Color(0xFFFFEBEE),
              onTap: () => widget.onTabChange(2),
            ),
          ];

          return RefreshIndicator(
            onRefresh: _refresh,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.blueSoft,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppColors.blue.withValues(alpha: 0.25),
                      ),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.shield_outlined,
                          color: AppColors.blue,
                          size: 22,
                        ),
                        SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Secretary Governance Access',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Review collections and audit trails, manage commercial shops, and configure maintenance and parking rates. Bill generation and payment verification remain with the Treasurer.',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textSecondary,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = constraints.maxWidth < 280 ? 1 : 2;
                      const spacing = 12.0;
                      final itemWidth =
                          (constraints.maxWidth - (spacing * (columns - 1))) /
                          columns;
                      final rows = <Widget>[];
                      for (var i = 0; i < metricCards.length; i += columns) {
                        final rowCards = metricCards
                            .skip(i)
                            .take(columns)
                            .toList(growable: false);
                        rows.add(
                          Padding(
                            padding: EdgeInsets.only(
                              bottom: i + columns < metricCards.length
                                  ? spacing
                                  : 0,
                            ),
                            child: IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (var j = 0; j < rowCards.length; j++) ...[
                                    if (j > 0) const SizedBox(width: spacing),
                                    SizedBox(
                                      width: itemWidth,
                                      child: rowCards[j],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        );
                      }
                      return Column(children: rows);
                    },
                  ),
                  if (dashboard.residentialSummary != null ||
                      dashboard.shopSummary != null) ...[
                    const SizedBox(height: 20),
                    _SecretarySplitSummaryCard(
                      residential: dashboard.residentialSummary,
                      shop: dashboard.shopSummary,
                      combined: dashboard.combinedSummary,
                      fallbackCollected: dashboard.collectedAmount,
                      fallbackOutstanding: dashboard.outstandingAmount,
                      fallbackBilled: dashboard.billedAmount,
                    ),
                  ],
                  const SizedBox(height: 20),
                  const Text(
                    'Flat payment overview',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (flatCompliance == null)
                    const FinanceEmptyState(
                      title: 'Flat compliance unavailable',
                      message:
                          'The backend did not return distinct flat payment counts.',
                      icon: Icons.apartment_outlined,
                    )
                  else
                    _ComplianceSummaryRowCard(
                      items: [
                        _ComplianceEntry(
                          'Flats billed',
                          '${flatCompliance.billedFlats}',
                          AppColors.navy,
                        ),
                        _ComplianceEntry(
                          'All bills settled',
                          '${flatCompliance.fullyPaidFlats}',
                          AppColors.success,
                        ),
                        _ComplianceEntry(
                          'Flats with dues',
                          '${flatCompliance.flatsWithOutstanding}',
                          AppColors.blue,
                        ),
                        _ComplianceEntry(
                          'Overdue flats',
                          '${flatCompliance.overdueFlats}',
                          AppColors.error,
                        ),
                      ],
                    ),
                  if (dashboard.shopCompliance != null) ...[
                    const SizedBox(height: 16),
                    const Text(
                      'Shop payment overview',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _ComplianceSummaryRowCard(
                      items: [
                        _ComplianceEntry(
                          'Shops billed',
                          '${dashboard.shopCompliance!.billedShops}',
                          AppColors.navy,
                        ),
                        _ComplianceEntry(
                          'Shops settled',
                          '${dashboard.shopCompliance!.fullyPaidShops}',
                          AppColors.success,
                        ),
                        _ComplianceEntry(
                          'Shops with dues',
                          '${dashboard.shopCompliance!.shopsWithOutstanding}',
                          AppColors.blue,
                        ),
                        _ComplianceEntry(
                          'Overdue shops',
                          '${dashboard.shopCompliance!.overdueShops}',
                          AppColors.error,
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 24),
                  const Text(
                    'Governance & Monitoring Sections',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _SecretaryNavOptionTile(
                    icon: Icons.assessment_outlined,
                    title: 'Overall Collection Overview',
                    subtitle:
                        'View live realized collections, charge heads, and balances.',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => SecretaryCollectionScreen(
                          repository: widget.repository,
                          membership: widget.membership,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _SecretaryNavOptionTile(
                    icon: Icons.apartment_outlined,
                    title: 'Flat & Shop Directory',
                    subtitle:
                        'Inspect compliance across ${dashboard.flatCount} flats${hasShops ? ' and ${dashboard.shopCount} shops' : ''}.',
                    onTap: () => widget.onTabChange(1),
                  ),
                  const SizedBox(height: 8),
                  _SecretaryNavOptionTile(
                    icon: Icons.warning_amber_outlined,
                    title: 'Pending Dues & Defaulter Tracker',
                    subtitle: 'Units with unpaid or overdue maintenance bills.',
                    onTap: () => widget.onTabChange(2),
                  ),
                  const SizedBox(height: 8),
                  _SecretaryNavOptionTile(
                    icon: Icons.receipt_long_outlined,
                    title: 'Society Bills Overview (Read-Only)',
                    subtitle:
                        'Inspect residential flat and commercial shop bills.',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => SecretaryBillsOverviewScreen(
                          repository: widget.repository,
                          membership: widget.membership,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _SecretaryNavOptionTile(
                    icon: Icons.pie_chart_outline,
                    title: 'Society Financial Statements',
                    subtitle:
                        'Live collection summary, splits, and wing recovery health.',
                    onTap: () => widget.onTabChange(3),
                  ),
                  const SizedBox(height: 8),
                  _SecretaryNavOptionTile(
                    icon: Icons.history_edu_outlined,
                    title: 'Audit & Transaction Log',
                    subtitle:
                        'Read-only society banking and payment audit trail.',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => SecretaryTransactionsScreen(
                          repository: widget.repository,
                          membership: widget.membership,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _SecretaryNavOptionTile(
                    icon: Icons.verified_outlined,
                    title: 'Confirmed Society Receipts',
                    subtitle: 'Inspect issued maintenance & parking receipts.',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => TreasurerReceiptsArchiveScreen(
                          repository: widget.repository,
                          membership: widget.membership,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _SecretaryNavOptionTile(
                    icon: Icons.tune,
                    title: 'Maintenance & Parking Configuration',
                    subtitle:
                        'Configure residential, shop maintenance, and parking rates.',
                    onTap: _openRates,
                  ),
                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          'Recent Financial Activity',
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
                            builder: (_) => SecretaryTransactionsScreen(
                              repository: widget.repository,
                              membership: widget.membership,
                            ),
                          ),
                        ),
                        child: const Text('Audit log'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (dashboard.recentPayments.isEmpty)
                    const FinanceEmptyState(
                      title: 'No financial activity yet',
                      message: 'Society payment records will appear here.',
                      icon: Icons.payments_outlined,
                    )
                  else
                    for (final payment in dashboard.recentPayments.take(5))
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 18,
                              backgroundColor: AppColors.blueSoft,
                              child: Icon(
                                payment.isShopPayment
                                    ? Icons.storefront_outlined
                                    : payment.paymentMethod == 'offline'
                                    ? Icons.receipt_long_outlined
                                    : Icons.payments_outlined,
                                size: 18,
                                color: AppColors.navy,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    treasurerPaymentUnitTitle(payment),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.navy,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${treasurerPaymentMethodDisplay(payment)} · ${AppFormatters.formatDate(payment.createdAt)}',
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
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.navy,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                StatusBadge(status: payment.status),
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

class _ComplianceEntry {
  const _ComplianceEntry(this.label, this.value, this.color);

  final String label;
  final String value;
  final Color color;
}

class _ComplianceSummaryRowCard extends StatelessWidget {
  const _ComplianceSummaryRowCard({required this.items});

  final List<_ComplianceEntry> items;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth < 280 ? 1 : 2;
          const spacing = 10.0;
          final width =
              (constraints.maxWidth - (spacing * (columns - 1))) / columns;
          return Wrap(
            spacing: spacing,
            runSpacing: spacing,
            children: [
              for (final item in items)
                SizedBox(
                  width: width,
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.fieldFill,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          item.value,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: item.color,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _SecretarySplitSummaryCard extends StatelessWidget {
  const _SecretarySplitSummaryCard({
    required this.residential,
    required this.shop,
    required this.combined,
    required this.fallbackCollected,
    required this.fallbackOutstanding,
    required this.fallbackBilled,
  });

  final FinanceUnitDashboardSummary? residential;
  final FinanceUnitDashboardSummary? shop;
  final FinanceUnitDashboardSummary? combined;
  final double fallbackCollected;
  final double fallbackOutstanding;
  final double fallbackBilled;

  @override
  Widget build(BuildContext context) {
    final resCollected = residential?.collectedAmount ?? fallbackCollected;
    final resPending = residential?.outstandingAmount ?? fallbackOutstanding;
    final shopCollected = shop?.collectedAmount ?? 0;
    final shopPending = shop?.outstandingAmount ?? 0;
    final totalCollected = combined?.collectedAmount ?? fallbackCollected;
    final totalPending = combined?.outstandingAmount ?? fallbackOutstanding;
    final totalBilled = combined?.billedAmount ?? fallbackBilled;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.pie_chart_outline, size: 18, color: AppColors.navy),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Residential vs Shop collections',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final stack = constraints.maxWidth < 300;
              final tiles = [
                _SplitTile(
                  icon: Icons.apartment_outlined,
                  title: 'Residential (Flats)',
                  collected: resCollected,
                  pending: resPending,
                ),
                _SplitTile(
                  icon: Icons.storefront_outlined,
                  title: 'Commercial (Shops)',
                  collected: shopCollected,
                  pending: shopPending,
                ),
              ];
              if (stack) {
                return Column(
                  children: [
                    tiles[0],
                    const SizedBox(height: 10),
                    tiles[1],
                  ],
                );
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: tiles[0]),
                    const SizedBox(width: 10),
                    Expanded(child: tiles[1]),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.blueSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Combined Society Total',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      'Collected ${AppFormatters.formatCurrency(totalCollected)} · Pending ${AppFormatters.formatCurrency(totalPending)} (Billed ${AppFormatters.formatCurrency(totalBilled)})',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.navy,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SplitTile extends StatelessWidget {
  const _SplitTile({
    required this.icon,
    required this.title,
    required this.collected,
    required this.pending,
  });

  final IconData icon;
  final String title;
  final double collected;
  final double pending;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.fieldFill,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: AppColors.navy),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Collected: ${AppFormatters.formatCurrency(collected)}',
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppColors.success,
            ),
          ),
          Text(
            'Pending: ${AppFormatters.formatCurrency(pending)}',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: pending > 0 ? AppColors.error : AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _SecretaryNavOptionTile extends StatelessWidget {
  const _SecretaryNavOptionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: ListTile(
        onTap: onTap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: AppColors.blueSoft,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, color: AppColors.navy, size: 20),
        ),
        title: Text(
          title,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: AppColors.navy,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        trailing: const Icon(Icons.arrow_forward_ios, size: 14),
      ),
    );
  }
}
