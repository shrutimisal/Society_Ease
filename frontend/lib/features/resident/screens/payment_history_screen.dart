import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../finance/data/finance_models.dart';
import '../../finance/screens/finance_widgets.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/status_badge.dart';
import '../data/resident_finance_state.dart';
import '../data/resident_finance_route.dart';
import 'receipt_details_screen.dart';

class PaymentHistoryScreen extends StatefulWidget {
  const PaymentHistoryScreen({super.key});

  @override
  State<PaymentHistoryScreen> createState() => _PaymentHistoryScreenState();
}

class _PaymentHistoryScreenState extends State<PaymentHistoryScreen> {
  String _filter = 'all';

  @override
  Widget build(BuildContext context) {
    final state = ResidentFinanceProvider.of(context);
    final payments = state.data!.payments.where((payment) {
      if (_filter == 'all') return true;
      if (_filter == 'pending') return payment.status == 'pending_verification';
      return payment.status == _filter;
    }).toList();
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        // backgroundColor: AppColors.surface,
        // title: const Text('Payment History'),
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
      body: state.paymentsError != null
          ? FinanceErrorState(
              error: state.paymentsError!,
              onRetry: state.retryPayments,
            )
          : RefreshIndicator(
              onRefresh: state.refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 0,
                      vertical: 4,
                    ),
                    color: AppColors.surface,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final filter in [
                            'all',
                            'completed',
                            'pending',
                            'rejected',
                          ]) ...[
                            ChoiceChip(
                              label: Text(_filterLabel(filter)),
                              selected: _filter == filter,
                              onSelected: (_) =>
                                  setState(() => _filter = filter),
                              selectedColor: AppColors.navy,
                              backgroundColor: AppColors.fieldFill,
                              labelStyle: TextStyle(
                                color: _filter == filter
                                    ? Colors.white
                                    : AppColors.textPrimary,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(20),
                                side: BorderSide(
                                  color: _filter == filter
                                      ? AppColors.navy
                                      : AppColors.border,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (payments.isEmpty)
                    const EmptyStateView(
                      icon: Icons.payments_outlined,
                      title: 'No Payments Found',
                      message: 'Your payment submissions will appear here.',
                    )
                  else
                    for (final payment in payments)
                      _PaymentCard(payment: payment),
                ],
              ),
            ),
    );
  }
}

String _filterLabel(String value) => switch (value) {
  'all' => 'All Payments ',
  'pending' => 'Pending',
  'completed' => 'Completed',
  'rejected' => 'Rejected',
  _ => value,
};

class _PaymentCard extends StatelessWidget {
  const _PaymentCard({required this.payment});

  final FinancePayment payment;

  @override
  Widget build(BuildContext context) {
    final state = ResidentFinanceProvider.of(context);
    final receipt = state.data!.receipts.cast<FinanceReceipt?>().firstWhere(
      (item) => item?.paymentId == payment.id,
      orElse: () => null,
    );
    final method =
        payment.offlineMode?.replaceAll('_', ' ') ?? payment.paymentMethod;
    final displayDate = payment.status == 'completed'
        ? payment.verificationDate ?? payment.createdAt
        : payment.createdAt;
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
                  child: Text(
                    AppFormatters.formatCurrency(payment.amount),
                    style: const TextStyle(
                      color: AppColors.navy,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                StatusBadge(status: payment.status),
              ],
            ),
            const SizedBox(height: 8),
            if (payment.isShopPayment) ...[
              Text(
                '${payment.unitDisplayLabel} · Commercial',
                style: const TextStyle(
                  color: AppColors.navy,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            Text('Bill ${payment.billNumber ?? payment.billId}'),
            Text('Method: $method'),
            Text(
              '${payment.status == 'completed' ? 'Verified' : 'Submitted'}: ${AppFormatters.formatDate(displayDate)}',
            ),
            if (payment.transactionReference != null)
              Text('Reference: ${payment.transactionReference}'),
            if (payment.rejectionReason != null) ...[
              const SizedBox(height: 6),
              Text(
                'Reason: ${payment.rejectionReason}',
                style: const TextStyle(color: AppColors.error),
              ),
            ],
            // if (receipt != null) ...[
            //   const SizedBox(height: 8),
            //   Align(
            //     alignment: Alignment.centerRight,
            //     child: TextButton.icon(
            //       onPressed: () => Navigator.of(context).push(
            //         MaterialPageRoute<void>(
            //           builder: (_) => withResidentFinance(
            //             context,
            //             ReceiptDetailsScreen(receipt: receipt),
            //           ),
            //         ),
            //       ),
            //       icon: const Icon(Icons.receipt_long_outlined),
            //       label: const Text('View receipt'),
            //     ),
            //   ),
            // ],
            if (receipt != null) ...[
  const SizedBox(height: 12),
  SizedBox(
    width: double.infinity,
    child: OutlinedButton.icon(
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => withResidentFinance(
            context,
            ReceiptDetailsScreen(receipt: receipt),
          ),
        ),
      ),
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
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  ),
],
          ],
        ),
      ),
    );
  }
}
