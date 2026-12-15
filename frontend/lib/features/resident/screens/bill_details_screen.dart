import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../auth/data/auth_provider.dart';
import '../../finance/data/finance_models.dart';
import '../../shared/widgets/status_badge.dart';
import '../data/resident_finance_state.dart';
import '../data/resident_finance_route.dart';
import 'offline_payment_screen.dart';
import 'payment_method_screen.dart';
import 'receipt_details_screen.dart';

class BillDetailsScreen extends StatefulWidget {
  const BillDetailsScreen({super.key, required this.bill});

  final Object bill;

  FinanceBill get financeBill => bill as FinanceBill;

  @override
  State<BillDetailsScreen> createState() => _BillDetailsScreenState();
}

class _BillDetailsScreenState extends State<BillDetailsScreen> {
  late Future<({FinanceBill bill, List<FinancePayment> payments})> _details;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _details = _load();
    }
  }

  Future<({FinanceBill bill, List<FinancePayment> payments})> _load() async {
    final finance = ResidentFinanceProvider.of(context);
    final result = await Future.wait<Object>([
      finance.getBill(widget.financeBill.id),
      finance.listBillPayments(widget.financeBill.id),
    ]);
    return (
      bill: result[0] as FinanceBill,
      payments: result[1] as List<FinancePayment>,
    );
  }

  Future<void> _refresh() async {
    final future = _load();
    setState(() => _details = future);
    await future;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: AppBar(
      backgroundColor: AppColors.surface,
      title: const Text(
        'Bill Breakdown',
        style: TextStyle(
          color: AppColors.navy,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    body: FutureBuilder<({FinanceBill bill, List<FinancePayment> payments})>(
      future: _details,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError || !snapshot.hasData) {
          return _DetailError(
            message: snapshot.error?.toString() ?? 'Bill details unavailable.',
            onRetry: _refresh,
          );
        }
        final bill = snapshot.data!.bill;
        final payments = snapshot.data!.payments;
        final latestPayment = payments.isEmpty ? null : payments.first;
        final receiptList = ResidentFinanceProvider.of(
          context,
        ).data!.receipts.where((receipt) => receipt.billId == bill.id).toList();
        final pending = payments.any(
          (payment) => payment.status == 'pending_verification',
        );
        final membership = AuthProvider.of(context).selectedMembership;
        final unitLabel = bill.isShopBill
            ? bill.unitDisplayLabel
            : (bill.flatNumber ?? membership?.flatNumber);
        final chargesToShow = bill.isShopBill
            ? bill.charges.entries
                .where((entry) => entry.key == 'maintenance' || entry.value > 0)
                .toList(growable: false)
            : bill.charges.entries.toList(growable: false);
        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            bill.billingPeriod,
                            style: const TextStyle(
                              color: AppColors.navy,
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        StatusBadge(
                          status: pending
                              ? 'pending_verification'
                              : latestPayment?.status == 'rejected'
                              ? 'rejected'
                              : bill.status,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _InfoRow(label: 'Bill Number', value: bill.billNumber),
                    _InfoRow(label: 'Billing Cycle', value: bill.billingPeriod),
                    if (bill.isShopBill)
                      const _InfoRow(label: 'Category', value: 'Commercial'),
                    if (unitLabel != null && unitLabel.isNotEmpty)
                      _InfoRow(
                        label: bill.isShopBill ? 'Shop' : 'Flat',
                        value: unitLabel,
                      ),
                    _InfoRow(
                      label: 'Due Date',
                      value: AppFormatters.formatDate(bill.dueDate),
                    ),
                    if (latestPayment != null) ...[
                      _InfoRow(
                        label: 'Latest payment',
                        value: latestPayment.status.replaceAll('_', ' '),
                      ),
                      if (latestPayment.transactionReference != null)
                        _InfoRow(
                          label: 'Reference',
                          value: latestPayment.transactionReference!,
                        ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Charge Breakdown',
                      style: TextStyle(
                        color: AppColors.navy,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    for (final entry in chargesToShow)
                      _InfoRow(
                        label: _chargeName(entry.key),
                        value: AppFormatters.formatCurrency(entry.value),
                      ),
                    const Divider(height: 24),
                    _InfoRow(
                      label: 'Bill Total',
                      value: AppFormatters.formatCurrency(bill.totalAmount),
                      bold: true,
                    ),
                    _InfoRow(
                      label: 'Outstanding',
                      value: AppFormatters.formatCurrency(
                        bill.status == 'paid' ? 0 : bill.totalAmount,
                      ),
                      bold: true,
                    ),
                  ],
                ),
              ),
              if (receiptList.isNotEmpty) ...[
                const SizedBox(height: 16),
                for (final receipt in receiptList)
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => withResidentFinance(
                          context,
                          ReceiptDetailsScreen(receipt: receipt),
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: Text('View receipt ${receipt.receiptNumber}'),
                  ),
              ],
              if (bill.status != 'paid' && !pending) ...[
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => withResidentFinance(
                        context,
                        PaymentMethodScreen(bill: bill),
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.payment_outlined),
                  label: const Text('Proceed to Payment Options'),
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => withResidentFinance(
                        context,
                        OfflinePaymentScreen(bill: bill),
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.account_balance_outlined),
                  label: const Text('Submit Offline Payment Details Directly'),
                ),
              ],
            ],
          ),
        );
      },
    ),
  );
}

String _chargeName(String value) => switch (value) {
  'maintenance' => 'Maintenance',
  'water' => 'Water',
  'sinkingFund' => 'Sinking Fund',
  'repairFund' => 'Repair Fund',
  'parking' => 'Parking',
  'other' => 'Other',
  _ => value,
};

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value, this.bold = false});

  final String label;
  final String value;
  final bool bold;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(color: AppColors.textSecondary),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ],
    ),
  );
}

class _DetailError extends StatelessWidget {
  const _DetailError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    ),
  );
}
