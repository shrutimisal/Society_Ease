import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../data/society_provider.dart';
import '../../shared/widgets/metric_card.dart';

class CollectionReportsScreen extends StatelessWidget {
  const CollectionReportsScreen({super.key});

  void _simulateExport(BuildContext context, String type) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Simulating export of Collection Report as $type...'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = SocietyProvider.of(context);
    final totalBilled = repo.totalBilledAmount;
    final totalCollected = repo.totalCollectedAmount;
    final wingAnalytics = repo.wingAnalytics;
    final completedPayments = repo.payments
        .where((payment) => payment.status == 'completed')
        .toList();
    final channelTotals = <String, double>{
      'UPI AutoPay & Direct QR': 0,
      'Bank Transfer': 0,
      'Cheque / Other': 0,
    };
    for (final payment in completedPayments) {
      final method = payment.method.toLowerCase();
      final channel = method.contains('upi')
          ? 'UPI AutoPay & Direct QR'
          : (method.contains('bank') ||
                method.contains('neft') ||
                method.contains('rtgs') ||
                method.contains('imps'))
          ? 'Bank Transfer'
          : 'Cheque / Other';
      channelTotals[channel] = channelTotals[channel]! + payment.amount;
    }

    String channelPercentage(double amount) => totalCollected == 0
        ? '0%'
        : '${(amount / totalCollected * 100).round()}%';

    // Defaulters (flats with overdue or unpaid dues > 4000)
    final defaulters = repo.flats.where((f) => f.currentDue > 0).toList()
      ..sort((a, b) => b.currentDue.compareTo(a.currentDue));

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
          PopupMenuButton<String>(
            icon: const Icon(Icons.download_outlined, color: AppColors.navy),
            tooltip: 'Export Report',
            onSelected: (val) => _simulateExport(context, val),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'PDF', child: Text('Export as PDF')),
              PopupMenuItem(
                value: 'Excel',
                child: Text('Export as Excel (XLSX)'),
              ),
              PopupMenuItem(value: 'CSV', child: Text('Export as CSV')),
            ],
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // High Level Metrics
            Row(
              children: [
                Expanded(
                  child: MetricCard(
                    title: 'Total Billed',
                    value: AppFormatters.formatCurrency(totalBilled),
                    subtitle: '140 Flats invoiced',
                    icon: Icons.receipt_long,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: MetricCard(
                    title: 'Total Realized',
                    value: AppFormatters.formatCurrency(totalCollected),
                    subtitle:
                        '${repo.collectionPercentage.toStringAsFixed(1)}% recovery rate',
                    icon: Icons.account_balance_wallet,
                    iconColor: AppColors.success,
                    iconBgColor: AppColors.successSoft,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 20),

            // Wing-Wise Breakdown Card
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
                  ...wingAnalytics.entries.map((e) {
                    final wing = e.key;
                    final data = e.value;
                    final paid = data['paidCount'] as int;
                    final unpaid = data['unpaidCount'] as int;
                    final dues = data['totalDues'] as double;
                    final rate = data['collectionRate'] as double;

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Wing $wing (35 Flats)',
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
                                    '$paid Paid · $unpaid Pending',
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
                              value: (rate / 100).clamp(0.0, 1.0),
                              minHeight: 8,
                              backgroundColor: AppColors.fieldFill,
                              color: rate >= 80
                                  ? AppColors.success
                                  : (rate >= 50
                                        ? AppColors.blue
                                        : AppColors.error),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${rate.toStringAsFixed(1)}% Collected',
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
                                    'Outstanding: ${AppFormatters.formatCurrency(dues)}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: dues > 0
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
                    );
                  }),
                ],
              ),
            ),

            const SizedBox(height: 20),

            // Payment Channel Distribution Card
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

            // Defaulters List
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Top Outstanding Dues (${defaulters.length} Flats)',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            ...defaulters.take(8).map((f) {
              return Container(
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
                            child: const Icon(
                              Icons.priority_high,
                              color: Color(0xFFC62828),
                              size: 16,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Flat ${f.flatNumber} · ${f.residentName}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.navy,
                                  ),
                                ),
                                Text(
                                  '${f.type} · ${f.occupancyStatus}',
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
                        AppFormatters.formatCurrency(f.currentDue),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.error,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}

class _ChannelRow extends StatelessWidget {
  final String channel;
  final String percentage;
  final String amount;

  const _ChannelRow({
    required this.channel,
    required this.percentage,
    required this.amount,
  });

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
