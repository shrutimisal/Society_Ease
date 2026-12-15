import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../data/models/bill_model.dart';
import '../../../../data/models/receipt_model.dart';
import '../../../../data/society_provider.dart';
import 'demo_offline_payment_screen.dart';
import 'demo_receipt_details_screen.dart';

class DemoPaymentMethodScreen extends StatefulWidget {
  final BillModel bill;

  const DemoPaymentMethodScreen({super.key, required this.bill});

  @override
  State<DemoPaymentMethodScreen> createState() => _DemoPaymentMethodScreenState();
}

class _DemoPaymentMethodScreenState extends State<DemoPaymentMethodScreen> {
  String _selectedMethod = 'upi'; // 'upi', 'netbanking', 'card', 'offline'
  bool _isProcessing = false;

  void _proceedPayment() {
    final bill = SocietyProvider.read(context).bills.firstWhere(
      (item) => item.id == widget.bill.id,
      orElse: () => widget.bill,
    );
    if (bill.status != 'unpaid' && bill.status != 'overdue') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This bill is no longer payable.')),
      );
      return;
    }

    if (_selectedMethod == 'offline') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => DemoOfflinePaymentScreen(bill: widget.bill),
        ),
      );
      return;
    }

    _showOnlineGatewaySimulation();
  }

  void _showOnlineGatewaySimulation() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (bottomContext) {
        String methodName;
        IconData methodIcon;
        switch (_selectedMethod) {
          case 'upi':
            methodName = 'UPI / QR Payment';
            methodIcon = Icons.qr_code_2;
            break;
          case 'netbanking':
            methodName = 'Internet Banking';
            methodIcon = Icons.account_balance;
            break;
          default:
            methodName = 'Credit / Debit Card';
            methodIcon = Icons.credit_card;
        }

        return Container(
          decoration: const BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColors.blueSoft,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          methodIcon,
                          color: AppColors.navy,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        methodName,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                    ],
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(bottomContext).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.fieldFill,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Payable Amount:',
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        Text(
                          AppFormatters.formatCurrency(widget.bill.totalAmount),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Society Account:',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const Text(
                          'Greenfield Heights CHS Ltd.',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Demo simulation only. No payment gateway or credentials are used. Choose a result to test the payment workflow; a real gateway can be connected through backend APIs later.',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: () {
                  Navigator.of(bottomContext).pop();
                  _executeMockPayment(methodName, succeeds: true);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.blue,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(
                  'Simulate Successful Payment',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
              TextButton(
                onPressed: () {
                  Navigator.of(bottomContext).pop();
                  _executeMockPayment(methodName, succeeds: false);
                },
                child: const Text('Simulate Failed Payment'),
              ),
            ],
          ),
        );
      },
    );
  }

  void _executeMockPayment(String method, {required bool succeeds}) {
    setState(() => _isProcessing = true);

    Future.delayed(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      final repo = SocietyProvider.read(context);
      if (!succeeds) {
        setState(() => _isProcessing = false);
        showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Payment not completed'),
            content: const Text(
              'The demo payment was declined. No bill, payment history or receipt was changed.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Try Again'),
              ),
            ],
          ),
        );
        return;
      }
      final ref =
          'SIM-${DateTime.now().year}${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';

      try {
        repo.payBillOnline(
          billId: widget.bill.id,
          method: method,
          transactionRef: ref,
        );
      } on StateError catch (error) {
        setState(() => _isProcessing = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
        return;
      }

      setState(() => _isProcessing = false);

      // Find created receipt
      final receipt = repo.receipts.cast<ReceiptModel?>().firstWhere(
        (r) => r?.billId == widget.bill.id && r?.receiptType == 'maintenance',
        orElse: () => null,
      );
      final parkingReceipt = repo.receipts.cast<ReceiptModel?>().firstWhere(
        (r) => r?.billId == widget.bill.id && r?.receiptType == 'parking',
        orElse: () => null,
      );

      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (dialogCtx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Row(
            children: [
              Icon(Icons.check_circle, color: AppColors.success, size: 28),
              SizedBox(width: 10),
              Text('Payment Successful!'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Your payment of ${AppFormatters.formatCurrency(widget.bill.totalAmount)} has been cleared.',
                style: const TextStyle(fontSize: 14, height: 1.4),
              ),
              const SizedBox(height: 12),
              Text(
                'Reference ID: $ref',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.navy,
                ),
              ),
              if (receipt != null) ...[
                const SizedBox(height: 8),
                Text('Maintenance receipt: ${receipt.receiptNumber}'),
              ],
              if (parkingReceipt != null)
                Text('Parking receipt: ${parkingReceipt.receiptNumber}'),
              const SizedBox(height: 8),
              const Text(
                'This is a simulated demo payment, not a payment-gateway transaction. Separate receipts are available in your receipt history.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogCtx).pop();
                Navigator.of(context).pop();
              },
              child: const Text('Back to Bills'),
            ),
            if (receipt != null)
              ElevatedButton(
                onPressed: () {
                  Navigator.of(dialogCtx).pop();
                  Navigator.of(context).pushReplacement(
                    MaterialPageRoute(
                      builder: (_) => DemoReceiptDetailsScreen(receipt: receipt),
                    ),
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.blue,
                  foregroundColor: Colors.white,
                ),
                child: const Text('View Receipt'),
              ),
            if (parkingReceipt != null)
              TextButton(
                onPressed: () {
                  Navigator.of(dialogCtx).pop();
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          DemoReceiptDetailsScreen(receipt: parkingReceipt),
                    ),
                  );
                },
                child: const Text('View Parking Receipt'),
              ),
          ],
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final repo = SocietyProvider.of(context);
    final soc = repo.society;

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
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Bill Summary Header
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.bill.month,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Due by ${AppFormatters.formatDate(widget.bill.dueDate)}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    AppFormatters.formatCurrency(widget.bill.totalAmount),
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                children: [
                  _PaymentSummaryRow(
                    label: 'Maintenance & society charges',
                    amount:
                        widget.bill.totalAmount - widget.bill.parkingCharges,
                  ),
                  if (widget.bill.parkingCharges > 0) ...[
                    const SizedBox(height: 8),
                    _PaymentSummaryRow(
                      label: 'Parking maintenance',
                      amount: widget.bill.parkingCharges,
                    ),
                  ],
                  const Divider(height: 24),
                  _PaymentSummaryRow(
                    label: 'Total payable',
                    amount: widget.bill.totalAmount,
                    isTotal: true,
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            const Text(
              'Instant Online Payments',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(height: 10),

            _MethodOption(
              id: 'upi',
              title: 'UPI (Google Pay, PhonePe, Paytm, BHIM)',
              subtitle: 'Zero transaction charges · Instant receipt',
              icon: Icons.qr_code_scanner,
              isSelected: _selectedMethod == 'upi',
              onSelect: () => setState(() => _selectedMethod = 'upi'),
            ),
            const SizedBox(height: 10),
            _MethodOption(
              id: 'netbanking',
              title: 'Net Banking (All Major Indian Banks)',
              subtitle: 'HDFC, ICICI, SBI, Axis, Kotak, and 50+ banks',
              icon: Icons.account_balance,
              isSelected: _selectedMethod == 'netbanking',
              onSelect: () => setState(() => _selectedMethod = 'netbanking'),
            ),
            const SizedBox(height: 10),
            _MethodOption(
              id: 'card',
              title: 'Debit / Credit Card',
              subtitle: 'Visa, MasterCard, RuPay, Maestro',
              icon: Icons.credit_card,
              isSelected: _selectedMethod == 'card',
              onSelect: () => setState(() => _selectedMethod = 'card'),
            ),

            const SizedBox(height: 24),

            const Text(
              'Offline Society Bank Transfer',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(height: 10),

            _MethodOption(
              id: 'offline',
              title: 'Pay Offline & Submit Reference / UTR',
              subtitle: 'NEFT / RTGS, Cheque drop, Direct UPI transfer or Cash',
              icon: Icons.assignment_turned_in_outlined,
              isSelected: _selectedMethod == 'offline',
              onSelect: () => setState(() => _selectedMethod = 'offline'),
            ),

            const SizedBox(height: 14),

            // Society Bank Account Info Box
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.blueSoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.blue.withValues(alpha: 0.3),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.account_balance,
                        size: 18,
                        color: AppColors.navy,
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Society Official Bank Details',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _BankInfoLine(label: 'Beneficiary', value: soc.name),
                  _BankInfoLine(label: 'Bank Name', value: soc.bankName),
                  _BankInfoLine(
                    label: 'Account Number',
                    value: soc.bankAccountNumber,
                  ),
                  _BankInfoLine(label: 'IFSC Code', value: soc.ifscCode),
                  _BankInfoLine(label: 'Society UPI ID', value: soc.upiId),
                ],
              ),
            ),

            const SizedBox(height: 24),

            ElevatedButton(
              onPressed: _isProcessing ? null : _proceedPayment,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.blue,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: _isProcessing
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      _selectedMethod == 'offline'
                          ? 'Proceed to Submit Offline Payment Form'
                          : 'Continue to Pay Online',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MethodOption extends StatelessWidget {
  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onSelect;

  const _MethodOption({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.isSelected,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isSelected ? AppColors.navy : AppColors.border,
          width: isSelected ? 1.6 : 1.0,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onSelect,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: isSelected ? AppColors.navy : AppColors.blueSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    icon,
                    size: 20,
                    color: isSelected ? Colors.white : AppColors.navy,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: isSelected
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: AppColors.navy,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  isSelected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: isSelected ? AppColors.navy : AppColors.textSecondary,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PaymentSummaryRow extends StatelessWidget {
  const _PaymentSummaryRow({
    required this.label,
    required this.amount,
    this.isTotal = false,
  });

  final String label;
  final double amount;
  final bool isTotal;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: isTotal ? 15 : 13,
            fontWeight: isTotal ? FontWeight.w700 : FontWeight.w400,
            color: isTotal ? AppColors.navy : AppColors.textSecondary,
          ),
        ),
        Text(
          AppFormatters.formatCurrency(amount),
          style: TextStyle(
            fontSize: isTotal ? 18 : 14,
            fontWeight: FontWeight.w700,
            color: AppColors.navy,
          ),
        ),
      ],
    );
  }
}

class _BankInfoLine extends StatelessWidget {
  final String label;
  final String value;

  const _BankInfoLine({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            '$label:',
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
          SelectableText(
            value,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.navy,
            ),
          ),
        ],
      ),
    );
  }
}
