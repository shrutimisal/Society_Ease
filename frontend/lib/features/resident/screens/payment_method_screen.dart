import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../finance/data/finance_models.dart';
import '../data/resident_finance_route.dart';
import '../data/resident_finance_state.dart';
import 'offline_payment_screen.dart';

/// Preserves the original online/offline method selection and opens genuine
/// Razorpay Checkout only after the backend reserves a Test Mode order.
class PaymentMethodScreen extends StatefulWidget {
  const PaymentMethodScreen({super.key, required this.bill});

  final Object bill;

  FinanceBill get financeBill => bill as FinanceBill;

  @override
  State<PaymentMethodScreen> createState() => _PaymentMethodScreenState();
}

class _PaymentMethodScreenState extends State<PaymentMethodScreen> {
  String _selectedMethod = 'upi';
  bool _checkingBill = false;
  late final Razorpay _razorpay;

  @override
  void initState() {
    super.initState();
    _razorpay = Razorpay()
      ..on(Razorpay.EVENT_PAYMENT_SUCCESS, _handlePaymentSuccess)
      ..on(Razorpay.EVENT_PAYMENT_ERROR, _handlePaymentError)
      ..on(Razorpay.EVENT_EXTERNAL_WALLET, _handleExternalWallet);
  }

  @override
  void dispose() {
    _razorpay.clear();
    super.dispose();
  }

  Future<void> _continue() async {
    if (_selectedMethod != 'offline') {
      await _startOnlinePayment();
      return;
    }

    setState(() => _checkingBill = true);
    try {
      final finance = ResidentFinanceProvider.of(context);
      final bill = await finance.getBill(widget.financeBill.id);
      if (bill.status != 'unpaid' && bill.status != 'overdue') {
        throw StateError('This bill is no longer payable.');
      }
      final payments = await finance.listBillPayments(bill.id);
      if (payments.any(
        (payment) =>
            payment.status == 'pending_verification' ||
            payment.status == 'completed' ||
            payment.status == 'initiated',
      )) {
        throw StateError(
          'This bill already has a payment awaiting review or completion.',
        );
      }
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              withResidentFinance(context, OfflinePaymentScreen(bill: bill)),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Bad state: ', '')),
        ),
      );
    } finally {
      if (mounted) setState(() => _checkingBill = false);
    }
  }

  Future<void> _startOnlinePayment() async {
    if (kIsWeb) {
      _showMessage(
        'Razorpay Checkout is available in the Android and iOS app.',
      );
      return;
    }
    setState(() => _checkingBill = true);
    try {
      final finance = ResidentFinanceProvider.of(context);
      final order = await finance.createRazorpayOrder(widget.financeBill.id);
      _razorpay.open({
        'key': order.keyId,
        'amount': order.amount,
        'currency': order.currency,
        'order_id': order.orderId,
        'name': 'Society Ease',
        'description': widget.financeBill.billingPeriod,
        'retry': {'enabled': true},
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _checkingBill = false);
      _showMessage(_friendlyError(error));
    }
  }

  Future<void> _handlePaymentSuccess(PaymentSuccessResponse response) async {
    final orderId = response.orderId;
    final paymentId = response.paymentId;
    final signature = response.signature;
    if (orderId == null || paymentId == null || signature == null) {
      if (mounted) {
        setState(() => _checkingBill = false);
        _showMessage('Checkout returned incomplete payment details.');
      }
      return;
    }
    try {
      final finance = ResidentFinanceProvider.of(context);
      await finance.verifyRazorpayPayment(
        orderId: orderId,
        paymentId: paymentId,
        signature: signature,
      );
      await finance.refresh();
      if (!mounted) return;
      setState(() => _checkingBill = false);
      _showMessage('Payment completed and your bill has been updated.');
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _checkingBill = false);
      _showMessage(_friendlyError(error));
    }
  }

  void _handlePaymentError(PaymentFailureResponse response) {
    if (!mounted) return;
    setState(() => _checkingBill = false);
    _showMessage(
      response.code == Razorpay.PAYMENT_CANCELLED
          ? 'Payment was cancelled. No bill was marked paid.'
          : 'Razorpay could not complete the payment. You can retry safely.',
    );
  }

  void _handleExternalWallet(ExternalWalletResponse response) {
    if (!mounted) return;
    setState(() => _checkingBill = false);
    _showMessage('External wallet payment was not completed in this checkout.');
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _friendlyError(Object error) =>
      error.toString().replaceFirst('Bad state: ', '');

  @override
  Widget build(BuildContext context) {
    final bill = widget.financeBill;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: const Text(
          'Select Payment Method',
          style: TextStyle(
            color: AppColors.navy,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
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
                  bill.billingPeriod,
                  style: const TextStyle(
                    color: AppColors.navy,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text('Bill ${bill.billNumber}'),
                Text('Due by ${AppFormatters.formatDate(bill.dueDate)}'),
                const SizedBox(height: 10),
                Text(
                  AppFormatters.formatCurrency(bill.totalAmount),
                  style: const TextStyle(
                    color: AppColors.navy,
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Divider(height: 24),
                for (final entry in bill.charges.entries)
                  _PaymentSummaryRow(
                    label: _chargeLabel(entry.key),
                    amount: entry.value,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Instant Online Payments',
            style: TextStyle(
              color: AppColors.navy,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          _MethodOption(
            id: 'upi',
            title: 'UPI (Google Pay, PhonePe, Paytm, BHIM)',
            subtitle: 'Razorpay Test Mode checkout',
            icon: Icons.qr_code_scanner,
            selected: _selectedMethod == 'upi',
            onSelect: () => setState(() => _selectedMethod = 'upi'),
          ),
          const SizedBox(height: 10),
          _MethodOption(
            id: 'netbanking',
            title: 'Net Banking (All Major Indian Banks)',
            subtitle: 'Razorpay Test Mode checkout',
            icon: Icons.account_balance,
            selected: _selectedMethod == 'netbanking',
            onSelect: () => setState(() => _selectedMethod = 'netbanking'),
          ),
          const SizedBox(height: 10),
          _MethodOption(
            id: 'card',
            title: 'Debit / Credit Card',
            subtitle: 'Razorpay Test Mode checkout',
            icon: Icons.credit_card,
            selected: _selectedMethod == 'card',
            onSelect: () => setState(() => _selectedMethod = 'card'),
          ),
          const SizedBox(height: 24),
          const Text(
            'Offline Society Payment',
            style: TextStyle(
              color: AppColors.navy,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          _MethodOption(
            id: 'offline',
            title: 'Pay Offline & Submit Reference / UTR',
            subtitle: 'Bank transfer, cheque, demand draft or cash',
            icon: Icons.assignment_turned_in_outlined,
            selected: _selectedMethod == 'offline',
            onSelect: () => setState(() => _selectedMethod = 'offline'),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.blueSoft,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.blue.withValues(alpha: .3)),
            ),
            child: const Text(
              'Society bank details are not available through the connected API. Confirm the payment destination with your society before making an offline transfer.',
              style: TextStyle(color: AppColors.navy, height: 1.4),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _checkingBill ? null : _continue,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.blue,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
            child: _checkingBill
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Text(
                    _selectedMethod == 'offline'
                        ? 'Proceed to Submit Offline Payment Form'
                        : 'Continue to Pay Online',
                  ),
          ),
        ],
      ),
    );
  }
}

class _MethodOption extends StatelessWidget {
  const _MethodOption({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onSelect,
  });

  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onSelect,
    borderRadius: BorderRadius.circular(12),
    child: Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: selected ? AppColors.blueSoft : AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: selected ? AppColors.blue : AppColors.border,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: Row(
        children: [
          Icon(icon, color: AppColors.navy),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          if (selected)
            const Icon(Icons.check_circle, color: AppColors.blue, size: 20),
        ],
      ),
    ),
  );
}

class _PaymentSummaryRow extends StatelessWidget {
  const _PaymentSummaryRow({required this.label, required this.amount});

  final String label;
  final double amount;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Text(AppFormatters.formatCurrency(amount)),
      ],
    ),
  );
}

String _chargeLabel(String key) => switch (key) {
  'maintenance' => 'Maintenance',
  'water' => 'Water',
  'sinkingFund' => 'Sinking Fund',
  'repairFund' => 'Repair Fund',
  'parking' => 'Parking',
  'other' => 'Other',
  _ => key,
};
