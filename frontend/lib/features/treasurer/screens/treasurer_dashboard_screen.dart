import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../data/society_provider.dart';
import '../../resident/screens/notifications_screen.dart';
import '../../shared/widgets/metric_card.dart';
import 'generate_bills_screen.dart';
import 'verification_details_screen.dart';

class TreasurerDashboardScreen extends StatelessWidget {
  final Function(int) onTabChange;

  const TreasurerDashboardScreen({
    super.key,
    required this.onTabChange,
  });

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
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Notifications',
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
            // Pending Verification Urgent Banner (if pending > 0)
            if (pendingCount > 0) ...[
              InkWell(
                onTap: () => onTabChange(3), // Navigate to verification tab
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF8E1),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFFFD54F)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFA000).withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.warning_amber_rounded,
                          color: Color(0xFFE65100),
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
                                color: Color(0xFFE65100),
                              ),
                            ),
                            const SizedBox(height: 2),
                            const Text(
                              'Residents have submitted UTR / Cheque references for verification.',
                              style: TextStyle(
                                fontSize: 12,
                                color: Color(0xFF5D4037),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(
                        Icons.arrow_forward_ios,
                        size: 14,
                        color: Color(0xFFE65100),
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
                    iconColor: const Color(0xFF2E7D32),
                    iconBgColor: const Color(0xFFE8F5E9),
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

            const SizedBox(height: 24),

            // Pending Verification Items Preview
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Pending Verification Requests',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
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
                    Icon(Icons.check_circle, color: Color(0xFF2E7D32), size: 24),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'All offline payments verified! No pending requests.',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF2E7D32),
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              ...pendingSubmissions.take(3).map(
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
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Wing $wing ($paid / $total Paid)',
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
                    const SizedBox(height: 8),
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
                            fontSize: 9,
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
