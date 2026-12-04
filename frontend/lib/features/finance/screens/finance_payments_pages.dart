import 'package:flutter/material.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../auth/data/auth_models.dart';
import '../data/finance_models.dart';
import '../data/finance_repository.dart';
import 'finance_widgets.dart';

class PaymentHistoryPage extends StatefulWidget {
  const PaymentHistoryPage({
    super.key,
    required this.repository,
    required this.membership,
    this.officerView = false,
  });

  final FinanceRepository repository;
  final SocietyMembership membership;
  final bool officerView;

  @override
  State<PaymentHistoryPage> createState() => _PaymentHistoryPageState();
}

class _PaymentHistoryPageState extends State<PaymentHistoryPage> {
  late Future<FinancePage<FinancePayment>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<FinancePage<FinancePayment>> _load() => widget.repository.listPayments(
    widget.membership.societyId,
    flatId: widget.membership.role == 'resident'
        ? widget.membership.flatId
        : null,
  );

  Future<void> _refresh() async {
    final future = _load();
    setState(() => _future = future);
    await future;
  }

  @override
  Widget build(
    BuildContext context,
  ) => FutureBuilder<FinancePage<FinancePayment>>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const FinanceLoadingState(label: 'Loading payments…');
      }
      if (snapshot.hasError) {
        return FinanceErrorState(
          error: snapshot.error!,
          onRetry: () => setState(() => _future = _load()),
        );
      }
      final payments = snapshot.data!.items;
      if (payments.isEmpty) {
        return const FinanceEmptyState(
          title: 'No payments yet',
          message:
              'Payment submissions and verification history will appear here.',
          icon: Icons.payments_outlined,
        );
      }
      return RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              '${snapshot.data!.total} transactions',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (final payment in payments)
              _PaymentCard(payment: payment, showFlat: widget.officerView),
            if (payments.length < snapshot.data!.total)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'Showing the latest ${payments.length} transactions.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}

class _PaymentCard extends StatelessWidget {
  const _PaymentCard({required this.payment, required this.showFlat});

  final FinancePayment payment;
  final bool showFlat;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.symmetric(vertical: 5),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  'Bill ${payment.billNumber ?? payment.billId}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              const SizedBox(width: 8),
              FinanceStatusBadge(status: payment.status),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${financeMoney(payment.amount)} · ${_paymentMode(payment)}',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          if (showFlat) ...[
            const SizedBox(height: 4),
            Text(
              'Flat: ${payment.wing == null ? '' : '${payment.wing}-'}${payment.flatNumber ?? payment.flatId}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          if (payment.transactionReference != null) ...[
            const SizedBox(height: 4),
            SelectableText(
              'Reference: ${payment.transactionReference}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          if (payment.rejectionReason != null) ...[
            const SizedBox(height: 6),
            Text(
              'Rejection reason: ${payment.rejectionReason}',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppColors.error),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            _dateTimeLabel(payment.createdAt),
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
          ),
        ],
      ),
    ),
  );
}

class PaymentVerificationPage extends StatefulWidget {
  const PaymentVerificationPage({
    super.key,
    required this.repository,
    required this.societyId,
    required this.onChanged,
  });

  final FinanceRepository repository;
  final String societyId;
  final VoidCallback onChanged;

  @override
  State<PaymentVerificationPage> createState() =>
      _PaymentVerificationPageState();
}

class _PaymentVerificationPageState extends State<PaymentVerificationPage> {
  late Future<FinancePage<FinancePayment>> _future;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<FinancePage<FinancePayment>> _load() => widget.repository.listPayments(
    widget.societyId,
    status: 'pending_verification',
  );

  Future<void> _refresh() async {
    final future = _load();
    setState(() => _future = future);
    await future;
  }

  Future<void> _decide(FinancePayment payment, {required bool approve}) async {
    final reason = approve ? null : await _askRejectionReason(context);
    if (!approve && reason == null || !mounted) return;
    if (approve) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Approve offline payment?'),
          content: Text(
            'Confirm receipt of ${financeMoney(payment.amount)} for this bill. The bill will be marked paid and separate charge receipts will be issued.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Approve'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    setState(() => _busyId = payment.id);
    try {
      final result = await widget.repository.verifyPayment(
        widget.societyId,
        payment.id,
        approve: approve,
        rejectionReason: reason,
      );
      if (!mounted) return;
      final receiptCount = result.receipts.length;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            approve
                ? 'Payment approved. $receiptCount separate receipt(s) issued.'
                : 'Payment rejected.',
          ),
        ),
      );
      await _refresh();
      if (mounted) widget.onChanged();
    } on ApiException catch (error) {
      if (mounted) _showError(error.message);
    } on FormatException catch (error) {
      if (mounted) _showError(financeFormatError(error));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<FinancePage<FinancePayment>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const FinanceLoadingState(
              label: 'Loading pending payments…',
            );
          }
          if (snapshot.hasError) {
            return FinanceErrorState(
              error: snapshot.error!,
              onRetry: () => setState(() => _future = _load()),
            );
          }
          final payments = snapshot.data!.items;
          if (payments.isEmpty) {
            return const FinanceEmptyState(
              title: 'Nothing to verify',
              message: 'Offline payment submissions will appear here.',
              icon: Icons.fact_check_outlined,
            );
          }
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  '${snapshot.data!.total} pending verifications',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                for (final payment in payments)
                  _VerificationCard(
                    payment: payment,
                    busy: _busyId == payment.id,
                    onApprove: () => _decide(payment, approve: true),
                    onReject: () => _decide(payment, approve: false),
                  ),
              ],
            ),
          );
        },
      );
}

class _VerificationCard extends StatelessWidget {
  const _VerificationCard({
    required this.payment,
    required this.busy,
    required this.onApprove,
    required this.onReject,
  });

  final FinancePayment payment;
  final bool busy;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.symmetric(vertical: 6),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${financeMoney(payment.amount)} · ${_paymentMode(payment)}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'Flat: ${payment.wing == null ? '' : '${payment.wing}-'}${payment.flatNumber ?? payment.flatId}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            'Bill: ${payment.billNumber ?? payment.billId}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (payment.transactionReference != null)
            SelectableText('Reference: ${payment.transactionReference}'),
          const SizedBox(height: 4),
          Text(
            _dateTimeLabel(payment.createdAt),
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
          ),
          if (busy) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
          ] else ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                FilledButton.icon(
                  onPressed: onApprove,
                  icon: const Icon(Icons.check, size: 18),
                  label: const Text('Approve'),
                ),
                OutlinedButton.icon(
                  onPressed: onReject,
                  icon: const Icon(Icons.close, size: 18),
                  label: const Text('Reject'),
                ),
              ],
            ),
          ],
        ],
      ),
    ),
  );
}

Future<String?> _askRejectionReason(BuildContext context) async {
  final controller = TextEditingController();
  final formKey = GlobalKey<FormState>();
  final reason = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: const Text('Reject payment'),
      content: Form(
        key: formKey,
        child: TextFormField(
          controller: controller,
          maxLength: 500,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Reason',
            hintText: 'Explain why this payment could not be verified',
          ),
          validator: (value) {
            final text = value?.trim() ?? '';
            if (text.isEmpty || text.length > 500) {
              return 'Enter a reason up to 500 characters';
            }
            return null;
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (formKey.currentState?.validate() ?? false) {
              Navigator.pop(context, controller.text.trim());
            }
          },
          child: const Text('Reject payment'),
        ),
      ],
    ),
  );
  controller.dispose();
  return reason;
}

class ReceiptsPage extends StatefulWidget {
  const ReceiptsPage({
    super.key,
    required this.repository,
    required this.membership,
    required this.user,
  });

  final FinanceRepository repository;
  final SocietyMembership membership;
  final AuthUser user;

  @override
  State<ReceiptsPage> createState() => _ReceiptsPageState();
}

class _ReceiptsPageState extends State<ReceiptsPage> {
  late Future<FinancePage<FinanceReceipt>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<FinancePage<FinanceReceipt>> _load() => widget.repository.listReceipts(
    widget.membership.societyId,
    flatId: widget.membership.role == 'resident'
        ? widget.membership.flatId
        : null,
  );

  Future<void> _refresh() async {
    final future = _load();
    setState(() => _future = future);
    await future;
  }

  @override
  Widget build(
    BuildContext context,
  ) => FutureBuilder<FinancePage<FinanceReceipt>>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const FinanceLoadingState(label: 'Loading receipts…');
      }
      if (snapshot.hasError) {
        return FinanceErrorState(
          error: snapshot.error!,
          onRetry: () => setState(() => _future = _load()),
        );
      }
      final receipts = snapshot.data!.items;
      if (receipts.isEmpty) {
        return const FinanceEmptyState(
          title: 'No receipts available',
          message:
              'Receipts appear after an offline payment has been approved by the Treasurer.',
          icon: Icons.description_outlined,
        );
      }
      return RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            for (final receipt in receipts)
              Card(
                margin: const EdgeInsets.symmetric(vertical: 5),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  leading: CircleAvatar(
                    backgroundColor: AppColors.successSoft,
                    child: Icon(
                      receipt.chargeType == 'parking'
                          ? Icons.local_parking_outlined
                          : Icons.receipt_long_outlined,
                      color: AppColors.success,
                    ),
                  ),
                  title: Text(
                    receipt.receiptNumber,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${_receiptType(receipt.chargeType)} · ${_dateLabel(receipt.paymentDate ?? receipt.issuedAt)}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Text(
                    financeMoney(receipt.amountReceived),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  onTap: () => _openReceipt(receipt),
                ),
              ),
          ],
        ),
      );
    },
  );

  Future<void> _openReceipt(FinanceReceipt receipt) async {
    await showDialog<void>(
      context: context,
      builder: (context) => _ReceiptDetailsDialog(
        repository: widget.repository,
        receipt: receipt,
        membership: widget.membership,
        user: widget.user,
      ),
    );
  }
}

class _ReceiptDetailsDialog extends StatelessWidget {
  const _ReceiptDetailsDialog({
    required this.repository,
    required this.receipt,
    required this.membership,
    required this.user,
  });

  final FinanceRepository repository;
  final FinanceReceipt receipt;
  final SocietyMembership membership;
  final AuthUser user;

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Digital receipt'),
    content: FutureBuilder<_ReceiptContext>(
      future: _load(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SizedBox(
            height: 100,
            child: FinanceLoadingState(label: 'Loading receipt…'),
          );
        }
        if (snapshot.hasError) {
          final error = snapshot.error;
          return Text(
            error is ApiException
                ? error.message
                : 'Unable to load receipt details.',
            style: const TextStyle(color: AppColors.error),
          );
        }
        final data = snapshot.data!;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _ReceiptLine(label: 'Society', value: membership.societyName),
            _ReceiptLine(label: 'Receipt number', value: receipt.receiptNumber),
            _ReceiptLine(label: 'Resident', value: user.fullName),
            _ReceiptLine(
              label: 'Flat',
              value: '${data.flat.wing}-${data.flat.flatNumber}',
            ),
            _ReceiptLine(
              label: 'Billing period',
              value: data.bill.billingPeriod,
            ),
            _ReceiptLine(
              label: 'Charge type',
              value: _receiptType(receipt.chargeType),
            ),
            if (receipt.chargeType == 'parking' &&
                data.flat.parkingNumber != null)
              _ReceiptLine(
                label: 'Parking space',
                value: data.flat.parkingNumber!,
              ),
            _ReceiptLine(
              label: 'Amount received',
              value: financeMoney(receipt.amountReceived),
            ),
            _ReceiptLine(
              label: 'Payment date',
              value: _dateLabel(receipt.paymentDate ?? receipt.issuedAt),
            ),
            if (data.payment != null)
              _ReceiptLine(
                label: 'Payment method',
                value: _paymentMode(data.payment!),
              ),
            if (data.payment?.transactionReference != null)
              _ReceiptLine(
                label: 'Payment reference',
                value: data.payment!.transactionReference!,
              ),
            _ReceiptLine(
              label: 'Payment status',
              value: data.payment?.status ?? 'completed',
            ),
            const SizedBox(height: 12),
            const Text(
              'PDF export is not available in this app version. This digital receipt is available in payment history.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
            ),
          ],
        );
      },
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
    ],
  );

  Future<_ReceiptContext> _load() async {
    final bill = await repository.getBill(membership.societyId, receipt.billId);
    final flat = await repository.getFlat(membership.societyId, receipt.flatId);
    final payments = await repository.listPayments(
      membership.societyId,
      flatId: receipt.flatId,
      billId: receipt.billId,
    );
    FinancePayment? payment;
    for (final candidate in payments.items) {
      if (candidate.id == receipt.paymentId) {
        payment = candidate;
        break;
      }
    }
    return _ReceiptContext(bill: bill, flat: flat, payment: payment);
  }
}

class _ReceiptContext {
  const _ReceiptContext({required this.bill, required this.flat, this.payment});

  final FinanceBill bill;
  final FinanceFlat flat;
  final FinancePayment? payment;
}

class _ReceiptLine extends StatelessWidget {
  const _ReceiptLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 116,
          child: Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: SelectableText(
            value,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      ],
    ),
  );
}

String _paymentMode(FinancePayment payment) {
  if (payment.paymentMethod == 'online') return 'Online';
  return (payment.offlineMode ?? 'offline')
      .split('_')
      .map(
        (word) => word.isEmpty
            ? word
            : '${word[0].toUpperCase()}${word.substring(1)}',
      )
      .join(' ');
}

String _receiptType(String type) => switch (type) {
  'maintenance' => 'Maintenance',
  'parking' => 'Parking maintenance',
  'legacy_combined' => 'Legacy combined receipt',
  _ => type,
};

String _dateLabel(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

String _dateTimeLabel(DateTime date) =>
    '${_dateLabel(date)} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
