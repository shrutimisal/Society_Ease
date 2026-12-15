import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../data/society_provider.dart';
import '../../prototype/resident/screens/demo_notifications_screen.dart';
import '../../shared/screens/maintenance_configuration_screen.dart';
import '../../shared/widgets/metric_card.dart';
import 'generate_bills_screen.dart';
import 'verification_details_screen.dart';

class TreasurerDashboardScreen extends StatelessWidget {
  final Function(int) onTabChange;

  const TreasurerDashboardScreen({super.key, required this.onTabChange});

  @override
  Widget build(BuildContext context) {
    final repo = SocietyProvider.of(context);
    final totalCollected = repo.totalCollectedAmount;
    final totalPending = repo.totalPendingAmount;
    final pendingCount = repo.pendingVerificationCount;
    final paidFlats = repo.paidFlatsCount;
    final totalFlats = repo.totalFlatsCount;
    final pendingSubmissions = repo.offlineSubmissions
        .where((s) => s.status == 'pending_verification')
        .toList();
    final recentTransactions =
        repo.payments.where((payment) => payment.status == 'completed').toList()
          ..sort((a, b) => b.date.compareTo(a.date));

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Treasurer Dashboard',
              style: TextStyle(
                color: AppColors.navy,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              'Vikram Mehta · Flat B-101',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Notifications',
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
            // Pending Verification Urgent Banner (if pending > 0)
            if (pendingCount > 0) ...[
              InkWell(
                onTap: () => onTabChange(3), // Navigate to verification tab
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
                              '$pendingCount Offline Payments Pending Verification',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            const Text(
                              'Residents have submitted UTR / Cheque references for verification.',
                              style: TextStyle(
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

            // 4 Key Financial Metrics Grid
            Row(
              children: [
                Expanded(
                  child: MetricCard(
                    title: 'Total Collected',
                    value: AppFormatters.formatCurrency(totalCollected),
                    subtitle:
                        '${repo.collectionPercentage.toStringAsFixed(1)}% of total billed',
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
                    subtitle: '${totalFlats - paidFlats} flats outstanding',
                    icon: Icons.pending_actions_outlined,
                    iconColor: AppColors.error,
                    iconBgColor: const Color(0xFFFFEBEE),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: MetricCard(
                    title: 'Pending Verifications',
                    value: '$pendingCount',
                    subtitle: 'Requires approval / reject',
                    icon: Icons.verified_user_outlined,
                    iconColor: const Color(0xFF1565C0),
                    iconBgColor: const Color(0xFFE3F2FD),
                    onTap: () => onTabChange(3),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: MetricCard(
                    title: 'Flats Cleared',
                    value: '$paidFlats / $totalFlats',
                    subtitle:
                        '${((paidFlats / totalFlats) * 100).toStringAsFixed(1)}% compliance',
                    icon: Icons.apartment_outlined,
                    iconColor: AppColors.navy,
                    iconBgColor: AppColors.blueSoft,
                    onTap: () => onTabChange(1),
                  ),
                ),
              ],
            ),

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
              subtitle: const Text('Configure category, area and flat rates'),
              trailing: const Icon(Icons.arrow_forward_ios, size: 14),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const MaintenanceConfigurationScreen(),
                ),
              ),
            ),

            const SizedBox(height: 24),

            // Quick Actions Row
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
                  onTap: () => onTabChange(3),
                ),
                const SizedBox(width: 10),
                _ActionCard(
                  icon: Icons.add_chart_outlined,
                  label: 'Generate\nMonthly Bills',
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const GenerateBillsScreen(),
                      ),
                    );
                  },
                ),
                const SizedBox(width: 10),
                _ActionCard(
                  icon: Icons.receipt_long_outlined,
                  label: 'Manage\nAll Bills',
                  onTap: () => onTabChange(2),
                ),
                const SizedBox(width: 10),
                _ActionCard(
                  icon: Icons.analytics_outlined,
                  label: 'Collection\nReports',
                  onTap: () => onTabChange(4),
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
                    subtitle: 'Across generated billing cycles',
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
                    subtitle: 'Past their payment due date',
                    icon: Icons.event_busy_outlined,
                    iconColor: AppColors.error,
                    iconBgColor: const Color(0xFFFFEBEE),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 24),

            // Pending Verification Items Preview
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
                if (pendingSubmissions.isNotEmpty)
                  TextButton(
                    onPressed: () => onTabChange(3),
                    child: const Text('View All'),
                  ),
              ],
            ),
            const SizedBox(height: 8),

            if (pendingSubmissions.isEmpty)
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
            else
              ...pendingSubmissions
                  .take(3)
                  .map(
                    (sub) => Container(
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
                            child: const Icon(
                              Icons.receipt_outlined,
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
                                  'Flat ${sub.flatNumber} · ${sub.residentName}',
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.navy,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${sub.paymentMethod} · Ref: ${sub.referenceNumber}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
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
                                onPressed: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => VerificationDetailsScreen(
                                        submission: sub,
                                      ),
                                    ),
                                  );
                                },
                                style: OutlinedButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  foregroundColor: AppColors.navy,
                                  side: const BorderSide(color: AppColors.navy),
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
                  ),

            const SizedBox(height: 24),

            const Text(
              'Recent Transactions',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(height: 8),
            ...recentTransactions
                .take(3)
                .map(
                  (payment) => Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.check_circle_outline,
                          color: AppColors.success,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${payment.flatNumber} · ${payment.residentName}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.navy,
                                ),
                              ),
                              Text(
                                '${payment.method} · ${AppFormatters.formatDate(payment.date)}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          AppFormatters.formatCurrency(payment.amount),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

            const SizedBox(height: 16),

            // Wing-Wise Summary Preview
            const Text(
              'Wing-Wise Collection Summary',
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
                      children: [
                        Expanded(
                          child: Text(
                            'Wing $wing ($paid / $total Paid)',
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
                              'Dues: ${AppFormatters.formatCurrency(dues)}',
                              style: TextStyle(
                                fontSize: 12,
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
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: rate / 100,
                      backgroundColor: AppColors.fieldFill,
                      color: rate >= 80
                          ? AppColors.success
                          : (rate >= 50 ? AppColors.blue : AppColors.error),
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

class _ActionCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final int badgeCount;
  final VoidCallback onTap;

  const _ActionCard({
    required this.icon,
    required this.label,
    this.badgeCount = 0,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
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
