import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../auth/data/auth_provider.dart';
import '../../finance/data/finance_models.dart';
import '../data/resident_finance_state.dart';

class ReceiptDetailsScreen extends StatefulWidget {
  const ReceiptDetailsScreen({super.key, required this.receipt});

  final Object receipt;

  FinanceReceipt get financeReceipt => receipt as FinanceReceipt;

  @override
  State<ReceiptDetailsScreen> createState() => _ReceiptDetailsScreenState();
}

class _ReceiptDetailsScreenState extends State<ReceiptDetailsScreen> {
  late Future<
    ({FinanceReceipt receipt, FinanceBill bill, FinancePayment? payment})
  >
  _details;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _details = _load();
    }
  }

  Future<({FinanceReceipt receipt, FinanceBill bill, FinancePayment? payment})>
  _load() async {
    final finance = ResidentFinanceProvider.of(context);
    final receipt = await finance.getReceipt(widget.financeReceipt.id);
    final values = await Future.wait<Object>([
      finance.getBill(receipt.billId),
      finance.listBillPayments(receipt.billId),
    ]);
    final payments = values[1] as List<FinancePayment>;
    final payment = payments.cast<FinancePayment?>().firstWhere(
      (item) => item?.id == receipt.paymentId,
      orElse: () => null,
    );
    if (payment == null || payment.status != 'completed') {
      throw const FormatException(
        'This receipt is not linked to a completed payment.',
      );
    }
    return (receipt: receipt, bill: values[0] as FinanceBill, payment: payment);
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
        'Official Society Receipt',
        style: TextStyle(
          color: AppColors.navy,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    body:
        FutureBuilder<
          ({FinanceReceipt receipt, FinanceBill bill, FinancePayment? payment})
        >(
          future: _details,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError || !snapshot.hasData) {
              return _ReceiptError(
                message: snapshot.error?.toString() ?? 'Receipt unavailable.',
                onRetry: _refresh,
              );
            }
            final receipt = snapshot.data!.receipt;
            final bill = snapshot.data!.bill;
            final payment = snapshot.data!.payment!;
            final membership = AuthProvider.of(context).selectedMembership!;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        membership.societyName,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppColors.navy,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Official payment receipt',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 14),
                      const Divider(color: AppColors.navy, thickness: 1.4),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          const Icon(
                            Icons.verified,
                            color: AppColors.success,
                            size: 18,
                          ),
                          const SizedBox(width: 6),
                          const Expanded(
                            child: Text(
                              'DIGITALLY VERIFIED',
                              style: TextStyle(
                                color: AppColors.success,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: Text(
                                receipt.receiptNumber,
                                style: const TextStyle(
                                  color: AppColors.blue,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 28),
                      _ReceiptRow(
                        label: 'Receipt Number',
                        value: receipt.receiptNumber,
                      ),
                      _ReceiptRow(label: 'Bill Number', value: bill.billNumber),
                      if (receipt.isShopReceipt || bill.isShopBill) ...[
                        const _ReceiptRow(
                          label: 'Category',
                          value: 'Commercial',
                        ),
                        _ReceiptRow(
                          label: 'Shop',
                          value: receipt.shopNumber != null
                              ? receipt.unitDisplayLabel
                              : bill.unitDisplayLabel,
                        ),
                      ] else
                        _ReceiptRow(
                          label: 'Flat',
                          value:
                              receipt.flatNumber ??
                              membership.flatNumber ??
                              '—',
                        ),
                      _ReceiptRow(
                        label: 'Charge',
                        value: _chargeName(receipt.chargeType),
                      ),
                      _ReceiptRow(
                        label: 'Amount Received',
                        value: AppFormatters.formatCurrency(
                          receipt.amountReceived,
                        ),
                        bold: true,
                      ),
                      _ReceiptRow(
                        label: 'Payment Date',
                        value: AppFormatters.formatDate(
                          receipt.paymentDate ??
                              payment.verificationDate ??
                              receipt.issuedAt,
                        ),
                      ),
                      _ReceiptRow(
                        label: 'Payment Method',
                        value:
                            payment.offlineMode?.replaceAll('_', ' ') ??
                            payment.paymentMethod,
                      ),
                      if (payment.transactionReference != null)
                        _ReceiptRow(
                          label: 'Reference',
                          value: payment.transactionReference!,
                        ),
                      _ReceiptRow(
                        label: 'Issued At',
                        value: AppFormatters.formatDate(receipt.issuedAt),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
  );
}

String _chargeName(String type) => switch (type) {
  'maintenance' => 'Maintenance',
  'parking' => 'Parking',
  'legacy_combined' => 'Society charges',
  _ => type,
};

class _ReceiptRow extends StatelessWidget {
  const _ReceiptRow({
    required this.label,
    required this.value,
    this.bold = false,
  });

  final String label;
  final String value;
  final bool bold;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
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

class _ReceiptError extends StatelessWidget {
  const _ReceiptError({required this.message, required this.onRetry});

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
