import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../auth/data/auth_provider.dart';
import '../../finance/data/finance_models.dart';
import '../../finance/screens/finance_widgets.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/status_badge.dart';
import '../data/resident_finance_state.dart';
import '../data/resident_finance_route.dart';
import 'bill_details_screen.dart';
import 'notifications_screen.dart';
import 'offline_payment_screen.dart';
import 'payment_method_screen.dart';

class ResidentDashboardScreen extends StatelessWidget {
  const ResidentDashboardScreen({super.key, required this.onTabChange});

  final ValueChanged<int> onTabChange;

  @override
  Widget build(BuildContext context) {
    final state = ResidentFinanceProvider.of(context);
    final data = state.data!;
    final membership = AuthProvider.of(context).selectedMembership!;
    final user = AuthProvider.of(context).session!.user;
    final dashboard = data.dashboard;
    final flat = data.flat;
    final pendingBillIds = data.payments
        .where((payment) => payment.status == 'pending_verification')
        .map((payment) => payment.billId)
        .toSet();
    final payableBill = data.bills.cast<FinanceBill?>().firstWhere(
      (bill) =>
          (bill?.status == 'unpaid' || bill?.status == 'overdue') &&
          !pendingBillIds.contains(bill?.id),
      orElse: () => null,
    );
    final recentBills = [...dashboard.recentBills];
    final recentPayments = [...dashboard.recentPayments];
    final flatDetails = flat == null
        ? (membership.flatNumber == null ? '' : 'Flat ${membership.flatNumber}')
        : [
            'Flat ${flat.flatNumber}',
            if (flat.flatType != null) flat.flatType!,
            if (flat.areaSqFt != null)
              '${flat.areaSqFt!.toStringAsFixed(0)} sq.ft',
          ].join(' · ');

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              user.fullName,
              style: const TextStyle(
                color: AppColors.navy,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (flatDetails.isNotEmpty)
              Text(
                flatDetails,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                ),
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
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    withResidentFinance(context, const NotificationsScreen()),
              ),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: state.refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            _OutstandingCard(
              amount: dashboard.outstandingAmount,
              overdueAmount: dashboard.overdueAmount,
              nextDueDate: dashboard.nextDueDate,
              onPay: payableBill == null
                  ? null
                  : () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => withResidentFinance(
                          context,
                          PaymentMethodScreen(bill: payableBill),
                        ),
                      ),
                    ),
              onViewBills: () => onTabChange(1),
            ),
            const SizedBox(height: 12),
            _SummaryCard(
              paidAmount: dashboard.collectedAmount,
              pendingAmount: dashboard.pendingVerificationAmount,
              pendingCount: dashboard.pendingVerificationCount,
            ),
            const SizedBox(height: 20),
            const Text(
              'Quick Actions',
              style: TextStyle(
                color: AppColors.navy,
                fontWeight: FontWeight.w700,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _QuickAction(
                  icon: Icons.receipt_long_outlined,
                  label: 'View Bills',
                  onTap: () => onTabChange(1),
                ),
                _QuickAction(
                  icon: Icons.payments_outlined,
                  label: 'Payment Options',
                  onTap: payableBill == null
                      ? () => onTabChange(1)
                      : () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => withResidentFinance(
                              context,
                              PaymentMethodScreen(bill: payableBill),
                            ),
                          ),
                        ),
                ),
                _QuickAction(
                  icon: Icons.account_balance_outlined,
                  label: 'Submit Offline',
                  onTap: payableBill == null
                      ? () => onTabChange(1)
                      : () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => withResidentFinance(
                              context,
                              OfflinePaymentScreen(bill: payableBill),
                            ),
                          ),
                        ),
                ),
                _QuickAction(
                  icon: Icons.history_outlined,
                  label: 'Payment History',
                  onTap: () => onTabChange(2),
                ),
                _QuickAction(
                  icon: Icons.verified_outlined,
                  label: 'Receipts',
                  onTap: () => onTabChange(3),
                ),
              ],
            ),
            const SizedBox(height: 24),
            _SectionHeader(
              title: 'Recent Bills',
              action: 'View All',
              onTap: () => onTabChange(1),
            ),
            const SizedBox(height: 8),
            if (state.billsError != null)
              FinanceErrorState(
                error: state.billsError!,
                onRetry: state.retryBills,
              )
            else if (recentBills.isEmpty)
              const EmptyStateView(
                icon: Icons.receipt_long_outlined,
                title: 'No Bills Found',
                message: 'Bills for your flat will appear here when issued.',
              )
            else
              for (final bill in recentBills.take(3))
                _RecentBillTile(
                  bill: bill,
                  pending: pendingBillIds.contains(bill.id),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => withResidentFinance(
                        context,
                        BillDetailsScreen(bill: bill),
                      ),
                    ),
                  ),
                ),
            const SizedBox(height: 20),
            _SectionHeader(
              title: 'Recent Payments',
              action: 'View All',
              onTap: () => onTabChange(2),
            ),
            const SizedBox(height: 8),
            if (state.paymentsError != null)
              FinanceErrorState(
                error: state.paymentsError!,
                onRetry: state.retryPayments,
              )
            else if (recentPayments.isEmpty)
              const EmptyStateView(
                icon: Icons.payments_outlined,
                title: 'No Payments Yet',
                message: 'Payment submissions for your flat will appear here.',
              )
            else
              for (final payment in recentPayments.take(3))
                _RecentPaymentTile(payment: payment),
            const SizedBox(height: 20),
            _SectionHeader(title: 'My Flat'),
            const SizedBox(height: 8),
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
                    membership.societyName,
                    style: const TextStyle(
                      color: AppColors.navy,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (flatDetails.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(flatDetails),
                  ],
                  if (flat?.parkingNumber != null) ...[
                    const SizedBox(height: 4),
                    Text('Parking ${flat!.parkingNumber}'),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OutstandingCard extends StatelessWidget {
  const _OutstandingCard({
    required this.amount,
    required this.overdueAmount,
    required this.nextDueDate,
    required this.onPay,
    required this.onViewBills,
  });

  final double amount;
  final double overdueAmount;
  final DateTime? nextDueDate;
  final VoidCallback? onPay;
  final VoidCallback onViewBills;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [AppColors.navy, AppColors.navyMuted],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: BorderRadius.circular(18),
      boxShadow: [
        BoxShadow(
          color: AppColors.navy.withValues(alpha: 0.2),
          blurRadius: 12,
          offset: const Offset(0, 4),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'TOTAL OUTSTANDING DUES',
          style: TextStyle(
            color: Colors.white70,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          AppFormatters.formatCurrency(amount),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 32,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          overdueAmount > 0
              ? 'Overdue: ${AppFormatters.formatCurrency(overdueAmount)}'
              : nextDueDate == null
              ? 'No upcoming unpaid bill due date.'
              : 'Next due: ${AppFormatters.formatDate(nextDueDate!)}',
          style: const TextStyle(color: Color(0xFFFFCC80), fontSize: 13),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            if (onPay != null)
              Expanded(
                child: ElevatedButton(
                  onPressed: onPay,
                  child: const Text('Report Payment'),
                ),
              ),
            if (onPay != null) const SizedBox(width: 10),
            OutlinedButton(
              onPressed: onViewBills,
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white54),
              ),
              child: const Text('View Bills'),
            ),
          ],
        ),
      ],
    ),
  );
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.paidAmount,
    required this.pendingAmount,
    required this.pendingCount,
  });

  final double paidAmount;
  final double pendingAmount;
  final int pendingCount;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppColors.border),
    ),
    child: Row(
      children: [
        Expanded(
          child: _AmountSummary(
            label: 'Paid',
            amount: paidAmount,
            color: AppColors.success,
          ),
        ),
        Container(width: 1, height: 42, color: AppColors.border),
        Expanded(
          child: _AmountSummary(
            label: 'Pending verification ($pendingCount)',
            amount: pendingAmount,
            color: AppColors.blue,
          ),
        ),
      ],
    ),
  );
}

class _AmountSummary extends StatelessWidget {
  const _AmountSummary({
    required this.label,
    required this.amount,
    required this.color,
  });

  final String label;
  final double amount;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: AppColors.textSecondary)),
        const SizedBox(height: 4),
        Text(
          AppFormatters.formatCurrency(amount),
          style: TextStyle(color: color, fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ActionChip(
    avatar: Icon(icon, size: 18, color: AppColors.blue),
    label: Text(label),
    onPressed: onTap,
  );
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.action, this.onTap});

  final String title;
  final String? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: const TextStyle(
            color: AppColors.navy,
            fontWeight: FontWeight.w700,
            fontSize: 16,
          ),
        ),
      ),
      if (action != null) TextButton(onPressed: onTap, child: Text(action!)),
    ],
  );
}

class _RecentBillTile extends StatelessWidget {
  const _RecentBillTile({
    required this.bill,
    required this.pending,
    required this.onTap,
  });

  final FinanceBill bill;
  final bool pending;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 8),
    child: ListTile(
      leading: const Icon(Icons.receipt_long_outlined, color: AppColors.blue),
      title: Text('${bill.billNumber} · ${bill.billingPeriod}'),
      subtitle: Text('Due ${AppFormatters.formatDate(bill.dueDate)}'),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            AppFormatters.formatCurrency(bill.totalAmount),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          StatusBadge(status: pending ? 'pending_verification' : bill.status),
        ],
      ),
      onTap: onTap,
    ),
  );
}

class _RecentPaymentTile extends StatelessWidget {
  const _RecentPaymentTile({required this.payment});

  final FinancePayment payment;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 8),
    child: ListTile(
      leading: const Icon(Icons.payments_outlined, color: AppColors.blue),
      title: Text(AppFormatters.formatCurrency(payment.amount)),
      subtitle: Text(
        '${_paymentMethodLabel(payment)} · ${AppFormatters.formatDate(payment.createdAt)}',
      ),
      trailing: StatusBadge(status: payment.status),
    ),
  );
}

String _paymentMethodLabel(FinancePayment payment) {
  final mode = payment.offlineMode?.replaceAll('_', ' ');
  return mode == null || mode.isEmpty ? payment.paymentMethod : mode;
}
