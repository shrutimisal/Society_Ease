import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../data/society_provider.dart';
import '../../shared/widgets/metric_card.dart';

class SecretaryCollectionScreen extends StatelessWidget {
  const SecretaryCollectionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = SocietyProvider.of(context);
    final totalBilled = repo.totalBilledAmount;
    final totalCollected = repo.totalCollectedAmount;
    final totalPending = repo.totalPendingAmount;
    final rate = repo.collectionPercentage;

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
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Read-only indicator tag
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.fieldFill,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.border),
              ),
              child: const Row(
                children: [
                  Icon(Icons.visibility, size: 16, color: AppColors.navy),
                  SizedBox(width: 8),
                  Text(
                    'Secretary View: Read-only summary of society collection',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.navy,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Top Realized vs Pending Cards
            Row(
              children: [
                Expanded(
                  child: MetricCard(
                    title: 'Total Invoiced',
                    value: AppFormatters.formatCurrency(totalBilled),
                    subtitle: '140 Flats billed',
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
                    iconColor: const Color(0xFF2E7D32),
                    iconBgColor: const Color(0xFFE8F5E9),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 16),

            // Progress Visualization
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
                      color: const Color(0xFF2E7D32),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Collected: ${AppFormatters.formatCurrency(totalCollected)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF2E7D32),
                        ),
                      ),
                      Text(
                        'Pending: ${AppFormatters.formatCurrency(totalPending)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.error,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Head-Wise Society Fund Breakdown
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
                    'Budgeted Revenue by Fund Heads',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  SizedBox(height: 14),
                  _HeadRow(
                    head: 'Society Maintenance Charges',
                    amount: '₹5,53,600',
                    share: '78%',
                  ),
                  _HeadRow(
                    head: 'Sinking Fund Reserves',
                    amount: '₹70,000',
                    share: '10%',
                  ),
                  _HeadRow(
                    head: 'Water & Common Utilities',
                    amount: '₹56,000',
                    share: '8%',
                  ),
                  _HeadRow(
                    head: 'Repair & Major Works Fund',
                    amount: '₹42,000',
                    share: '6%',
                  ),
                  _HeadRow(
                    head: 'Car Parking Allotment Fees',
                    amount: '₹70,000',
                    share: '10%',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeadRow extends StatelessWidget {
  final String head;
  final String amount;
  final String share;

  const _HeadRow({
    required this.head,
    required this.amount,
    required this.share,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            head,
            style: const TextStyle(fontSize: 13, color: AppColors.textPrimary),
          ),
          Row(
            children: [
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
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: AppColors.navy,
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
