import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../data/society_provider.dart';
import '../../prototype/resident/screens/demo_notifications_screen.dart';
import '../../shared/screens/maintenance_configuration_screen.dart';
import '../../shared/widgets/metric_card.dart';
import 'secretary_collection_screen.dart';
import 'secretary_transactions_screen.dart';

class SecretaryDashboardScreen extends StatelessWidget {
  final Function(int) onTabChange;

  const SecretaryDashboardScreen({super.key, required this.onTabChange});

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
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Notices & Alerts',
            icon: const Icon(
              Icons.notifications_outlined,
              color: AppColors.navy,
            ),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const DemoNotificationsScreen(),
                ),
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
            // Secretary governance and configuration permissions.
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
                children: [
                  Icon(Icons.shield_outlined, color: AppColors.blue, size: 22),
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
                          'Review collections and audit trails, and configure maintenance and parking rates. Payment verification remains with the Treasurer.',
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

            // Top Metrics Grid
            Row(
              children: [
                Expanded(
                  child: MetricCard(
                    title: 'Total Collection',
                    value: AppFormatters.formatCurrency(totalCollected),
                    subtitle: '${collectionRate.toStringAsFixed(1)}% recovery',
                    icon: Icons.account_balance,
                    iconColor: AppColors.success,
                    iconBgColor: AppColors.successSoft,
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
                    subtitle: 'All flats included in billing',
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
                    iconColor: AppColors.error,
                    iconBgColor: AppColors.errorSoft,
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
                    title: 'Total Billed',
                    value: AppFormatters.formatCurrency(repo.totalBilledAmount),
                    subtitle: 'Across billing cycles',
                    icon: Icons.receipt_long_outlined,
                    iconColor: AppColors.navy,
                    iconBgColor: AppColors.blueSoft,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: MetricCard(
                    title: 'Overdue Bills',
                    value: '${repo.overdueBillCount}',
                    subtitle: 'Past their due date',
                    icon: Icons.event_busy_outlined,
                    iconColor: AppColors.error,
                    iconBgColor: const Color(0xFFFFEBEE),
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
            const SizedBox(height: 8),
            _NavOptionTile(
              icon: Icons.tune,
              title: 'Maintenance & Parking Configuration',
              subtitle: 'Edit category, area, default and flat-specific rates.',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const MaintenanceConfigurationScreen(),
                ),
              ),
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
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Wing $wing ($paid/$total Paid)',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Dues: ${AppFormatters.formatCurrency(dues)}',
                          textAlign: TextAlign.right,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: dues > 0
                                ? AppColors.error
                                : AppColors.success,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(
                      value: rate / 100,
                      backgroundColor: AppColors.fieldFill,
                      color: rate >= 80
                          ? AppColors.success
                          : (rate >= 50
                                ? AppColors.blue
                                : const Color(0xFFE65100)),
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
