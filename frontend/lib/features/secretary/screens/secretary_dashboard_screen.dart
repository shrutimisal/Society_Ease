import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../data/society_provider.dart';
import '../../resident/screens/notifications_screen.dart';
import '../../shared/widgets/metric_card.dart';
import 'secretary_collection_screen.dart';
import 'secretary_transactions_screen.dart';

class SecretaryDashboardScreen extends StatelessWidget {
  final Function(int) onTabChange;

  const SecretaryDashboardScreen({
    super.key,
    required this.onTabChange,
  });

  @override
  Widget build(BuildContext context) {
    final repo = SocietyProvider.of(context);
    final totalFlats = repo.totalFlatsCount;
    final paidFlats = repo.paidFlatsCount;
    final unpaidFlats = repo.unpaidFlatsCount;
    final totalCollected = repo.totalCollectedAmount;
    final totalPending = repo.totalPendingAmount;
    final collectionRate = repo.collectionPercentage;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Secretary Portal',
              style: TextStyle(
                color: AppColors.navy,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              'Anita Desai · Flat C-303 (Read-Only Governance)',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Notices & Alerts',
            icon: const Icon(Icons.notifications_outlined, color: AppColors.navy),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const NotificationsScreen()),
              );
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Read-Only Security Notice Card
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFF3E5F5),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFCE93D8)),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.shield_outlined,
                    color: Color(0xFF7A1CAC),
                    size: 22,
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Executive Read-Only Access',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF4A148C),
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'As Society Secretary, you have full visibility into financial collections, flat dues, and audit trails without payment editing or approval powers.',
                          style: TextStyle(
                            fontSize: 11,
                            color: Color(0xFF6A1B9A),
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

            // Top Metrics Grid
            Row(
              children: [
                Expanded(
                  child: MetricCard(
                    title: 'Total Collection',
                    value: AppFormatters.formatCurrency(totalCollected),
                    subtitle: '${collectionRate.toStringAsFixed(1)}% recovery',
                    icon: Icons.account_balance,
                    iconColor: const Color(0xFF2E7D32),
                    iconBgColor: const Color(0xFFE8F5E9),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const SecretaryCollectionScreen(),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: MetricCard(
                    title: 'Pending Dues',
                    value: AppFormatters.formatCurrency(totalPending),
                    subtitle: '$unpaidFlats flats with dues',
                    icon: Icons.warning_amber_rounded,
                    iconColor: AppColors.error,
                    iconBgColor: const Color(0xFFFFEBEE),
                    onTap: () => onTabChange(2),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: MetricCard(
                    title: 'Flats Compliance',
                    value: '$paidFlats / $totalFlats',
                    subtitle: '94% Occupancy rate',
                    icon: Icons.apartment,
                    iconColor: AppColors.navy,
                    iconBgColor: AppColors.blueSoft,
                    onTap: () => onTabChange(1),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: MetricCard(
                    title: 'Active Defaulters',
                    value: '$unpaidFlats',
                    subtitle: 'Requires notice tracking',
                    icon: Icons.person_off_outlined,
                    iconColor: const Color(0xFFE65100),
                    iconBgColor: const Color(0xFFFFF3E0),
                    onTap: () => onTabChange(2),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 24),

            // Quick Sections Navigation
            const Text(
              'Governance & Monitoring Sections',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(height: 12),

            _NavOptionTile(
              icon: Icons.assessment_outlined,
              title: 'Overall Collection Overview',
              subtitle:
                  'View total realized maintenance, water and fund reserves.',
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const SecretaryCollectionScreen(),
                  ),
                );
              },
            ),
            const SizedBox(height: 8),
            _NavOptionTile(
              icon: Icons.apartment_outlined,
              title: 'Flat-Wise Payment Status',
              subtitle: 'Check compliance status across all 140 flats.',
              onTap: () => onTabChange(1),
            ),
            const SizedBox(height: 8),
            _NavOptionTile(
              icon: Icons.warning_amber_outlined,
              title: 'Pending Dues & Defaulter Tracker',
              subtitle: 'Flats with overdue payments and notice history.',
              onTap: () => onTabChange(2),
            ),
            const SizedBox(height: 8),
            _NavOptionTile(
              icon: Icons.pie_chart_outline,
              title: 'Society Financial Statements',
              subtitle: 'Balance sheet, Sinking fund, and Annual budgets.',
              onTap: () => onTabChange(3),
            ),
            const SizedBox(height: 8),
            _NavOptionTile(
              icon: Icons.history_edu_outlined,
              title: 'Audit & Transaction Log',
              subtitle: 'Read-only society banking and credit transactions.',
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const SecretaryTransactionsScreen(),
                  ),
                );
              },
            ),

            const SizedBox(height: 24),

            // Wing Health Summary
            const Text(
              'Wing-Wise Recovery Health',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(height: 10),

            ...repo.wingAnalytics.entries.map((e) {
              final wing = e.key;
              final data = e.value;
              final rate = (data['collectionRate'] as double).clamp(0.0, 100.0);
              final dues = data['totalDues'] as double;
              final paid = data['paidCount'] as int;
              final total = data['totalFlats'] as int;

              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Wing $wing ($paid/$total Paid)',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                        Text(
                          'Dues: ${AppFormatters.formatCurrency(dues)}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: dues > 0 ? AppColors.error : const Color(0xFF2E7D32),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(
                      value: rate / 100,
                      backgroundColor: AppColors.fieldFill,
                      color: rate >= 80
                          ? const Color(0xFF2E7D32)
                          : (rate >= 50 ? AppColors.blue : const Color(0xFFE65100)),
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(3),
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

class _NavOptionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _NavOptionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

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
