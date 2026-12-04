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

    // Defaulters (flats with overdue or unpaid dues > 4000)
    final defaulters = repo.flats
        .where((f) => f.currentDue > 0)
        .toList()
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
              PopupMenuItem(value: 'Excel', child: Text('Export as Excel (XLSX)')),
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
                    iconColor: const Color(0xFF2E7D32),
                    iconBgColor: const Color(0xFFE8F5E9),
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
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Wing $wing (35 Flats)',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.navy,
                                ),
                              ),
                              Text(
                                '$paid Paid · $unpaid Pending',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textSecondary,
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
                                  ? const Color(0xFF2E7D32)
                                  : (rate >= 50
                                      ? AppColors.blue
                                      : const Color(0xFFE65100)),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '${rate.toStringAsFixed(1)}% Collected',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              Text(
                                'Outstanding: ${AppFormatters.formatCurrency(dues)}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: dues > 0
                                      ? AppColors.error
                                      : const Color(0xFF2E7D32),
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
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Payment Channel Distribution',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  SizedBox(height: 14),
                  _ChannelRow(
                    channel: 'UPI AutoPay & Direct QR',
                    percentage: '62%',
                    amount: '₹3,59,600',
                  ),
                  _ChannelRow(
                    channel: 'Net Banking (IMPS / NEFT)',
                    percentage: '24%',
                    amount: '₹1,39,200',
                  ),
                  _ChannelRow(
                    channel: 'Cheque Drop / Society Counter',
                    percentage: '14%',
                    amount: '₹81,200',
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            // Defaulters List
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Top Outstanding Dues (${defaulters.length} Flats)',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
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
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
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
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Flat ${f.flatNumber} · ${f.residentName}',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppColors.navy,
                              ),
                            ),
                            Text(
                              '${f.type} · ${f.occupancyStatus}',
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    Text(
                      AppFormatters.formatCurrency(f.currentDue),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppColors.error,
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
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            channel,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w500,
            ),
          ),
          Row(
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
