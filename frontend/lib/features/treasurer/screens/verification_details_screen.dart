import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../data/models/bill_model.dart';
import '../../../data/models/payment_model.dart';
import '../../../data/models/receipt_model.dart';
import '../../../data/society_provider.dart';
import '../../prototype/resident/screens/demo_receipt_details_screen.dart';
import '../../shared/widgets/status_badge.dart';

class VerificationDetailsScreen extends StatelessWidget {
  final OfflineSubmissionModel submission;

  const VerificationDetailsScreen({super.key, required this.submission});

  void _showApproveConfirmation(BuildContext context) {
    final noteController = TextEditingController();

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.check_circle, color: AppColors.success, size: 28),
            SizedBox(width: 10),
            Text('Approve Payment'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Confirm approval of ${AppFormatters.formatCurrency(submission.amount)} from Flat ${submission.flatNumber} (${submission.residentName})?',
              style: const TextStyle(fontSize: 14, height: 1.4),
            ),
            const SizedBox(height: 12),
            const Text(
              'Approving will:\n• Mark the corresponding bill as Paid\n• Generate official confirmed receipt\n• Update society collection totals and flat status',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.success,
                height: 1.4,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: noteController,
              decoration: const InputDecoration(
                hintText: 'Optional verification note...',
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(dialogCtx).pop();
              final repo = SocietyProvider.read(context);
              repo.approveOfflinePayment(
                submission.id,
                notes: noteController.text.trim().isNotEmpty
                    ? noteController.text.trim()
                    : null,
              );

              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  backgroundColor: AppColors.success,
                  content: Text(
                    'Payment of ${AppFormatters.formatCurrency(submission.amount)} approved for Flat ${submission.flatNumber}. Receipt issued.',
                  ),
                ),
              );
              Navigator.of(context).pop();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.success,
              foregroundColor: Colors.white,
            ),
            child: const Text('Confirm Approval'),
          ),
        ],
      ),
    );
  }

  void _showRejectDialog(BuildContext context) {
    final reasonController = TextEditingController();
    final formKey = GlobalKey<FormState>();

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.cancel, color: Color(0xFFC62828), size: 28),
            SizedBox(width: 10),
            Text('Reject Payment'),
          ],
        ),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Rejecting offline submission for Flat ${submission.flatNumber}. Please capture the mandatory reason for rejection so the resident can rectify:',
                style: const TextStyle(fontSize: 13, height: 1.4),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: reasonController,
                maxLines: 3,
                decoration: const InputDecoration(
                  hintText:
                      'e.g. UTR reference not reflecting in society bank statement, or amount is less than billed total.',
                  errorMaxLines: 2,
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) {
                    return 'Rejection reason is mandatory';
                  }
                  if (val.trim().length < 6) {
                    return 'Please provide a clear reason (min 6 characters)';
                  }
                  return null;
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              if (!(formKey.currentState?.validate() ?? false)) return;

              Navigator.of(dialogCtx).pop();
              final repo = SocietyProvider.read(context);
              repo.rejectOfflinePayment(
                submission.id,
                reason: reasonController.text.trim(),
              );

              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  backgroundColor: AppColors.error,
                  content: Text(
                    'Offline payment rejected for Flat ${submission.flatNumber}. Resident has been notified with the reason.',
                  ),
                ),
              );
              Navigator.of(context).pop();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
            ),
            child: const Text('Confirm Rejection'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = SocietyProvider.of(context);
    final liveSub = repo.offlineSubmissions.firstWhere(
      (s) => s.id == submission.id,
      orElse: () => submission,
    );

    final liveBill = repo.bills.cast<BillModel?>().firstWhere(
      (b) => b?.id == liveSub.billId,
      orElse: () => null,
    );

    final isPending = liveSub.status == 'pending_verification';
    final isApproved = liveSub.status == 'approved';

    ReceiptModel? receipt;
    if (isApproved && liveSub.receiptId != null) {
      receipt = repo.receipts.cast<ReceiptModel?>().firstWhere(
        (r) => r?.id == liveSub.receiptId,
        orElse: () => null,
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: const Text(
          'Verification Details',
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
            // Header Card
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
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Flat ${liveSub.flatNumber}',
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: AppColors.navy,
                            ),
                          ),
                          Text(
                            liveSub.residentName,
                            style: const TextStyle(
                              fontSize: 14,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      StatusBadge(status: liveSub.status, isLarge: true),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Divider(color: AppColors.border),
                  const SizedBox(height: 12),
                  _Row(
                    label: 'Amount Claimed',
                    value: AppFormatters.formatCurrency(liveSub.amount),
                    isBold: true,
                  ),
                  _Row(label: 'Payment Method', value: liveSub.paymentMethod),
                  _Row(
                    label: 'Transaction Ref / UTR',
                    value: liveSub.referenceNumber,
                    isSelectable: true,
                  ),
                  _Row(
                    label: 'Payment Date',
                    value: AppFormatters.formatDate(liveSub.paymentDate),
                  ),
                  _Row(
                    label: 'Submission Timestamp',
                    value: AppFormatters.formatDateTime(liveSub.submissionDate),
                  ),
                  if (liveSub.notes != null)
                    _Row(label: 'Resident Remarks', value: liveSub.notes!),
                  if (liveSub.reviewedAt != null)
                    _Row(
                      label: 'Reviewed At',
                      value: AppFormatters.formatDateTime(liveSub.reviewedAt!),
                    ),
                  if (liveSub.rejectionReason != null)
                    _Row(
                      label: 'Rejection Reason',
                      value: liveSub.rejectionReason!,
                      valueColor: AppColors.error,
                    ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Associated Bill Card
            if (liveBill != null)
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
                    const Text(
                      'Associated Bill Information',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _Row(label: 'Bill Number', value: liveBill.billNumber),
                    _Row(label: 'Cycle', value: liveBill.month),
                    _Row(
                      label: 'Total Bill Amount',
                      value: AppFormatters.formatCurrency(liveBill.totalAmount),
                    ),
                    _Row(
                      label: 'Bill Current Status',
                      value: liveBill.status.toUpperCase(),
                    ),
                  ],
                ),
              ),

            const SizedBox(height: 20),

            // Action Buttons for Pending Verifications
            if (isPending) ...[
              ElevatedButton.icon(
                onPressed: () => _showApproveConfirmation(context),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.success,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.check, size: 20),
                label: const Text(
                  'Approve Offline Payment',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => _showRejectDialog(context),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.error,
                  side: const BorderSide(color: AppColors.error),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.close, size: 20),
                label: const Text(
                  'Reject with Reason',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
            ] else if (isApproved && receipt != null) ...[
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => DemoReceiptDetailsScreen(receipt: receipt!),
                    ),
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.blue,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.receipt, size: 20),
                label: const Text(
                  'View Generated Official Receipt',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final String label;
  final String value;
  final bool isBold;
  final bool isSelectable;
  final Color? valueColor;

  const _Row({
    required this.label,
    required this.value,
    this.isBold = false,
    this.isSelectable = false,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: isSelectable
                ? SelectableText(
                    value,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: isBold ? FontWeight.w700 : FontWeight.w600,
                      color: valueColor ?? AppColors.navy,
                    ),
                  )
                : Text(
                    value,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: isBold ? FontWeight.w700 : FontWeight.w600,
                      color: valueColor ?? AppColors.navy,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
