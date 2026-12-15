import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../data/models/bill_model.dart';
import '../../../../data/society_provider.dart';
import '../../../shared/widgets/empty_state.dart';
import '../widgets/demo_resident_bill_card.dart';
import 'demo_bill_details_screen.dart';
import 'demo_payment_method_screen.dart';

class DemoBillsListScreen extends StatefulWidget {
  const DemoBillsListScreen({super.key});

  @override
  State<DemoBillsListScreen> createState() => _DemoBillsListScreenState();
}

class _DemoBillsListScreenState extends State<DemoBillsListScreen>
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
    final repo = SocietyProvider.of(context);
    final allBills = repo.residentBills;

    final unpaidBills = allBills
        .where((b) => b.status == 'unpaid' || b.status == 'overdue')
        .toList();
    final paidBills = allBills.where((b) => b.status == 'paid').toList();
    final pendingBills =
        allBills.where((b) => b.status == 'pending_verification').toList();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: const Text(
          'Maintenance Bills',
          style: TextStyle(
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
          labelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          tabs: [
            Tab(text: 'All (${allBills.length})'),
            Tab(text: 'Unpaid (${unpaidBills.length})'),
            Tab(text: 'Paid (${paidBills.length})'),
            Tab(text: 'Pending (${pendingBills.length})'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildBillList(allBills),
          _buildBillList(unpaidBills, emptyTitle: 'No Unpaid Bills'),
          _buildBillList(paidBills, emptyTitle: 'No Paid Bills'),
          _buildBillList(
            pendingBills,
            emptyTitle: 'No Pending Verifications',
            emptySubtitle: 'Offline payments waiting for approval will show here.',
          ),
        ],
      ),
    );
  }

  Widget _buildBillList(
    List<BillModel> bills, {
    String emptyTitle = 'No Bills Found',
    String emptySubtitle = 'Bills generated for your flat will appear here.',
  }) {
    if (bills.isEmpty) {
      return EmptyStateView(
        icon: Icons.receipt_long_outlined,
        title: emptyTitle,
        message: emptySubtitle,
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: bills.length,
      itemBuilder: (context, index) {
        final bill = bills[index];
        return DemoResidentBillCard(
          bill: bill,
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => DemoBillDetailsScreen(bill: bill),
              ),
            );
          },
          onPayNow: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => DemoPaymentMethodScreen(bill: bill),
              ),
            );
          },
        );
      },
    );
  }
}
