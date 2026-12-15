import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../data/models/bill_model.dart';
import '../../../../data/models/receipt_model.dart';
import '../../../../data/society_provider.dart';
import '../../../shared/widgets/status_badge.dart';
import 'demo_offline_payment_screen.dart';
import 'demo_payment_method_screen.dart';
import 'demo_receipt_details_screen.dart';

class DemoBillDetailsScreen extends StatelessWidget {
  final BillModel bill;

  const DemoBillDetailsScreen({super.key, required this.bill});

  @override
  Widget build(BuildContext context) {
    final repo = SocietyProvider.of(context);
    // Fetch live version of this bill in case status changed
    final liveBill = repo.bills.firstWhere(
      (b) => b.id == bill.id,
      orElse: () => bill,
    );

    final isPaid = liveBill.status == 'paid';
    final isPending = liveBill.status == 'pending_verification';
    final isUnpaid =
        liveBill.status == 'unpaid' || liveBill.status == 'overdue';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: const Text(
          'Bill Breakdown',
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
            // Bill Status Header Card
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        liveBill.month,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                      StatusBadge(status: liveBill.status, isLarge: true),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Divider(color: AppColors.border),
                  const SizedBox(height: 12),
                  _DetailRow(label: 'Bill Number', value: liveBill.billNumber),
                  const SizedBox(height: 8),
                  _DetailRow(label: 'Flat Number', value: liveBill.flatNumber),
                  const SizedBox(height: 8),
                  _DetailRow(
                    label: 'Resident Name',
                    value: liveBill.residentName,
                  ),
                  const SizedBox(height: 8),
                  _DetailRow(
                    label: 'Billing Cycle',
                    value: liveBill.billingPeriod,
                  ),
                  const SizedBox(height: 8),
                  _DetailRow(
                    label: 'Issue Date',
                    value: AppFormatters.formatDate(liveBill.issueDate),
                  ),
                  const SizedBox(height: 8),
                  _DetailRow(
                    label: 'Due Date',
                    value: AppFormatters.formatDate(liveBill.dueDate),
                    valueColor: liveBill.status == 'overdue'
                        ? AppColors.error
                        : AppColors.textPrimary,
                  ),
                  if (liveBill.paidDate != null) ...[
                    const SizedBox(height: 8),
                    _DetailRow(
                      label: 'Payment Cleared On',
                      value: AppFormatters.formatDate(liveBill.paidDate!),
                      valueColor: AppColors.success,
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Itemized Charges Breakdown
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
                    'Itemized Charges',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 14),
                  _ChargeRow(
                    label: 'Society Maintenance Charges',
                    amount: liveBill.maintenanceCharges,
                  ),
                  _ChargeRow(
                    label: 'Water Charges (Common)',
                    amount: liveBill.waterCharges,
                  ),
                  _ChargeRow(
                    label: 'Sinking Fund Contribution',
                    amount: liveBill.sinkingFund,
                  ),
                  _ChargeRow(
                    label: 'Repair & Major Maintenance Fund',
                    amount: liveBill.repairFund,
                  ),
                  if (liveBill.parkingCharges > 0)
                    _ChargeRow(
                      label: 'Parking Maintenance',
                      amount: liveBill.parkingCharges,
                    )
                  else
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                        'Parking maintenance · Not applicable',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  if (liveBill.lateFee > 0)
                    _ChargeRow(
                      label: 'Late Payment Fee',
                      amount: liveBill.lateFee,
                      isLateFee: true,
                    ),
                  const Divider(height: 24, color: AppColors.border),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Total Payable Amount',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                      Text(
                        AppFormatters.formatCurrency(liveBill.totalAmount),
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Pending Verification Notice
            if (isPending) ...[
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFFE3F2FD),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF90CAF9)),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.hourglass_top,
                      color: Color(0xFF1565C0),
                      size: 22,
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Offline Payment Under Review',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                              color: Color(0xFF0D47A1),
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Your payment submission has been received and is currently being verified by the Society Treasurer against the bank ledger. Confirmed receipt will be available once approved.',
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.4,
                              color: Color(0xFF1565C0),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],

            // Action Buttons
            if (isUnpaid) ...[
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => DemoPaymentMethodScreen(bill: liveBill),
                    ),
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.blue,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.payment, size: 20),
                label: const Text(
                  'Proceed to Payment Options',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => DemoOfflinePaymentScreen(bill: liveBill),
                    ),
                  );
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.navy,
                  side: const BorderSide(color: AppColors.border),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.receipt_outlined, size: 18),
                label: const Text(
                  'Submit Offline Payment Details directly',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
              ),
            ] else if (isPaid) ...[
              ElevatedButton.icon(
                onPressed: () {
                  final receipt = repo.receipts
                      .cast<ReceiptModel?>()
                      .firstWhere(
                        (r) =>
                            r?.billId == liveBill.id &&
                            r?.receiptType == 'maintenance',
                        orElse: () => null,
                      );
                  if (receipt != null) {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => DemoReceiptDetailsScreen(receipt: receipt),
                      ),
                    );
                  } else {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Receipt not found for this bill.'),
                      ),
                    );
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.success,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.receipt, size: 20),
                label: const Text(
                  'View & Download Official Receipt',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _DetailRow({required this.label, required this.value, this.valueColor});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: valueColor ?? AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}

class _ChargeRow extends StatelessWidget {
  final String label;
  final double amount;
  final bool isLateFee;

  const _ChargeRow({
    required this.label,
    required this.amount,
    this.isLateFee = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              color: isLateFee ? AppColors.error : AppColors.textPrimary,
              fontWeight: isLateFee ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
          Text(
            AppFormatters.formatCurrency(amount),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: isLateFee ? AppColors.error : AppColors.navy,
            ),
          ),
        ],
      ),
    );
  }
}
