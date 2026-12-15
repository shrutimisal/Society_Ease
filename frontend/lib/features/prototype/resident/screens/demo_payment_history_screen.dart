import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../data/models/payment_model.dart';
import '../../../../data/models/receipt_model.dart';
import '../../../../data/society_provider.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/status_badge.dart';
import 'demo_receipt_details_screen.dart';

class DemoPaymentHistoryScreen extends StatefulWidget {
  const DemoPaymentHistoryScreen({super.key});

  @override
  State<DemoPaymentHistoryScreen> createState() => _DemoPaymentHistoryScreenState();
}

class _DemoPaymentHistoryScreenState extends State<DemoPaymentHistoryScreen> {
  String _selectedFilter = 'all'; // 'all', 'completed', 'pending', 'rejected'

  @override
  Widget build(BuildContext context) {
    final repo = SocietyProvider.of(context);
    final allPayments = repo.residentPayments;

    final filtered = allPayments.where((p) {
      if (_selectedFilter == 'all') return true;
      if (_selectedFilter == 'completed') return p.status == 'completed';
      if (_selectedFilter == 'pending') {
        return p.status == 'pending_verification';
      }
      if (_selectedFilter == 'rejected') return p.status == 'rejected';
      return true;
    }).toList();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: const Text(
          'Payment History',
          style: TextStyle(
            color: AppColors.navy,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: Column(
        children: [
          // Filter Chips Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            color: AppColors.surface,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _FilterChip(
                    label: 'All Payments (${allPayments.length})',
                    isSelected: _selectedFilter == 'all',
                    onSelected: () => setState(() => _selectedFilter = 'all'),
                  ),
                  const SizedBox(width: 8),
                  _FilterChip(
                    label:
                        'Completed (${allPayments.where((p) => p.status == "completed").length})',
                    isSelected: _selectedFilter == 'completed',
                    onSelected: () =>
                        setState(() => _selectedFilter = 'completed'),
                  ),
                  const SizedBox(width: 8),
                  _FilterChip(
                    label:
                        'Pending (${allPayments.where((p) => p.status == "pending_verification").length})',
                    isSelected: _selectedFilter == 'pending',
                    onSelected: () =>
                        setState(() => _selectedFilter = 'pending'),
                  ),
                  const SizedBox(width: 8),
                  _FilterChip(
                    label:
                        'Rejected (${allPayments.where((p) => p.status == "rejected").length})',
                    isSelected: _selectedFilter == 'rejected',
                    onSelected: () =>
                        setState(() => _selectedFilter = 'rejected'),
                  ),
                ],
              ),
            ),
          ),

          Expanded(
            child: filtered.isEmpty
                ? const EmptyStateView(
                    icon: Icons.history_outlined,
                    title: 'No Payments Found',
                    message:
                        'Transactions recorded under this filter will appear here.',
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final item = filtered[index];
                      return _PaymentItemCard(payment: item);
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onSelected;

  const _FilterChip({
    required this.label,
    required this.isSelected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (_) => onSelected(),
      selectedColor: AppColors.navy,
      backgroundColor: AppColors.fieldFill,
      labelStyle: TextStyle(
        color: isSelected ? Colors.white : AppColors.textPrimary,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: isSelected ? AppColors.navy : AppColors.border),
      ),
    );
  }
}

class _PaymentItemCard extends StatelessWidget {
  final PaymentModel payment;

  const _PaymentItemCard({required this.payment});

  @override
  Widget build(BuildContext context) {
    final repo = SocietyProvider.of(context);
    final hasReceipt = payment.receiptId != null;

    ReceiptModel? receipt;
    if (hasReceipt) {
      receipt = repo.receipts.cast<ReceiptModel?>().firstWhere(
        (r) => r?.id == payment.receiptId,
        orElse: () => null,
      );
    }
    final parkingReceipt = repo.receipts.cast<ReceiptModel?>().firstWhere(
      (r) => r?.billId == payment.billId && r?.receiptType == 'parking',
      orElse: () => null,
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: payment.isOffline
                              ? AppColors.fieldFill
                              : AppColors.blueSoft,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(
                          payment.isOffline
                              ? Icons.account_balance_outlined
                              : Icons.credit_card_outlined,
                          size: 16,
                          color: payment.isOffline
                              ? AppColors.textSecondary
                              : AppColors.navy,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          payment.method,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                StatusBadge(status: payment.status),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Ref / UTR: ${payment.referenceNumber}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        AppFormatters.formatDate(payment.date),
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    AppFormatters.formatCurrency(payment.amount),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                ),
              ],
            ),
            if (payment.rejectionReason != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFEBEE),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFFFCDD2)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.error_outline,
                      size: 16,
                      color: Color(0xFFC62828),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Rejection Reason: ${payment.rejectionReason}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFFC62828),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (payment.status == 'pending_verification') ...[
              const SizedBox(height: 10),
              const Text(
                'Pending Treasurer verification. Receipt will be generated upon approval.',
                style: TextStyle(
                  fontSize: 11,
                  fontStyle: FontStyle.italic,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
            if (receipt != null) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => DemoReceiptDetailsScreen(receipt: receipt!),
                      ),
                    );
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.navy,
                    side: const BorderSide(color: AppColors.border),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.receipt, size: 16),
                  label: const Text(
                    'View Receipt',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
            if (parkingReceipt != null) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            DemoReceiptDetailsScreen(receipt: parkingReceipt),
                      ),
                    );
                  },
                  icon: const Icon(Icons.local_parking, size: 16),
                  label: const Text('View Parking Receipt'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
