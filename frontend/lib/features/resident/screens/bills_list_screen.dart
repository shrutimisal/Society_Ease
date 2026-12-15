import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../finance/data/finance_models.dart';
import '../../finance/screens/finance_widgets.dart';
import '../../shared/widgets/empty_state.dart';
import '../data/resident_finance_state.dart';
import '../data/resident_finance_route.dart';
import '../widgets/resident_bill_card.dart';
import 'bill_details_screen.dart';
import 'payment_method_screen.dart';

class BillsListScreen extends StatefulWidget {
  const BillsListScreen({super.key});

  @override
  State<BillsListScreen> createState() => _BillsListScreenState();
}

class _BillsListScreenState extends State<BillsListScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ResidentFinanceProvider.of(context);
    final allBills = state.data!.bills;
    final emptyUnitLabel = state.isShopOwnerOnly
        ? 'Bills generated for your shops will appear here.'
        : 'Bills generated for your unit will appear here.';
    final pendingBillIds = state.data!.payments
        .where((payment) => payment.status == 'pending_verification')
        .map((payment) => payment.billId)
        .toSet();
    final unpaidBills = allBills
        .where((bill) => bill.status == 'unpaid' || bill.status == 'overdue')
        .toList();
    final paidBills = allBills.where((bill) => bill.status == 'paid').toList();
    final pendingBills = allBills
        .where((bill) => pendingBillIds.contains(bill.id))
        .toList();
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: Text(
          state.isShopOwnerOnly
              ? 'Shop Maintenance Bills'
              : 'Maintenance Bills',
          style: const TextStyle(
            color: AppColors.navy,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppColors.navy,
          unselectedLabelColor: AppColors.textSecondary,
          indicatorColor: AppColors.navy,
          indicatorWeight: 3,
          labelStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
          tabs: [
            Tab(text: 'All (${allBills.length})'),
            Tab(text: 'Unpaid (${unpaidBills.length})'),
            Tab(text: 'Paid (${paidBills.length})'),
            Tab(text: 'Pending (${pendingBills.length})'),
          ],
        ),
      ),
      body: state.billsError != null
          ? FinanceErrorState(
              error: state.billsError!,
              onRetry: state.retryBills,
            )
          : RefreshIndicator(
              onRefresh: state.refresh,
              child: TabBarView(
                controller: _tabController,
                children: [
                  _BillList(
                    bills: allBills,
                    pendingBillIds: pendingBillIds,
                    emptyMessage: emptyUnitLabel,
                  ),
                  _BillList(
                    bills: unpaidBills,
                    pendingBillIds: pendingBillIds,
                    emptyTitle: 'No Unpaid Bills',
                    emptyMessage: emptyUnitLabel,
                  ),
                  _BillList(
                    bills: paidBills,
                    pendingBillIds: pendingBillIds,
                    emptyTitle: 'No Paid Bills',
                    emptyMessage: emptyUnitLabel,
                  ),
                  _BillList(
                    bills: pendingBills,
                    pendingBillIds: pendingBillIds,
                    emptyTitle: 'No Pending Verifications',
                    emptyMessage:
                        'Submitted payments awaiting review appear here.',
                  ),
                ],
              ),
            ),
    );
  }
}

class _BillList extends StatelessWidget {
  const _BillList({
    required this.bills,
    required this.pendingBillIds,
    this.emptyTitle = 'No Bills Found',
    this.emptyMessage = 'Bills generated for your flat will appear here.',
  });

  final List<FinanceBill> bills;
  final Set<String> pendingBillIds;
  final String emptyTitle;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    if (bills.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 100),
          EmptyStateView(
            icon: Icons.receipt_long_outlined,
            title: emptyTitle,
            message: emptyMessage,
          ),
        ],
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: bills.length,
      itemBuilder: (context, index) {
        final bill = bills[index];
        final hasPendingPayment = pendingBillIds.contains(bill.id);
        return ResidentBillCard(
          bill: bill,
          pendingPayment: hasPendingPayment,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  withResidentFinance(context, BillDetailsScreen(bill: bill)),
            ),
          ),
          onPayNow: bill.status == 'paid' || hasPendingPayment
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => withResidentFinance(
                      context,
                      PaymentMethodScreen(bill: bill),
                    ),
                  ),
                ),
        );
      },
    );
  }
}
