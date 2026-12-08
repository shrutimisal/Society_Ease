import 'package:flutter/material.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../finance/data/finance_models.dart';
import '../data/resident_finance_state.dart';

class OfflinePaymentScreen extends StatefulWidget {
  const OfflinePaymentScreen({super.key, required this.bill});

  final Object bill;

  FinanceBill get financeBill => bill as FinanceBill;

  @override
  State<OfflinePaymentScreen> createState() => _OfflinePaymentScreenState();
}

class _OfflinePaymentScreenState extends State<OfflinePaymentScreen> {
  final _formKey = GlobalKey<FormState>();
  final _referenceController = TextEditingController();
  String _offlineMode = 'upi';
  bool _submitting = false;

  @override
  void dispose() {
    _referenceController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting || !(_formKey.currentState?.validate() ?? false)) return;
    final finance = ResidentFinanceProvider.of(context);
    setState(() => _submitting = true);
    try {
      final bill = await finance.getBill(widget.financeBill.id);
      if (bill.status == 'paid') {
        throw const ApiException(message: 'This bill is already paid.');
      }
      if (bill.status != 'unpaid' && bill.status != 'overdue') {
        throw const ApiException(message: 'This bill is not payable.');
      }
      final payments = await finance.listBillPayments(bill.id);
      final hasActivePayment = payments.any(
        (payment) =>
            payment.status == 'pending_verification' ||
            payment.status == 'completed',
      );
      if (hasActivePayment) {
        throw const ApiException(
          message:
              'This bill already has a payment awaiting review or completion.',
        );
      }
      await finance.submitOfflinePayment(
        billId: bill.id,
        offlineMode: _offlineMode,
        transactionReference: _referenceController.text.trim(),
      );
      if (!mounted) return;
      await finance.refresh();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Payment submitted'),
          content: Text(
            'Your offline payment report for ${bill.billNumber} is awaiting Treasurer verification. The bill remains unpaid until the payment is verified.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Done'),
            ),
          ],
        ),
      );
      if (mounted) Navigator.of(context).pop();
    } on ApiException catch (error) {
      _showError(error.message);
    } on FormatException catch (error) {
      _showError(error.message.toString());
    } catch (error) {
      _showError('Unable to submit the payment report: $error');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: AppBar(
      backgroundColor: AppColors.surface,
      title: const Text('Report Offline Payment'),
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.blueSoft,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.blue.withValues(alpha: .25)),
          ),
          child: const Text(
            'Use this form after you have paid the society outside the app. This submits a report for Treasurer verification; it does not make a payment or mark the bill as paid.',
            style: TextStyle(color: AppColors.navy, height: 1.4),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.financeBill.billingPeriod,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text('Bill ${widget.financeBill.billNumber}'),
                const SizedBox(height: 4),
                Text(
                  'Bill total: ${AppFormatters.formatCurrency(widget.financeBill.totalAmount)}',
                ),
                const SizedBox(height: 4),
                Text(
                  'Due ${AppFormatters.formatDate(widget.financeBill.dueDate)}',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _offlineMode,
                decoration: const InputDecoration(labelText: 'Payment method'),
                items: const [
                  DropdownMenuItem(value: 'upi', child: Text('UPI')),
                  DropdownMenuItem(
                    value: 'bank_transfer',
                    child: Text('Bank transfer'),
                  ),
                  DropdownMenuItem(value: 'cheque', child: Text('Cheque')),
                  DropdownMenuItem(value: 'dd', child: Text('Demand draft')),
                  DropdownMenuItem(value: 'cash', child: Text('Cash')),
                  DropdownMenuItem(value: 'other', child: Text('Other')),
                ],
                onChanged: _submitting
                    ? null
                    : (value) {
                        if (value != null) setState(() => _offlineMode = value);
                      },
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _referenceController,
                enabled: !_submitting,
                decoration: InputDecoration(
                  labelText: _offlineMode == 'cash'
                      ? 'Reference (optional)'
                      : 'Transaction reference / UTR *',
                  hintText: 'Enter the reference supplied by your bank',
                ),
                maxLength: 128,
                validator: (value) {
                  final reference = value?.trim() ?? '';
                  if (_offlineMode != 'cash' && reference.isEmpty) {
                    return 'A transaction reference is required for this method.';
                  }
                  if (reference.isNotEmpty &&
                      !RegExp(
                        r'^[A-Za-z0-9][A-Za-z0-9._/-]{2,127}$',
                      ).hasMatch(reference)) {
                    return 'Enter a valid reference of 3 to 128 characters.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: _submitting ? null : _submit,
                icon: _submitting
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send_outlined),
                label: Text(
                  _submitting ? 'Submitting…' : 'Submit for verification',
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
