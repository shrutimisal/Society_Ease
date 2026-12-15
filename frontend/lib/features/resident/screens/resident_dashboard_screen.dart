import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../auth/data/auth_models.dart';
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
    final isShopOwnerOnly = state.isShopOwnerOnly;
    final maintenanceSummary = ResidentMaintenanceSummary.fromRecords(
      bills: data.bills,
      payments: data.payments,
    );
    final pendingBillIds = data.payments
        .where((payment) => payment.status == 'pending_verification')
        .map((payment) => payment.billId)
        .toSet();
    final flatPayableBill = isShopOwnerOnly
        ? null
        : data.bills
              .where((bill) => !bill.isShopBill)
              .cast<FinanceBill?>()
              .firstWhere(
                (bill) =>
                    (bill?.status == 'unpaid' || bill?.status == 'overdue') &&
                    !pendingBillIds.contains(bill?.id),
                orElse: () => null,
              );
    final shopCards = _resolveShopCards(
      dashboard: dashboard,
      shops: data.shops,
      membership: membership,
      allBills: data.bills,
    );
    final recentBills = [...dashboard.recentBills];
    final recentPayments = [...dashboard.recentPayments];
    final headerSubtitle = isShopOwnerOnly
        ? _shopHeaderSubtitle(shopCards, membership)
        : (flat == null
              ? (membership.flatNumber == null
                    ? ''
                    : 'Flat ${membership.flatNumber}')
              : [
                  'Flat ${flat.flatNumber}',
                  if (flat.flatType != null) flat.flatType!,
                  if (flat.areaSqFt != null)
                    '${flat.areaSqFt!.toStringAsFixed(0)} sq.ft',
                ].join(' · '));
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
            if (headerSubtitle.isNotEmpty)
              Text(
                headerSubtitle,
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
              title: isShopOwnerOnly
                  ? 'SHOP MAINTENANCE DUES'
                  : 'TOTAL OUTSTANDING DUES',
              amount: dashboard.outstandingAmount,
              overdueAmount: dashboard.overdueAmount,
              nextDueDate: dashboard.nextDueDate,
              onPay: flatPayableBill == null
                  ? null
                  : () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => withResidentFinance(
                          context,
                          PaymentMethodScreen(bill: flatPayableBill),
                        ),
                      ),
                    ),
              onViewBills: () => onTabChange(1),
            ),
            const SizedBox(height: 12),
            _SummaryCard(summary: maintenanceSummary),
            if (shopCards.isNotEmpty ||
                (isShopOwnerOnly && state.shopsError != null)) ...[
              const SizedBox(height: 20),
              _SectionHeader(
                title: isShopOwnerOnly
                    ? 'My Shops & Maintenance'
                    : 'Commercial Shop Maintenance',
                action: 'View Bills',
                onTap: () => onTabChange(1),
              ),
              const SizedBox(height: 8),
              if (state.shopsError != null && shopCards.isEmpty)
                FinanceErrorState(
                  error: state.shopsError!,
                  onRetry: state.retryShops,
                )
              else
                for (final card in shopCards)
                  _ShopMaintenanceCard(
                    card: card,
                    shopBills: data.bills
                        .where((bill) => bill.shopId == card.shop.id)
                        .toList(growable: false),
                    pendingBillIds: pendingBillIds,
                    onPayBill: (bill) => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => withResidentFinance(
                          context,
                          PaymentMethodScreen(bill: bill),
                        ),
                      ),
                    ),
                    onOpenBill: (bill) => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => withResidentFinance(
                          context,
                          BillDetailsScreen(bill: bill),
                        ),
                      ),
                    ),
                  ),
            ],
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
            Row(
              spacing: 10,
              // runSpacing: 10,
              children: [
                _QuickAction(
                  icon: Icons.receipt_long_outlined,
                  label: 'View Bills',
                  onTap: () => onTabChange(1),
                ),
                if (!isShopOwnerOnly) ...[
                  _QuickAction(
                    icon: Icons.payments_outlined,
                    label: 'Payment Options',
                    onTap: flatPayableBill == null
                        ? () => onTabChange(1)
                        : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => withResidentFinance(
                                context,
                                PaymentMethodScreen(bill: flatPayableBill),
                              ),
                            ),
                          ),
                  ),
                  _QuickAction(
                    icon: Icons.account_balance_outlined,
                    label: 'Submit Offline',
                    onTap: flatPayableBill == null
                        ? () => onTabChange(1)
                        : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => withResidentFinance(
                                context,
                                OfflinePaymentScreen(bill: flatPayableBill),
                              ),
                            ),
                          ),
                  ),
                ],
                // _QuickAction(
                //   icon: Icons.history_outlined,
                //   label: 'Payment History',
                //   onTap: () => onTabChange(2),
                // ),
                _QuickAction(
                  icon: Icons.verified_outlined,
                  label: 'Receipts',
                  onTap: () => onTabChange(3),
                ),
              ],
            ),
            const SizedBox(height: 20),
            // Society Announcement Banner
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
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
                      Icons.campaign_outlined,
                      color: AppColors.navy,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Upcoming Society Meeting',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${AppFormatters.formatDate(DateTime(DateTime.now().year, DateTime.now().month + 1, 15))} at 10:30 AM in Clubhouse.',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),
            // _SectionHeader(
            //   title: 'Recent Bills',
            //   action: 'View All',
            //   onTap: () => onTabChange(1),
            // ),
            // const SizedBox(height: 8),
            // if (state.billsError != null)
            //   FinanceErrorState(
            //     error: state.billsError!,
            //     onRetry: state.retryBills,
            //   )
            // else if (recentBills.isEmpty)
            //   EmptyStateView(
            //     icon: Icons.receipt_long_outlined,
            //     title: 'No Bills Found',
            //     message: isShopOwnerOnly
            //         ? 'Bills for your shops will appear here when issued.'
            //         : 'Bills for your flat will appear here when issued.',
            //   )
            // else
            //   for (final bill in recentBills.take(3))
            //     _RecentBillTile(
            //       bill: bill,
            //       pending: pendingBillIds.contains(bill.id),
            //       onTap: () => Navigator.of(context).push(
            //         MaterialPageRoute<void>(
            //           builder: (_) => withResidentFinance(
            //             context,
            //             BillDetailsScreen(bill: bill),
            //           ),
            //         ),
            //       ),
            //     ),
            // const SizedBox(height: 20),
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
              EmptyStateView(
                icon: Icons.payments_outlined,
                title: 'No Payments Yet',
                message: isShopOwnerOnly
                    ? 'Payment submissions for your shops will appear here.'
                    : 'Payment submissions for your flat will appear here.',
              )
            else
              for (final payment in recentPayments.take(3))
                _RecentPaymentTile(payment: payment),
            if (!isShopOwnerOnly) ...[
              const SizedBox(height: 20),
              const _SectionHeader(title: 'My Flat'),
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
          ],
        ),
      ),
    );
  }
}

class _OutstandingCard extends StatelessWidget {
  const _OutstandingCard({
    this.title = 'TOTAL OUTSTANDING DUES',
    required this.amount,
    required this.overdueAmount,
    required this.nextDueDate,
    required this.onPay,
    required this.onViewBills,
  });

  final String title;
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
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.6,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                amount > 0 ? 'Payment Due' : 'All Clear',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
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
                  child: const Text('Pay Now'),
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
  const _SummaryCard({required this.summary});

  final ResidentMaintenanceSummary summary;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppColors.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _MonthSummary(
          label: 'Pending month',
          value: summary.pendingBill?.billingPeriod ?? 'No pending bills',
          color: summary.pendingBill == null
              ? AppColors.success
              : AppColors.blue,
        ),
        const Divider(height: 24),
        _MonthSummary(
          label: 'Paid up to',
          value: summary.paidUpToBill?.billingPeriod ?? 'No paid months',
          color: summary.paidUpToBill == null
              ? AppColors.textSecondary
              : AppColors.success,
        ),
      ],
    ),
  );
}

class _MonthSummary extends StatelessWidget {
  const _MonthSummary({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.w700,
            fontSize: 16,
          ),
        ),
      ],
    ),
  );
}

// class _QuickAction extends StatelessWidget {
//   const _QuickAction({
//     required this.icon,
//     required this.label,
//     required this.onTap,
//   });

//   final IconData icon;
//   final String label;
//   final VoidCallback onTap;

//   @override
//   Widget build(BuildContext context) => ActionChip(
//     avatar: Icon(icon, size: 18, color: AppColors.blue),
//     label: Text(label),
//     onPressed: onTap,
//     backgroundColor: AppColors.surface,
//     side: const BorderSide(color: AppColors.border),
//     labelStyle: const TextStyle(
//       color: AppColors.textPrimary,
//       fontWeight: FontWeight.w600,
//       fontSize: 12,
//     ),
//   );
// }

class _QuickAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 110, // Same height for every box
          padding: const EdgeInsets.symmetric(
            vertical: 14,
            horizontal: 8,
          ),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.max,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.blueSoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, color: AppColors.navy, size: 20),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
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
      leading: Icon(
        bill.isShopBill
            ? Icons.storefront_outlined
            : Icons.receipt_long_outlined,
        color: AppColors.blue,
      ),
      title: Text('${bill.billNumber} · ${bill.billingPeriod}'),
      subtitle: Text(
        bill.isShopBill
            ? '${bill.unitDisplayLabel} · Commercial · Due ${AppFormatters.formatDate(bill.dueDate)}'
            : 'Due ${AppFormatters.formatDate(bill.dueDate)}',
      ),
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
        payment.isShopPayment
            ? '${payment.unitDisplayLabel} · Commercial · ${_paymentMethodLabel(payment)} · ${AppFormatters.formatDate(payment.createdAt)}'
            : '${_paymentMethodLabel(payment)} · ${AppFormatters.formatDate(payment.createdAt)}',
      ),
      trailing: StatusBadge(status: payment.status),
    ),
  );
}

String _paymentMethodLabel(FinancePayment payment) {
  final mode = payment.offlineMode?.replaceAll('_', ' ');
  return mode == null || mode.isEmpty ? payment.paymentMethod : mode;
}

List<ShopDashboardCard> _resolveShopCards({
  required FinanceDashboard dashboard,
  required List<FinanceShop> shops,
  required SocietyMembership membership,
  required List<FinanceBill> allBills,
}) {
  if (dashboard.shops.isNotEmpty) return dashboard.shops;
  final sourceShops = shops.isNotEmpty
      ? shops
      : membership.shops
            .map(
              (s) => FinanceShop(
                id: s.id,
                societyId: membership.societyId,
                shopNumber: s.shopNumber,
                shopName: s.shopName,
                isActive: s.isActive,
              ),
            )
            .toList(growable: false);
  return sourceShops
      .map((shop) {
        final shopBills = allBills
            .where((bill) => bill.shopId == shop.id)
            .toList(growable: false);
        final outstanding = shopBills
            .where((bill) => bill.status != 'paid')
            .fold<double>(0, (sum, bill) => sum + bill.totalAmount);
        final current =
            shopBills.cast<FinanceBill?>().firstWhere(
              (b) => b?.status != 'paid',
              orElse: () => null,
            ) ??
            (shopBills.isEmpty ? null : shopBills.first);
        return ShopDashboardCard(
          shop: shop,
          summary: FinanceUnitDashboardSummary(
            billCount: shopBills.length,
            billedAmount: shopBills.fold<double>(
              0,
              (sum, bill) => sum + bill.totalAmount,
            ),
            outstandingAmount: outstanding,
            overdueCount: shopBills.where((b) => b.status == 'overdue').length,
            overdueAmount: shopBills
                .where((b) => b.status == 'overdue')
                .fold<double>(0, (sum, b) => sum + b.totalAmount),
            collectedAmount: shopBills
                .where((b) => b.status == 'paid')
                .fold<double>(0, (sum, b) => sum + b.totalAmount),
            pendingVerificationCount: 0,
            pendingVerificationAmount: 0,
          ),
          currentBill: current,
          recentBills: shopBills.take(5).toList(growable: false),
        );
      })
      .toList(growable: false);
}

String _shopHeaderSubtitle(
  List<ShopDashboardCard> cards,
  SocietyMembership membership,
) {
  if (cards.length == 1) {
    final s = cards.first.shop;
    return [
      'Shop ${s.shopNumber}',
      if (s.shopName != null) s.shopName!,
    ].join(' · ');
  }
  if (cards.isNotEmpty) {
    return '${cards.length} Commercial Shops';
  }
  if (membership.shops.length == 1) {
    return 'Shop ${membership.shops.first.shopNumber}';
  }
  if (membership.shops.isNotEmpty) {
    return '${membership.shops.length} Commercial Shops';
  }
  return 'Commercial Shop Account';
}

class _ShopMaintenanceCard extends StatelessWidget {
  const _ShopMaintenanceCard({
    required this.card,
    required this.shopBills,
    required this.pendingBillIds,
    required this.onPayBill,
    required this.onOpenBill,
  });

  final ShopDashboardCard card;
  final List<FinanceBill> shopBills;
  final Set<String> pendingBillIds;
  final ValueChanged<FinanceBill> onPayBill;
  final ValueChanged<FinanceBill> onOpenBill;

  @override
  Widget build(BuildContext context) {
    final payableBill = shopBills.cast<FinanceBill?>().firstWhere(
      (bill) =>
          (bill?.status == 'unpaid' || bill?.status == 'overdue') &&
          !pendingBillIds.contains(bill?.id),
      orElse: () => null,
    );
    final activeBill =
        payableBill ??
        (card.currentBill != null &&
                (card.currentBill!.status != 'paid' || shopBills.isEmpty)
            ? card.currentBill
            : (shopBills.isNotEmpty ? shopBills.first : card.currentBill));
    final hasPending =
        activeBill != null && pendingBillIds.contains(activeBill.id);
    final canPay =
        payableBill != null && !pendingBillIds.contains(payableBill.id);
    final billToPay = canPay ? payableBill : null;

    final shop = card.shop;

    final displayAmount =
        activeBill?.totalAmount ?? card.summary.outstandingAmount;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.border),
      ),
      elevation: 0,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: activeBill == null ? null : () => onOpenBill(activeBill),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.storefront_outlined,
                    color: AppColors.navy,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      shop.displayLabel,
                      style: const TextStyle(
                        color: AppColors.navy,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Container(
                    margin: const EdgeInsets.only(right: 6),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.blueSoft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      'Shop',
                      style: TextStyle(
                        color: AppColors.navy,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (activeBill != null)
                    StatusBadge(
                      status: hasPending
                          ? 'pending_verification'
                          : activeBill.status,
                    ),
                ],
              ),
              const Divider(height: 20, color: AppColors.border),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          activeBill == null
                              ? 'Shop Maintenance'
                              : activeBill.billingPeriod,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          activeBill == null
                              ? (shop.isActive
                                    ? 'No shop bill issued yet.'
                                    : 'Shop inactive for billing.')
                              : 'Bill ${activeBill.billNumber} · Due ${AppFormatters.formatDate(activeBill.dueDate)}',
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Text(
                        'Maintenance',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                      Text(
                        AppFormatters.formatCurrency(displayAmount),
                        style: const TextStyle(
                          color: AppColors.navy,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              if (billToPay != null) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 40,
                  child: FilledButton(
                    onPressed: () => onPayBill(billToPay),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.blue,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Text('Pay Now · Shop ${shop.shopNumber}'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
