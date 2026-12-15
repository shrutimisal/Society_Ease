import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../auth/data/auth_models.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/metric_card.dart';
import '../data/finance_models.dart';
import '../data/finance_repository.dart';
import 'finance_widgets.dart';
import 'treasurer_common.dart';

class TreasurerReportsScreen extends StatefulWidget {
  const TreasurerReportsScreen({
    super.key,
    required this.repository,
    required this.membership,
    this.refreshVersion = 0,
  });

  final FinanceRepository repository;
  final SocietyMembership membership;
  final int refreshVersion;

  @override
  State<TreasurerReportsScreen> createState() => _TreasurerReportsScreenState();
}

class _TreasurerReportsScreenState extends State<TreasurerReportsScreen> {
  late Future<_ReportsPayload> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void didUpdateWidget(covariant TreasurerReportsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshVersion != oldWidget.refreshVersion) {
      _future = _load();
    }
  }

  Future<_ReportsPayload> _load() async {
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
    final dashboard = results[0] as FinanceDashboard;
    final flats = results[1] as List<FinanceFlat>;
    final bills = (results[2] as FinancePage<FinanceBill>).items;
    final payments = (results[3] as FinancePage<FinancePayment>).items;
    return _ReportsPayload(
      dashboard: dashboard,
      flats: flats,
      bills: bills,
      payments: payments,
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
          'Collection & Audit Reports',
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
      body: FutureBuilder<_ReportsPayload>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const FinanceLoadingState(label: 'Loading collection reports…');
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
          final recoveryRate = totalBilled > 0
              ? (totalCollected / totalBilled * 100).clamp(0.0, 100.0)
              : 0.0;

          final wingStats = _computeWingStats(data.flats, data.bills);
          final channelTotals = _computeChannelTotals(data.payments);
          final completedTotal = channelTotals.values.fold<double>(
            0,
            (sum, v) => sum + v,
          );
          final defaulters = _computeTopOutstandingUnits(data.bills);

          String channelPercentage(double amount) => completedTotal <= 0
              ? '0%'
              : '${(amount / completedTotal * 100).round()}%';

          return RefreshIndicator(
            onRefresh: _refresh,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: MetricCard(
                            title: 'Total Billed',
                            value: AppFormatters.formatCurrency(totalBilled),
                            subtitle:
                                '${dashboard.flatCount} Flats${dashboard.shopCount > 0 ? ' · ${dashboard.shopCount} Shops' : ''}',
                            icon: Icons.receipt_long,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: MetricCard(
                            title: 'Total Realized',
                            value: AppFormatters.formatCurrency(totalCollected),
                            subtitle:
                                '${recoveryRate.toStringAsFixed(1)}% recovery rate',
                            icon: Icons.account_balance_wallet,
                            iconColor: AppColors.success,
                            iconBgColor: AppColors.successSoft,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (dashboard.residentialSummary != null ||
                      dashboard.shopSummary != null) ...[
                    const SizedBox(height: 16),
                    _UnitTypeSplitCard(
                      residential: dashboard.residentialSummary,
                      shop: dashboard.shopSummary,
                      shopCompliance: dashboard.shopCompliance,
                    ),
                  ],
                  const SizedBox(height: 20),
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
                          'Wing-Wise Recovery Analysis',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (wingStats.isEmpty)
                          const Text(
                            'No wing billing statistics available yet.',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.textSecondary,
                            ),
                          )
                        else
                          for (final stat in wingStats)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          'Wing ${stat.wing} (${stat.flatCount} Flats)',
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
                                      Flexible(
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerRight,
                                          child: Text(
                                            '${stat.paidCount} Paid · ${stat.unpaidCount} Pending',
                                            style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: AppColors.textSecondary,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(4),
                                    child: LinearProgressIndicator(
                                      value: (stat.collectionRate / 100).clamp(
                                        0.0,
                                        1.0,
                                      ),
                                      minHeight: 8,
                                      backgroundColor: AppColors.fieldFill,
                                      color: stat.collectionRate >= 80
                                          ? AppColors.success
                                          : (stat.collectionRate >= 50
                                                ? AppColors.blue
                                                : AppColors.error),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '${stat.collectionRate.toStringAsFixed(1)}% Collected',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerRight,
                                          child: Text(
                                            'Outstanding: ${AppFormatters.formatCurrency(stat.outstandingAmount)}',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: stat.outstandingAmount > 0
                                                  ? AppColors.error
                                                  : AppColors.success,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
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
                          'Payment Channel Distribution',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                        const SizedBox(height: 14),
                        if (completedTotal <= 0)
                          const Text(
                            'Completed payments will populate channel distribution once recorded.',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.textSecondary,
                            ),
                          )
                        else
                          for (final entry in channelTotals.entries)
                            _ChannelRow(
                              channel: entry.key,
                              percentage: channelPercentage(entry.value),
                              amount: AppFormatters.formatCurrency(entry.value),
                            ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Top Outstanding Dues (${defaulters.length} Units)',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (defaulters.isEmpty)
                    const EmptyStateView(
                      icon: Icons.verified_outlined,
                      title: 'No Outstanding Dues',
                      message: 'All billed units are currently settled.',
                    )
                  else
                    for (final item in defaulters.take(8))
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFFEBEE),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Icon(
                                      item.isCommercial
                                          ? Icons.storefront_outlined
                                          : Icons.priority_high,
                                      color: const Color(0xFFC62828),
                                      size: 16,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.unitLabel,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.navy,
                                          ),
                                        ),
                                        Text(
                                          '${item.billCount} unpaid ${item.billCount == 1 ? 'bill' : 'bills'}${item.isCommercial ? ' · Commercial' : ''}',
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
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: Text(
                                AppFormatters.formatCurrency(item.dueAmount),
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.error,
                                ),
                              ),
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

class _ReportsPayload {
  const _ReportsPayload({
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

class _WingStat {
  const _WingStat({
    required this.wing,
    required this.flatCount,
    required this.paidCount,
    required this.unpaidCount,
    required this.outstandingAmount,
    required this.collectionRate,
  });

  final String wing;
  final int flatCount;
  final int paidCount;
  final int unpaidCount;
  final double outstandingAmount;
  final double collectionRate;
}

class _DefaulterUnit {
  const _DefaulterUnit({
    required this.unitLabel,
    required this.dueAmount,
    required this.billCount,
    required this.isCommercial,
  });

  final String unitLabel;
  final double dueAmount;
  final int billCount;
  final bool isCommercial;
}

List<_WingStat> _computeWingStats(
  List<FinanceFlat> flats,
  List<FinanceBill> bills,
) {
  final flatsByWing = <String, List<FinanceFlat>>{};
  for (final flat in flats) {
    flatsByWing.putIfAbsent(flat.wing, () => []).add(flat);
  }
  final wings = flatsByWing.keys.toList()..sort();
  return [
    for (final wing in wings)
      () {
        final wingFlats = flatsByWing[wing]!;
        final wingFlatIds = wingFlats.map((f) => f.id).toSet();
        final wingBills = bills
            .where((b) => !b.isShopBill && wingFlatIds.contains(b.flatId))
            .toList(growable: false);
        var paidFlats = 0;
        var unpaidFlats = 0;
        for (final flat in wingFlats) {
          final fBills = wingBills.where((b) => b.flatId == flat.id).toList();
          if (fBills.isNotEmpty && fBills.every((b) => b.status == 'paid')) {
            paidFlats++;
          } else if (fBills.any((b) => b.status != 'paid')) {
            unpaidFlats++;
          }
        }
        final billed = wingBills.fold<double>(
          0,
          (sum, b) => sum + b.totalAmount,
        );
        final collected = wingBills
            .where((b) => b.status == 'paid')
            .fold<double>(0, (sum, b) => sum + b.totalAmount);
        final dues = wingBills
            .where((b) => b.status != 'paid')
            .fold<double>(0, (sum, b) => sum + b.totalAmount);
        final rate = billed > 0 ? (collected / billed * 100) : 0.0;
        return _WingStat(
          wing: wing,
          flatCount: wingFlats.length,
          paidCount: paidFlats,
          unpaidCount: unpaidFlats,
          outstandingAmount: dues,
          collectionRate: rate.clamp(0.0, 100.0),
        );
      }(),
  ];
}

Map<String, double> _computeChannelTotals(List<FinancePayment> payments) {
  final totals = <String, double>{
    'Online Gateway / Razorpay': 0,
    'UPI': 0,
    'Bank Transfer (NEFT / RTGS / IMPS)': 0,
    'Cheque / DD / Cash / Other': 0,
  };
  for (final payment in payments.where((p) => p.status == 'completed')) {
    if (payment.paymentMethod == 'online') {
      totals['Online Gateway / Razorpay'] =
          totals['Online Gateway / Razorpay']! + payment.amount;
    } else {
      final mode = (payment.offlineMode ?? '').toLowerCase();
      if (mode == 'upi') {
        totals['UPI'] = totals['UPI']! + payment.amount;
      } else if (mode == 'bank_transfer') {
        totals['Bank Transfer (NEFT / RTGS / IMPS)'] =
            totals['Bank Transfer (NEFT / RTGS / IMPS)']! + payment.amount;
      } else {
        totals['Cheque / DD / Cash / Other'] =
            totals['Cheque / DD / Cash / Other']! + payment.amount;
      }
    }
  }
  return totals;
}

List<_DefaulterUnit> _computeTopOutstandingUnits(List<FinanceBill> bills) {
  final grouped = <String, ({String label, double due, int count, bool shop})>{};
  for (final bill in bills.where((b) => b.status != 'paid')) {
    final key = bill.isShopBill
        ? 'shop:${bill.shopId ?? bill.id}'
        : 'flat:${bill.flatId ?? bill.id}';
    final existing = grouped[key];
    grouped[key] = (
      label: existing?.label ?? bill.unitDisplayLabel,
      due: (existing?.due ?? 0) + bill.totalAmount,
      count: (existing?.count ?? 0) + 1,
      shop: bill.isShopBill,
    );
  }
  final list = grouped.values
      .map(
        (entry) => _DefaulterUnit(
          unitLabel: entry.label,
          dueAmount: entry.due,
          billCount: entry.count,
          isCommercial: entry.shop,
        ),
      )
      .toList();
  list.sort((a, b) => b.dueAmount.compareTo(a.dueAmount));
  return list;
}

class _UnitTypeSplitCard extends StatelessWidget {
  const _UnitTypeSplitCard({
    this.residential,
    this.shop,
    this.shopCompliance,
  });

  final FinanceUnitDashboardSummary? residential;
  final FinanceUnitDashboardSummary? shop;
  final FinanceShopCompliance? shopCompliance;

  @override
  Widget build(BuildContext context) {
    return Container(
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
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.navy,
            ),
          ),
          const SizedBox(height: 12),
          if (residential != null) ...[
            _SplitSummaryTile(
              title: 'Residential (Flats)',
              icon: Icons.apartment_outlined,
              collected: residential!.collectedAmount,
              outstanding: residential!.outstandingAmount,
            ),
            const SizedBox(height: 10),
          ],
          if (shop != null)
            _SplitSummaryTile(
              title: shopCompliance != null
                  ? 'Commercial Shops (${shopCompliance!.fullyPaidShops}/${shopCompliance!.billedShops} Settled)'
                  : 'Commercial (Shops)',
              icon: Icons.storefront_outlined,
              collected: shop!.collectedAmount,
              outstanding: shop!.outstandingAmount,
            ),
        ],
      ),
    );
  }
}

class _SplitSummaryTile extends StatelessWidget {
  const _SplitSummaryTile({
    required this.title,
    required this.icon,
    required this.collected,
    required this.outstanding,
  });

  final String title;
  final IconData icon;
  final double collected;
  final double outstanding;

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
              Icon(icon, size: 18, color: AppColors.navy),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Collected: ${AppFormatters.formatCurrency(collected)}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.success,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  'Dues: ${AppFormatters.formatCurrency(outstanding)}',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: outstanding > 0 ? AppColors.error : AppColors.success,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChannelRow extends StatelessWidget {
  const _ChannelRow({
    required this.channel,
    required this.percentage,
    required this.amount,
  });

  final String channel;
  final String percentage;
  final String amount;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            channel,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w500,
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text(
                percentage,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.navy,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                amount,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
