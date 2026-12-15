import 'package:flutter/material.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../auth/data/auth_models.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/metric_card.dart';
import '../../shared/widgets/status_badge.dart';
import '../data/finance_models.dart';
import '../data/finance_repository.dart';
import 'finance_widgets.dart';
import 'secretary_transactions_profile_screens.dart';
import 'treasurer_bill_management_screen.dart';
import 'treasurer_common.dart';
import 'treasurer_profile_and_ledger_screens.dart';

class SecretaryFinancialReportsScreen extends StatefulWidget {
  const SecretaryFinancialReportsScreen({
    super.key,
    required this.repository,
    required this.membership,
    required this.onRatesChanged,
    this.refreshVersion = 0,
  });

  final FinanceRepository repository;
  final SocietyMembership membership;
  final VoidCallback onRatesChanged;
  final int refreshVersion;

  @override
  State<SecretaryFinancialReportsScreen> createState() =>
      _SecretaryFinancialReportsScreenState();
}

class _SecretaryFinancialReportsScreenState
    extends State<SecretaryFinancialReportsScreen> {
  late Future<_SecretaryReportsPayload> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void didUpdateWidget(covariant SecretaryFinancialReportsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshVersion != oldWidget.refreshVersion) {
      _future = _load();
    }
  }

  Future<_SecretaryReportsPayload> _load() async {
    final results = await Future.wait<Object>([
      widget.repository.getDashboard(
        widget.membership.societyId,
        role: widget.membership.role,
      ),
      widget.repository.listFlats(
        widget.membership.societyId,
        role: widget.membership.role,
      ),
      widget.repository.listBills(
        widget.membership.societyId,
        role: widget.membership.role,
      ),
      widget.repository.listPayments(
        widget.membership.societyId,
        role: widget.membership.role,
      ),
    ]);
    return _SecretaryReportsPayload(
      dashboard: results[0] as FinanceDashboard,
      flats: results[1] as List<FinanceFlat>,
      bills: (results[2] as FinancePage<FinanceBill>).items,
      payments: (results[3] as FinancePage<FinancePayment>).items,
    );
  }

  Future<void> _refresh() async {
    final next = _load();
    setState(() {
      _future = next;
    });
    await next;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: const Text(
          'Financial Reports',
          style: TextStyle(
            color: AppColors.navy,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          TreasurerSwitchDashboardButton(membership: widget.membership),
          IconButton(
            tooltip: 'Refresh reports',
            icon: const Icon(Icons.refresh, color: AppColors.navy),
            onPressed: _refresh,
          ),
        ],
      ),
      body: FutureBuilder<_SecretaryReportsPayload>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const FinanceLoadingState(
              label: 'Loading financial reports…',
            );
          }
          if (snapshot.hasError && !snapshot.hasData) {
            return FinanceErrorState(
              error: snapshot.error!,
              onRetry: _refresh,
            );
          }

          final data = snapshot.data!;
          final dashboard = data.dashboard;
          final flatCompliance = dashboard.flatCompliance;
          final shopCompliance = dashboard.shopCompliance;
          final recoveryRate = dashboard.billedAmount > 0
              ? (dashboard.collectedAmount / dashboard.billedAmount * 100)
                    .clamp(0.0, 100.0)
              : 0.0;
          final channelTotals = _computeChannelTotals(data.payments);
          final wingStats = _computeWingStats(data.flats, data.bills);

          return RefreshIndicator(
            onRefresh: _refresh,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.membership.societyName,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Secretary Read-Only Financial Summary · ${dashboard.flatCount} Flats${dashboard.shopCount > 0 ? ' · ${dashboard.shopCount} Shops' : ''}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Overall Collection Recovery: ${recoveryRate.toStringAsFixed(1)}%',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.navy,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Live collection overview',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                        const SizedBox(height: 14),
                        _ReportRow(
                          head: 'Billed to date',
                          amount: AppFormatters.formatCurrency(
                            dashboard.billedAmount,
                          ),
                        ),
                        _ReportRow(
                          head: 'Confirmed receipts',
                          amount: AppFormatters.formatCurrency(
                            dashboard.collectedAmount,
                          ),
                        ),
                        _ReportRow(
                          head: 'Outstanding dues',
                          amount: AppFormatters.formatCurrency(
                            dashboard.outstandingAmount,
                          ),
                        ),
                        _ReportRow(
                          head: 'Overdue bills exposure',
                          amount:
                              '${dashboard.overdueCount} · ${AppFormatters.formatCurrency(dashboard.overdueAmount)}',
                        ),
                        _ReportRow(
                          head: 'Pending Treasurer verification',
                          amount:
                              '${dashboard.pendingVerificationCount} · ${AppFormatters.formatCurrency(dashboard.pendingVerificationAmount)}',
                        ),
                        if (flatCompliance != null)
                          _ReportRow(
                            head: 'Flats with paid status',
                            amount:
                                '${flatCompliance.fullyPaidFlats} / ${flatCompliance.billedFlats}',
                          ),
                        if (shopCompliance != null)
                          _ReportRow(
                            head: 'Shops with paid status',
                            amount:
                                '${shopCompliance.fullyPaidShops} / ${shopCompliance.billedShops}',
                          ),
                        const Divider(height: 20, color: AppColors.border),
                        _ReportRow(
                          head: 'Total confirmed collections',
                          amount: AppFormatters.formatCurrency(
                            dashboard.collectedAmount,
                          ),
                          isTotal: true,
                          totalColor: AppColors.success,
                        ),
                      ],
                    ),
                  ),
                  if (dashboard.residentialSummary != null ||
                      dashboard.shopSummary != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Residential vs Commercial Breakdown',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppColors.navy,
                            ),
                          ),
                          const SizedBox(height: 14),
                          if (dashboard.residentialSummary != null) ...[
                            _ReportRow(
                              head: 'Residential flats billed',
                              amount: AppFormatters.formatCurrency(
                                dashboard.residentialSummary!.billedAmount,
                              ),
                            ),
                            _ReportRow(
                              head: 'Residential flats collected',
                              amount: AppFormatters.formatCurrency(
                                dashboard.residentialSummary!.collectedAmount,
                              ),
                            ),
                          ],
                          if (dashboard.shopSummary != null) ...[
                            _ReportRow(
                              head: 'Commercial shops billed',
                              amount: AppFormatters.formatCurrency(
                                dashboard.shopSummary!.billedAmount,
                              ),
                            ),
                            _ReportRow(
                              head: 'Commercial shops collected',
                              amount: AppFormatters.formatCurrency(
                                dashboard.shopSummary!.collectedAmount,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Verified Payment Channel Mix',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                        const SizedBox(height: 14),
                        _ReportRow(
                          head: 'Online Gateway (Razorpay / UPI)',
                          amount: AppFormatters.formatCurrency(
                            channelTotals['online'] ?? 0,
                          ),
                        ),
                        _ReportRow(
                          head: 'Offline UPI Transfers',
                          amount: AppFormatters.formatCurrency(
                            channelTotals['upi'] ?? 0,
                          ),
                        ),
                        _ReportRow(
                          head: 'NEFT / IMPS / Bank Transfers',
                          amount: AppFormatters.formatCurrency(
                            channelTotals['bank_transfer'] ?? 0,
                          ),
                        ),
                        _ReportRow(
                          head: 'Cheque / DD / Cash Desk',
                          amount: AppFormatters.formatCurrency(
                            channelTotals['other_offline'] ?? 0,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Wing-Wise Recovery Health',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                        const SizedBox(height: 14),
                        if (wingStats.isEmpty)
                          const Text(
                            'No wing billing data available yet.',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          )
                        else
                          for (final stat in wingStats)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          'Wing ${stat.wing} (${stat.paidCount}/${stat.flatCount} Settled)',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.navy,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        'Dues: ${AppFormatters.formatCurrency(stat.outstandingAmount)}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: stat.outstandingAmount > 0
                                              ? AppColors.error
                                              : AppColors.success,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(3),
                                    child: LinearProgressIndicator(
                                      value: (stat.collectionRate / 100).clamp(
                                        0.0,
                                        1.0,
                                      ),
                                      backgroundColor: AppColors.fieldFill,
                                      color: stat.collectionRate >= 80
                                          ? AppColors.success
                                          : (stat.collectionRate >= 50
                                                ? AppColors.blue
                                                : const Color(0xFFE65100)),
                                      minHeight: 7,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  _ReportActionTile(
                    icon: Icons.assessment_outlined,
                    title: 'Overall Collection Overview',
                    subtitle: 'Inspect charge head realization and recovery.',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => SecretaryCollectionScreen(
                          repository: widget.repository,
                          membership: widget.membership,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _ReportActionTile(
                    icon: Icons.receipt_long_outlined,
                    title: 'Society Bills Overview (Read-Only)',
                    subtitle:
                        'Filter flat and commercial shop bills across cycles.',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => SecretaryBillsOverviewScreen(
                          repository: widget.repository,
                          membership: widget.membership,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _ReportActionTile(
                    icon: Icons.history_edu_outlined,
                    title: 'Audit & Transaction Log',
                    subtitle: 'Read-only society payment trail and receipts.',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => SecretaryTransactionsScreen(
                          repository: widget.repository,
                          membership: widget.membership,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _ReportActionTile(
                    icon: Icons.verified_outlined,
                    title: 'Confirmed Society Receipts',
                    subtitle: 'Open issued official society receipts.',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => TreasurerReceiptsArchiveScreen(
                          repository: widget.repository,
                          membership: widget.membership,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _ReportActionTile(
                    icon: Icons.tune,
                    title: 'Maintenance & Parking Rates',
                    subtitle: 'Configure society flat, shop, and parking rates.',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => TreasurerRatesScreen(
                          repository: widget.repository,
                          membership: widget.membership,
                          onChanged: widget.onRatesChanged,
                        ),
                      ),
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

class SecretaryCollectionScreen extends StatefulWidget {
  const SecretaryCollectionScreen({
    super.key,
    required this.repository,
    required this.membership,
  });

  final FinanceRepository repository;
  final SocietyMembership membership;

  @override
  State<SecretaryCollectionScreen> createState() =>
      _SecretaryCollectionScreenState();
}

class _SecretaryCollectionScreenState extends State<SecretaryCollectionScreen> {
  late Future<
    ({FinanceDashboard dashboard, List<FinanceBill> bills, List<FinanceReceipt> receipts})
  >
  _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<
    ({FinanceDashboard dashboard, List<FinanceBill> bills, List<FinanceReceipt> receipts})
  >
  _load() async {
    final results = await Future.wait<Object>([
      widget.repository.getDashboard(
        widget.membership.societyId,
        role: widget.membership.role,
      ),
      widget.repository.listBills(
        widget.membership.societyId,
        role: widget.membership.role,
      ),
      widget.repository.listReceipts(
        widget.membership.societyId,
        role: widget.membership.role,
      ),
    ]);
    return (
      dashboard: results[0] as FinanceDashboard,
      bills: (results[1] as FinancePage<FinanceBill>).items,
      receipts: (results[2] as FinancePage<FinanceReceipt>).items,
    );
  }

  Future<void> _refresh() async {
    final next = _load();
    setState(() {
      _future = next;
    });
    await next;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: const Text(
          'Overall Collection Overview',
          style: TextStyle(
            color: AppColors.navy,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh overview',
            icon: const Icon(Icons.refresh, color: AppColors.navy),
            onPressed: _refresh,
          ),
        ],
      ),
      body: FutureBuilder(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const FinanceLoadingState(
              label: 'Loading collection overview…',
            );
          }
          if (snapshot.hasError && !snapshot.hasData) {
            return FinanceErrorState(
              error: snapshot.error!,
              onRetry: _refresh,
            );
          }

          final data = snapshot.data!;
          final dashboard = data.dashboard;
          final totalBilled = dashboard.billedAmount;
          final totalCollected = dashboard.collectedAmount;
          final totalPending = dashboard.outstandingAmount;
          final rate = totalBilled > 0
              ? (totalCollected / totalBilled * 100).clamp(0.0, 100.0)
              : 0.0;

          final chargeTotals = <String, double>{};
          for (final bill in data.bills.where((b) => b.status == 'paid')) {
            if (bill.charges.isEmpty) {
              final key = bill.isShopBill ? 'Commercial Shop Maintenance' : 'Maintenance Charges';
              chargeTotals[key] = (chargeTotals[key] ?? 0) + bill.totalAmount;
            } else {
              for (final entry in bill.charges.entries) {
                if (entry.value <= 0) continue;
                final label = bill.isShopBill && entry.key == 'maintenance'
                    ? 'Commercial Shop Maintenance'
                    : treasurerChargeLabel(entry.key);
                chargeTotals[label] = (chargeTotals[label] ?? 0) + entry.value;
              }
            }
          }
          if (chargeTotals.isEmpty && data.receipts.isNotEmpty) {
            for (final receipt in data.receipts) {
              final label = receipt.isShopReceipt && receipt.chargeType == 'maintenance'
                  ? 'Commercial Shop Maintenance'
                  : treasurerChargeLabel(receipt.chargeType);
              chargeTotals[label] =
                  (chargeTotals[label] ?? 0) + receipt.amountReceived;
            }
          }
          final realizedHeadTotal = chargeTotals.values.fold<double>(
            0,
            (sum, val) => sum + val,
          );

          return RefreshIndicator(
            onRefresh: _refresh,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.fieldFill,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: const Row(
                      children: [
                        Icon(
                          Icons.visibility,
                          size: 16,
                          color: AppColors.navy,
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Secretary View: Read-only summary of society collection',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.navy,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: MetricCard(
                            title: 'Total Invoiced',
                            value: AppFormatters.formatCurrency(totalBilled),
                            subtitle:
                                '${dashboard.flatCount} Flats${dashboard.shopCount > 0 ? ' · ${dashboard.shopCount} Shops' : ''}',
                            icon: Icons.receipt,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: MetricCard(
                            title: 'Total Realized',
                            value: AppFormatters.formatCurrency(totalCollected),
                            subtitle: '${rate.toStringAsFixed(1)}% collected',
                            icon: Icons.check_circle_outline,
                            iconColor: AppColors.success,
                            iconBgColor: AppColors.successSoft,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Collection Realization Rate',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                        const SizedBox(height: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: (rate / 100).clamp(0.0, 1.0),
                            minHeight: 12,
                            backgroundColor: AppColors.fieldFill,
                            color: AppColors.success,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                'Collected: ${AppFormatters.formatCurrency(totalCollected)}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.success,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                'Pending: ${AppFormatters.formatCurrency(totalPending)}',
                                textAlign: TextAlign.end,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.error,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Realized Collections by Charge Head',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                        const SizedBox(height: 14),
                        if (chargeTotals.isEmpty)
                          const Text(
                            'No settled charge-head collections recorded yet.',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          )
                        else
                          for (final entry in chargeTotals.entries)
                            _ChargeHeadRow(
                              head: entry.key,
                              amount: AppFormatters.formatCurrency(entry.value),
                              share: realizedHeadTotal > 0
                                  ? '${(entry.value / realizedHeadTotal * 100).round()}%'
                                  : '0%',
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

class SecretaryBillsOverviewScreen extends StatefulWidget {
  const SecretaryBillsOverviewScreen({
    super.key,
    required this.repository,
    required this.membership,
  });

  final FinanceRepository repository;
  final SocietyMembership membership;

  @override
  State<SecretaryBillsOverviewScreen> createState() =>
      _SecretaryBillsOverviewScreenState();
}

class _SecretaryBillsOverviewScreenState
    extends State<SecretaryBillsOverviewScreen> {
  String _selectedStatus = 'All';
  String _unitFilter = 'all';
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  late Future<FinancePage<FinanceBill>> _future;
  final List<FinanceBill> _extraBills = [];
  bool _loadingMore = false;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<FinancePage<FinanceBill>> _load() => widget.repository.listBills(
    widget.membership.societyId,
    role: widget.membership.role,
  );

  Future<void> _refresh() async {
    _extraBills.clear();
    final next = _load();
    setState(() {
      _future = next;
    });
    await next;
  }

  Future<void> _loadMore(FinancePage<FinanceBill> data) async {
    if (_loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final loaded = data.items.length + _extraBills.length;
      final nextPage = await widget.repository.listBills(
        widget.membership.societyId,
        role: widget.membership.role,
        page: loaded ~/ 100 + 1,
      );
      if (mounted) {
        setState(() => _extraBills.addAll(nextPage.items));
      }
    } on ApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: const Text(
          'Society Bills Overview',
          style: TextStyle(
            color: AppColors.navy,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh bills',
            icon: const Icon(Icons.refresh, color: AppColors.navy),
            onPressed: _refresh,
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: AppColors.blueSoft,
            child: const Row(
              children: [
                Icon(Icons.shield_outlined, size: 16, color: AppColors.blue),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Secretary View: Read-only billing ledger · Bill generation is managed by the Treasurer.',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<FinancePage<FinanceBill>>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData) {
                  return const FinanceLoadingState(
                    label: 'Loading society bills…',
                  );
                }
                if (snapshot.hasError && !snapshot.hasData) {
                  return FinanceErrorState(
                    error: snapshot.error!,
                    onRetry: _refresh,
                  );
                }

                final page = snapshot.data!;
                final allBills = [...page.items, ..._extraBills];
                final filtered = allBills.where((bill) {
                  if (_unitFilter == 'flat' && bill.isShopBill) return false;
                  if (_unitFilter == 'shop' && !bill.isShopBill) return false;
                  if (_selectedStatus != 'All' &&
                      bill.status != _selectedStatus) {
                    return false;
                  }
                  if (_searchQuery.isNotEmpty) {
                    final q = _searchQuery.toLowerCase();
                    if (!bill.billNumber.toLowerCase().contains(q) &&
                        !bill.unitDisplayLabel.toLowerCase().contains(q) &&
                        !bill.billingPeriod.toLowerCase().contains(q)) {
                      return false;
                    }
                  }
                  return true;
                }).toList(growable: false);

                return Column(
                  children: [
                    Container(
                      color: AppColors.surface,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      child: Column(
                        children: [
                          TextField(
                            controller: _searchController,
                            onChanged: (val) =>
                                setState(() => _searchQuery = val.trim()),
                            decoration: InputDecoration(
                              hintText: 'Search by bill number, flat, or shop...',
                              prefixIcon: const Icon(
                                Icons.search,
                                color: AppColors.navy,
                              ),
                              suffixIcon: _searchQuery.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(Icons.clear),
                                      onPressed: () {
                                        _searchController.clear();
                                        setState(() => _searchQuery = '');
                                      },
                                    )
                                  : null,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                _BillFilterChip(
                                  label: 'All Units',
                                  isSelected: _unitFilter == 'all',
                                  onSelect: () =>
                                      setState(() => _unitFilter = 'all'),
                                ),
                                _BillFilterChip(
                                  label: 'Residential flats',
                                  isSelected: _unitFilter == 'flat',
                                  onSelect: () =>
                                      setState(() => _unitFilter = 'flat'),
                                ),
                                _BillFilterChip(
                                  label: 'Commercial shops',
                                  isSelected: _unitFilter == 'shop',
                                  onSelect: () =>
                                      setState(() => _unitFilter = 'shop'),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                _BillFilterChip(
                                  label: 'All',
                                  isSelected: _selectedStatus == 'All',
                                  onSelect: () =>
                                      setState(() => _selectedStatus = 'All'),
                                ),
                                _BillFilterChip(
                                  label: 'Unpaid',
                                  isSelected: _selectedStatus == 'unpaid',
                                  onSelect: () => setState(
                                    () => _selectedStatus = 'unpaid',
                                  ),
                                ),
                                _BillFilterChip(
                                  label: 'Paid',
                                  isSelected: _selectedStatus == 'paid',
                                  onSelect: () =>
                                      setState(() => _selectedStatus = 'paid'),
                                ),
                                _BillFilterChip(
                                  label: 'Overdue',
                                  isSelected: _selectedStatus == 'overdue',
                                  onSelect: () => setState(
                                    () => _selectedStatus = 'overdue',
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: filtered.isEmpty
                          ? RefreshIndicator(
                              onRefresh: _refresh,
                              child: ListView(
                                physics: const AlwaysScrollableScrollPhysics(),
                                children: const [
                                  SizedBox(height: 80),
                                  EmptyStateView(
                                    icon: Icons.receipt_long_outlined,
                                    title: 'No Bills Found',
                                    message:
                                        'No bills match the current search or filters.',
                                  ),
                                ],
                              ),
                            )
                          : RefreshIndicator(
                              onRefresh: _refresh,
                              child: ListView.builder(
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding: const EdgeInsets.all(16),
                                itemCount:
                                    filtered.length +
                                    (allBills.length < page.total ? 1 : 0),
                                itemBuilder: (context, index) {
                                  if (index >= filtered.length) {
                                    return Center(
                                      child: OutlinedButton(
                                        onPressed: _loadingMore
                                            ? null
                                            : () => _loadMore(page),
                                        child: _loadingMore
                                            ? const SizedBox.square(
                                                dimension: 18,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                    ),
                                              )
                                            : const Text('Load more bills'),
                                      ),
                                    );
                                  }
                                  final bill = filtered[index];
                                  return Container(
                                    margin: const EdgeInsets.only(bottom: 10),
                                    decoration: BoxDecoration(
                                      color: AppColors.surface,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: AppColors.border,
                                      ),
                                    ),
                                    child: ListTile(
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 6,
                                          ),
                                      onTap: () => Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              TreasurerBillBreakdownScreen(
                                                repository: widget.repository,
                                                membership: widget.membership,
                                                bill: bill,
                                              ),
                                        ),
                                      ),
                                      leading: CircleAvatar(
                                        backgroundColor: AppColors.blueSoft,
                                        child: Icon(
                                          bill.isShopBill
                                              ? Icons.storefront_outlined
                                              : Icons.apartment_outlined,
                                          color: AppColors.navy,
                                          size: 20,
                                        ),
                                      ),
                                      title: Text(
                                        '${bill.unitDisplayLabel} · ${bill.billingPeriod}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.navy,
                                        ),
                                      ),
                                      subtitle: Text(
                                        bill.isShopBill
                                            ? '${bill.unitDisplayLabel} · Commercial · ${bill.billNumber}'
                                            : '${bill.billNumber} · Due ${AppFormatters.formatDate(bill.dueDate)}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                      trailing: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          Text(
                                            AppFormatters.formatCurrency(
                                              bill.totalAmount,
                                            ),
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.navy,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          StatusBadge(status: bill.status),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SecretaryReportsPayload {
  const _SecretaryReportsPayload({
    required this.dashboard,
    required this.flats,
    required this.bills,
    required this.payments,
  });

  final FinanceDashboard dashboard;
  final List<FinanceFlat> flats;
  final List<FinanceBill> bills;
  final List<FinancePayment> payments;
}

class _WingRecoveryStat {
  const _WingRecoveryStat({
    required this.wing,
    required this.flatCount,
    required this.paidCount,
    required this.outstandingAmount,
    required this.collectionRate,
  });

  final String wing;
  final int flatCount;
  final int paidCount;
  final double outstandingAmount;
  final double collectionRate;
}

Map<String, double> _computeChannelTotals(List<FinancePayment> payments) {
  final totals = <String, double>{
    'online': 0,
    'upi': 0,
    'bank_transfer': 0,
    'other_offline': 0,
  };
  for (final p in payments.where((p) => p.status == 'completed')) {
    if (p.paymentMethod != 'offline') {
      totals['online'] = (totals['online'] ?? 0) + p.amount;
    } else {
      final mode = (p.offlineMode ?? '').toLowerCase();
      if (mode == 'upi') {
        totals['upi'] = (totals['upi'] ?? 0) + p.amount;
      } else if (mode == 'bank_transfer' || mode == 'neft' || mode == 'imps') {
        totals['bank_transfer'] = (totals['bank_transfer'] ?? 0) + p.amount;
      } else {
        totals['other_offline'] = (totals['other_offline'] ?? 0) + p.amount;
      }
    }
  }
  return totals;
}

List<_WingRecoveryStat> _computeWingStats(
  List<FinanceFlat> flats,
  List<FinanceBill> bills,
) {
  final wings = flats.map((f) => f.wing).toSet().toList()..sort();
  final flatBills = bills.where((b) => !b.isShopBill).toList(growable: false);
  return wings.map((wing) {
    final wingFlats = flats.where((f) => f.wing == wing).toList();
    var paidCount = 0;
    var billed = 0.0;
    var collected = 0.0;
    var outstanding = 0.0;
    for (final flat in wingFlats) {
      final matching = flatBills.where((b) => b.flatId == flat.id).toList();
      final unpaid = matching.where((b) => b.status != 'paid');
      if (matching.isNotEmpty && unpaid.isEmpty) paidCount++;
      for (final b in matching) {
        billed += b.totalAmount;
        if (b.status == 'paid') {
          collected += b.totalAmount;
        } else {
          outstanding += b.totalAmount;
        }
      }
    }
    final rate = billed > 0 ? (collected / billed * 100) : 0.0;
    return _WingRecoveryStat(
      wing: wing,
      flatCount: wingFlats.length,
      paidCount: paidCount,
      outstandingAmount: outstanding,
      collectionRate: rate,
    );
  }).toList(growable: false);
}

class _ReportRow extends StatelessWidget {
  const _ReportRow({
    required this.head,
    required this.amount,
    this.isTotal = false,
    this.totalColor,
  });

  final String head;
  final String amount;
  final bool isTotal;
  final Color? totalColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              head,
              style: TextStyle(
                fontSize: isTotal ? 13 : 12,
                fontWeight: isTotal ? FontWeight.w700 : FontWeight.w500,
                color: isTotal ? AppColors.navy : AppColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              amount,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: isTotal ? 15 : 13,
                fontWeight: isTotal ? FontWeight.w700 : FontWeight.w600,
                color:
                    totalColor ??
                    (isTotal ? AppColors.navy : AppColors.textPrimary),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChargeHeadRow extends StatelessWidget {
  const _ChargeHeadRow({
    required this.head,
    required this.amount,
    required this.share,
  });

  final String head;
  final String amount;
  final String share;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              head,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            amount,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColors.navy,
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: AppColors.blueSoft,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              share,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: AppColors.navy,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReportActionTile extends StatelessWidget {
  const _ReportActionTile({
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
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: ListTile(
        onTap: onTap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        leading: Icon(icon, color: AppColors.navy),
        title: Text(
          title,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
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

class _BillFilterChip extends StatelessWidget {
  const _BillFilterChip({
    required this.label,
    required this.isSelected,
    required this.onSelect,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(label),
        selected: isSelected,
        onSelected: (_) => onSelect(),
        selectedColor: AppColors.navy,
        labelStyle: TextStyle(
          color: isSelected ? Colors.white : AppColors.textPrimary,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
