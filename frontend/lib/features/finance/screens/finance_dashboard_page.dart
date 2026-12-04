import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../auth/data/auth_models.dart';
import '../data/finance_models.dart';
import '../data/finance_repository.dart';
import 'finance_widgets.dart';

class FinanceDashboardPage extends StatelessWidget {
  const FinanceDashboardPage({
    super.key,
    required this.repository,
    required this.membership,
    required this.user,
    required this.onRefresh,
  });

  final FinanceRepository repository;
  final SocietyMembership membership;
  final AuthUser user;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<FinanceDashboard>(
      future: repository.getDashboard(membership.societyId),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const FinanceLoadingState();
        }
        if (snapshot.hasError) {
          return FinanceErrorState(error: snapshot.error!, onRetry: onRefresh);
        }
        final dashboard = snapshot.data!;
        final isResident = membership.role == 'resident';
        final metrics = isResident
            ? [
                FinanceMetricCard(
                  label: 'Outstanding dues',
                  value: financeMoney(dashboard.outstandingAmount),
                  icon: Icons.account_balance_wallet_outlined,
                  color: dashboard.outstandingAmount > 0
                      ? AppColors.error
                      : AppColors.success,
                ),
                FinanceMetricCard(
                  label: 'Overdue bills',
                  value: '${dashboard.overdueCount}',
                  icon: Icons.warning_amber_outlined,
                  color: AppColors.error,
                ),
                FinanceMetricCard(
                  label: 'Total billed',
                  value: financeMoney(dashboard.billedAmount),
                  icon: Icons.receipt_long_outlined,
                ),
                FinanceMetricCard(
                  label: 'Pending verification',
                  value: '${dashboard.pendingVerificationCount}',
                  icon: Icons.hourglass_bottom_rounded,
                  color: AppColors.blue,
                ),
              ]
            : [
                FinanceMetricCard(
                  label: 'Occupied flats',
                  value: '${dashboard.flatCount}',
                  icon: Icons.apartment_outlined,
                ),
                FinanceMetricCard(
                  label: 'Total billed',
                  value: financeMoney(dashboard.billedAmount),
                  icon: Icons.receipt_long_outlined,
                ),
                FinanceMetricCard(
                  label: 'Collected',
                  value: financeMoney(dashboard.collectedAmount),
                  icon: Icons.payments_outlined,
                  color: AppColors.success,
                ),
                FinanceMetricCard(
                  label: 'Pending dues',
                  value: financeMoney(dashboard.outstandingAmount),
                  icon: Icons.pending_actions_outlined,
                  color: AppColors.blue,
                ),
                FinanceMetricCard(
                  label: 'Overdue amount',
                  value: financeMoney(dashboard.overdueAmount),
                  icon: Icons.warning_amber_outlined,
                  color: AppColors.error,
                ),
                if (membership.role == 'treasurer')
                  FinanceMetricCard(
                    label: 'Awaiting verification',
                    value:
                        '${dashboard.pendingVerificationCount} · ${financeMoney(dashboard.pendingVerificationAmount)}',
                    icon: Icons.fact_check_outlined,
                    color: AppColors.blue,
                  ),
              ];
        return RefreshIndicator(
          onRefresh: () async => onRefresh(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
            children: [
              Text(
                'Hello, ${user.fullName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 6),
              Text(
                isResident
                    ? '${membership.flatNumber ?? 'Your flat'} · ${membership.societyName}'
                    : '${_roleName(membership.role)} overview · ${membership.societyName}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 20),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth < 360 ? 1 : 2;
                  final width =
                      (constraints.maxWidth - ((columns - 1) * 12)) / columns;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final metric in metrics)
                        SizedBox(width: width, child: metric),
                    ],
                  );
                },
              ),
              if (isResident) ...[
                const SizedBox(height: 26),
                Text(
                  'Recent bills',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 10),
                if (dashboard.recentBills.isEmpty)
                  const FinanceEmptyState(
                    title: 'No bills yet',
                    message:
                        'Your society has not issued a bill for this flat.',
                  )
                else
                  for (final bill in dashboard.recentBills)
                    Card(
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        title: Text(bill.billingPeriod),
                        subtitle: Text(
                          '${bill.billNumber} · Due ${_dateLabel(bill.dueDate)}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              financeMoney(bill.totalAmount),
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            const SizedBox(height: 4),
                            FinanceStatusBadge(status: bill.status),
                          ],
                        ),
                      ),
                    ),
              ],
              if (!isResident && dashboard.billCount == 0) ...[
                const SizedBox(height: 24),
                const FinanceEmptyState(
                  title: 'No bills generated',
                  message:
                      'Configure the society rates, then generate the first billing cycle.',
                  icon: Icons.receipt_long_outlined,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

String _roleName(String role) =>
    role.isEmpty ? role : '${role[0].toUpperCase()}${role.substring(1)}';

String _dateLabel(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
