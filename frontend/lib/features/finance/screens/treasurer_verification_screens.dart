import 'package:flutter/material.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../auth/data/auth_models.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/status_badge.dart';
import '../data/finance_models.dart';
import '../data/finance_repository.dart';
import 'finance_widgets.dart';
import 'treasurer_common.dart';

class TreasurerVerificationListScreen extends StatefulWidget {
  const TreasurerVerificationListScreen({
    super.key,
    required this.repository,
    required this.membership,
    required this.onChanged,
    this.refreshVersion = 0,
  });

  final FinanceRepository repository;
  final SocietyMembership membership;
  final VoidCallback onChanged;
  final int refreshVersion;

  @override
  State<TreasurerVerificationListScreen> createState() =>
      _TreasurerVerificationListScreenState();
}

class _TreasurerVerificationListScreenState
    extends State<TreasurerVerificationListScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  late Future<List<FinancePayment>> _future;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _future = _load();
  }

  @override
  void didUpdateWidget(covariant TreasurerVerificationListScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshVersion != oldWidget.refreshVersion) {
      _future = _load();
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<List<FinancePayment>> _load() async {
    final page = await widget.repository.listPayments(
      widget.membership.societyId,
      role: widget.membership.role,
    );
    return page.items
        .where(
          (payment) =>
              payment.paymentMethod == 'offline' ||
              payment.status == 'pending_verification' ||
              payment.status == 'rejected',
        )
        .toList(growable: false);
  }

  Future<void> _refresh() async {
    final future = _load();
    setState(() {
      _future = future;
    });
    await future;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<FinancePayment>>(
      future: _future,
      builder: (context, snapshot) {
        final items = snapshot.data ?? const <FinancePayment>[];
        final pending = items
            .where((p) => p.status == 'pending_verification')
            .toList(growable: false);
        final approved = items
            .where((p) => p.status == 'completed')
            .toList(growable: false);
        final rejected = items
            .where((p) => p.status == 'rejected')
            .toList(growable: false);

        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(
            backgroundColor: AppColors.surface,
            elevation: 0,
            title: const Text(
              'Offline Payment Verification',
              style: TextStyle(
                color: AppColors.navy,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            actions: [
              TreasurerSwitchDashboardButton(membership: widget.membership),
              IconButton(
                tooltip: 'Refresh verifications',
                icon: const Icon(Icons.refresh, color: AppColors.navy),
                onPressed: _refresh,
              ),
            ],
            bottom: TabBar(
              controller: _tabController,
              labelColor: AppColors.navy,
              unselectedLabelColor: AppColors.textSecondary,
              indicatorColor: AppColors.navy,
              indicatorWeight: 3,
              labelStyle: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
              tabs: [
                Tab(text: 'Pending (${pending.length})'),
                Tab(text: 'Approved (${approved.length})'),
                Tab(text: 'Rejected (${rejected.length})'),
              ],
            ),
          ),
          body: snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData
              ? const FinanceLoadingState(label: 'Loading verifications…')
              : snapshot.hasError && !snapshot.hasData
              ? FinanceErrorState(
                  error: snapshot.error!,
                  onRetry: _refresh,
                )
              : TabBarView(
                  controller: _tabController,
                  children: [
                    _buildList(
                      pending,
                      emptyTitle: 'No Pending Verifications',
                      emptyMessage:
                          'All offline payments have been reviewed and resolved.',
                    ),
                    _buildList(
                      approved,
                      emptyTitle: 'No Approved Payments Yet',
                      emptyMessage:
                          'Approved offline payments will appear in this archive.',
                    ),
                    _buildList(
                      rejected,
                      emptyTitle: 'No Rejected Payments',
                      emptyMessage:
                          'Payments rejected with reasons will appear here.',
                    ),
                  ],
                ),
        );
      },
    );
  }

  Widget _buildList(
    List<FinancePayment> list, {
    required String emptyTitle,
    required String emptyMessage,
  }) {
    if (list.isEmpty) {
      return RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: 90),
            EmptyStateView(
              icon: Icons.verified_user_outlined,
              title: emptyTitle,
              message: emptyMessage,
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        itemCount: list.length,
        itemBuilder: (context, index) {
          final item = list[index];
          return _TreasurerVerificationCard(
            payment: item,
            onTap: () async {
              final changed = await Navigator.of(context).push<bool>(
                MaterialPageRoute(
                  builder: (_) => TreasurerVerificationDetailsScreen(
                    repository: widget.repository,
                    membership: widget.membership,
                    payment: item,
                  ),
                ),
              );
              if (changed == true && mounted) {
                await _refresh();
                widget.onChanged();
              }
            },
          );
        },
      ),
    );
  }
}

class _TreasurerVerificationCard extends StatelessWidget {
  const _TreasurerVerificationCard({
    required this.payment,
    required this.onTap,
  });

  final FinancePayment payment;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final badgeStatus = payment.status == 'completed' ? 'approved' : payment.status;
    final unitBadge = treasurerUnitShortBadge(payment);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.navy,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        unitBadge,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        payment.isShopPayment
                            ? payment.unitDisplayLabel
                            : 'Bill ${payment.billNumber ?? payment.billId}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                    ),
                    if (payment.isShopPayment)
                      Container(
                        margin: const EdgeInsets.only(left: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.blueSoft,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          'Commercial',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: AppColors.navy,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                StatusBadge(status: badgeStatus),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${treasurerPaymentMethodDisplay(payment)} · Ref: ${payment.transactionReference ?? 'Not provided'}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            payment.status == 'completed' &&
                                    payment.verificationDate != null
                                ? 'Submitted: ${AppFormatters.formatDateTime(payment.createdAt)} · Verified: ${AppFormatters.formatDate(payment.verificationDate!)}'
                                : 'Submitted: ${AppFormatters.formatDateTime(payment.createdAt)}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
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
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFEBEE),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'Rejection Reason: ${payment.rejectionReason}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFFC62828),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      payment.status == 'pending_verification'
                          ? 'Review & Decide ->'
                          : 'View Details ->',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.blue,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class TreasurerVerificationDetailsScreen extends StatefulWidget {
  const TreasurerVerificationDetailsScreen({
    super.key,
    required this.repository,
    required this.membership,
    required this.payment,
  });

  final FinanceRepository repository;
  final SocietyMembership membership;
  final FinancePayment payment;

  @override
  State<TreasurerVerificationDetailsScreen> createState() =>
      _TreasurerVerificationDetailsScreenState();
}

class _TreasurerVerificationDetailsScreenState
    extends State<TreasurerVerificationDetailsScreen> {
  late Future<({FinancePayment payment, FinanceBill? bill, List<FinanceReceipt> receipts})>
  _future;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<({FinancePayment payment, FinanceBill? bill, List<FinanceReceipt> receipts})>
  _load() async {
    FinancePayment livePayment = widget.payment;
    FinanceBill? bill;
    try {
      bill = await widget.repository.getBill(
        widget.membership.societyId,
        widget.payment.billId,
        role: widget.membership.role,
      );
    } catch (_) {
      bill = null;
    }
    try {
      final payments = await widget.repository.listPayments(
        widget.membership.societyId,
        role: widget.membership.role,
        billId: widget.payment.billId,
      );
      for (final candidate in payments.items) {
        if (candidate.id == widget.payment.id) {
          livePayment = candidate;
          break;
        }
      }
    } catch (_) {
      // Keep the passed payment record if bill-scoped refresh fails.
    }

    var receipts = const <FinanceReceipt>[];
    if (livePayment.status == 'completed') {
      try {
        final page = await widget.repository.listReceipts(
          widget.membership.societyId,
          role: widget.membership.role,
          flatId: livePayment.flatId,
          shopId: livePayment.shopId,
        );
        receipts = page.items
            .where((r) => r.paymentId == livePayment.id)
            .toList(growable: false);
      } catch (_) {
        receipts = const <FinanceReceipt>[];
      }
    }
    return (payment: livePayment, bill: bill, receipts: receipts);
  }

  Future<void> _showApproveConfirmation(FinancePayment payment) async {
    final unitTitle = treasurerPaymentUnitTitle(payment);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        scrollable: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.check_circle, color: AppColors.success, size: 28),
            SizedBox(width: 10),
            Expanded(child: Text('Approve Payment')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Confirm approval of ${AppFormatters.formatCurrency(payment.amount)} for $unitTitle?',
              style: const TextStyle(fontSize: 14, height: 1.4),
            ),
            const SizedBox(height: 12),
            const Text(
              'Approving will:\n• Mark the corresponding bill as Paid\n• Generate official confirmed receipt(s)\n• Update society collection totals and unit status',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.success,
                height: 1.4,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.success,
              foregroundColor: Colors.white,
            ),
            child: const Text('Confirm Approval'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _submitDecision(payment, approve: true);
  }

  Future<void> _showRejectDialog(FinancePayment payment) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _RejectPaymentDialog(
        unitTitle: treasurerPaymentUnitTitle(payment),
      ),
    );
    if (reason == null || !mounted) return;
    await _submitDecision(payment, approve: false, rejectionReason: reason);
  }

  Future<void> _submitDecision(
    FinancePayment payment, {
    required bool approve,
    String? rejectionReason,
  }) async {
    setState(() => _submitting = true);
    try {
      final result = await widget.repository.verifyPayment(
        widget.membership.societyId,
        payment.id,
        role: widget.membership.role,
        approve: approve,
        rejectionReason: rejectionReason,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: approve ? AppColors.success : AppColors.error,
          content: Text(
            approve
                ? 'Payment of ${AppFormatters.formatCurrency(payment.amount)} approved. ${result.receipts.length} receipt(s) issued.'
                : 'Offline payment rejected with reason.',
          ),
        ),
      );
      Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } on FormatException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(financeFormatError(error))));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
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
      body: FutureBuilder(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const FinanceLoadingState(label: 'Loading verification…');
          }
          final data = snapshot.data ??
              (payment: widget.payment, bill: null, receipts: const <FinanceReceipt>[]);
          final livePayment = data.payment;
          final liveBill = data.bill;
          final receipts = data.receipts;
          final isPending = livePayment.status == 'pending_verification';
          final isApproved = livePayment.status == 'completed';
          final badgeStatus = isApproved ? 'approved' : livePayment.status;

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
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
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  treasurerPaymentUnitTitle(livePayment),
                                  style: const TextStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.navy,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Bill ${livePayment.billNumber ?? livePayment.billId}',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          StatusBadge(status: badgeStatus, isLarge: true),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const Divider(color: AppColors.border),
                      const SizedBox(height: 12),
                      _DetailRow(
                        label: 'Amount Claimed',
                        value: AppFormatters.formatCurrency(livePayment.amount),
                        isBold: true,
                      ),
                      _DetailRow(
                        label: 'Payment Method',
                        value: treasurerPaymentMethodDisplay(livePayment),
                      ),
                      _DetailRow(
                        label: 'Transaction Ref / UTR',
                        value: livePayment.transactionReference ?? 'Not provided',
                        isSelectable: true,
                      ),
                      _DetailRow(
                        label: 'Submission Timestamp',
                        value: AppFormatters.formatDateTime(
                          livePayment.createdAt,
                        ),
                      ),
                      if (livePayment.verificationDate != null)
                        _DetailRow(
                          label: 'Verified At',
                          value: AppFormatters.formatDateTime(
                            livePayment.verificationDate!,
                          ),
                        ),
                      if (livePayment.rejectionReason != null)
                        _DetailRow(
                          label: 'Rejection Reason',
                          value: livePayment.rejectionReason!,
                          valueColor: AppColors.error,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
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
                        _DetailRow(
                          label: 'Bill Number',
                          value: liveBill.billNumber,
                        ),
                        _DetailRow(
                          label: 'Unit',
                          value: liveBill.isShopBill
                              ? '${liveBill.unitDisplayLabel} · Commercial'
                              : liveBill.unitDisplayLabel,
                        ),
                        _DetailRow(
                          label: 'Cycle',
                          value: liveBill.billingPeriod,
                        ),
                        _DetailRow(
                          label: 'Total Bill Amount',
                          value: AppFormatters.formatCurrency(
                            liveBill.totalAmount,
                          ),
                        ),
                        _DetailRow(
                          label: 'Bill Current Status',
                          value: liveBill.status.toUpperCase(),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 20),
                if (_submitting)
                  const LinearProgressIndicator()
                else if (isPending) ...[
                  ElevatedButton.icon(
                    onPressed: () => _showApproveConfirmation(livePayment),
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
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => _showRejectDialog(livePayment),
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
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ] else if (isApproved && receipts.isNotEmpty) ...[
                  for (final receipt in receipts)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: ElevatedButton.icon(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => TreasurerReceiptDetailsScreen(
                              repository: widget.repository,
                              membership: widget.membership,
                              receipt: receipt,
                            ),
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.blue,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.receipt, size: 20),
                        label: Text(
                          receipts.length == 1
                              ? 'View Generated Official Receipt'
                              : 'View Receipt · ${receipt.chargeType}',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
    this.isBold = false,
    this.isSelectable = false,
    this.valueColor,
  });

  final String label;
  final String value;
  final bool isBold;
  final bool isSelectable;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) => Padding(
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

class _RejectPaymentDialog extends StatefulWidget {
  const _RejectPaymentDialog({required this.unitTitle});

  final String unitTitle;

  @override
  State<_RejectPaymentDialog> createState() => _RejectPaymentDialogState();
}

class _RejectPaymentDialogState extends State<_RejectPaymentDialog> {
  final _reasonController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Row(
        children: [
          Icon(Icons.cancel, color: Color(0xFFC62828), size: 28),
          SizedBox(width: 10),
          Expanded(child: Text('Reject Payment')),
        ],
      ),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Rejecting offline submission for ${widget.unitTitle}. Capture a clear reason so the payer can rectify:',
              style: const TextStyle(fontSize: 13, height: 1.4),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _reasonController,
              maxLines: 3,
              maxLength: 500,
              decoration: const InputDecoration(
                hintText:
                    'e.g. UTR reference not reflecting in society bank statement.',
                errorMaxLines: 2,
              ),
              validator: (val) {
                final text = val?.trim() ?? '';
                if (text.isEmpty || text.length > 500) {
                  return 'Enter a rejection reason (1–500 characters)';
                }
                return null;
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () {
            if (!(_formKey.currentState?.validate() ?? false)) return;
            Navigator.of(context).pop(_reasonController.text.trim());
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.error,
            foregroundColor: Colors.white,
          ),
          child: const Text('Confirm Rejection'),
        ),
      ],
    );
  }
}
