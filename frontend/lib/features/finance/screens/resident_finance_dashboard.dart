import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../auth/data/auth_models.dart';
import '../data/finance_models.dart';
import '../data/finance_repository.dart';
import 'finance_widgets.dart';

class ResidentFinanceDashboard extends StatefulWidget {
  const ResidentFinanceDashboard({
    super.key,
    required this.repository,
    required this.membership,
    required this.user,
    required this.onNavigate,
    required this.onMakePayment,
  });

  final FinanceRepository repository;
  final SocietyMembership membership;
  final AuthUser user;
  final ValueChanged<int> onNavigate;
  final VoidCallback onMakePayment;

  @override
  State<ResidentFinanceDashboard> createState() =>
      _ResidentFinanceDashboardState();
}

class _ResidentFinanceDashboardState extends State<ResidentFinanceDashboard> {
  late Future<FinanceDashboard> _dashboard;

  @override
  void initState() {
    super.initState();
    _dashboard = _load();
  }

  @override
  void didUpdateWidget(covariant ResidentFinanceDashboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.membership.id != widget.membership.id ||
        oldWidget.membership.societyId != widget.membership.societyId ||
        oldWidget.membership.role != widget.membership.role) {
      _dashboard = _load();
    }
  }

  Future<FinanceDashboard> _load() => widget.repository.getDashboard(
    widget.membership.societyId,
    role: widget.membership.role,
  );

  Future<void> _refresh() async {
    final refreshed = _load();
    setState(() {
      _dashboard = refreshed;
    });
    try {
      await refreshed;
    } catch (_) {
      // The FutureBuilder presents the retryable error state.
    }
  }

  Future<void> _openBillDetails(FinanceBill bill) => showDialog<void>(
    context: context,
    builder: (context) => _ResidentBillDetailsDialog(
      repository: widget.repository,
      membership: widget.membership,
      billId: bill.id,
    ),
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<FinanceDashboard>(
    future: _dashboard,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const FinanceLoadingState(label: 'Loading your dashboard…');
      }
      if (snapshot.hasError) {
        return FinanceErrorState(error: snapshot.error!, onRetry: _refresh);
      }
      final dashboard = snapshot.data;
      if (dashboard == null) {
        return FinanceErrorState(
          error: const FormatException(
            'The server returned no dashboard data.',
          ),
          onRetry: _refresh,
        );
      }
      if (dashboard.role != widget.membership.role) {
        return FinanceErrorState(
          error: FormatException(
            'The server returned ${dashboard.role} data for the ${widget.membership.role} dashboard.',
          ),
          onRetry: _refresh,
        );
      }
      return RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
          children: [
            _WelcomeHeader(membership: widget.membership, user: widget.user),
            const SizedBox(height: 18),
            _OutstandingHero(
              dashboard: dashboard,
              onViewBills: () => widget.onNavigate(1),
            ),
            const SizedBox(height: 22),
            _SectionTitle(
              title: 'Quick actions',
              subtitle: 'Your most used resident tools',
            ),
            const SizedBox(height: 10),
            _QuickActions(
              onNavigate: widget.onNavigate,
              onMakePayment: widget.onMakePayment,
            ),
            const SizedBox(height: 24),
            _SectionTitle(
              title: 'Recent bills',
              subtitle: 'Your latest maintenance bills',
              actionLabel: 'View all',
              onAction: () => widget.onNavigate(1),
            ),
            const SizedBox(height: 10),
            if (dashboard.recentBills.isEmpty)
              const _InlineEmpty(
                icon: Icons.receipt_long_outlined,
                title: 'No bills yet',
                message: 'Bills issued for your flat will appear here.',
              )
            else
              _RecentBills(
                bills: dashboard.recentBills,
                pendingBillIds: dashboard.recentPayments
                    .where(
                      (payment) => payment.status == 'pending_verification',
                    )
                    .map((payment) => payment.billId)
                    .toSet(),
                onOpen: _openBillDetails,
              ),
            const SizedBox(height: 24),
            _SectionTitle(
              title: 'Recent payments',
              subtitle: 'Payment submissions and verification updates',
              actionLabel: 'History',
              onAction: () => widget.onNavigate(2),
            ),
            const SizedBox(height: 10),
            if (dashboard.recentPayments.isEmpty)
              const _InlineEmpty(
                icon: Icons.payments_outlined,
                title: 'No payments yet',
                message: 'Your payment activity will appear here.',
              )
            else
              _RecentPayments(payments: dashboard.recentPayments),
            const SizedBox(height: 24),
            _SectionTitle(
              title: 'My flat',
              subtitle: widget.membership.societyName,
            ),
            const SizedBox(height: 10),
            _FlatDetails(membership: widget.membership),
          ],
        ),
      );
    },
  );
}

class _WelcomeHeader extends StatelessWidget {
  const _WelcomeHeader({required this.membership, required this.user});

  final SocietyMembership membership;
  final AuthUser user;

  @override
  Widget build(BuildContext context) {
    final flat = _flatLabel(membership);
    return Row(
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: AppColors.blueSoft,
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Icon(Icons.home_work_outlined, color: AppColors.blue),
        ),
        const SizedBox(width: 13),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Welcome back, ${user.fullName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '${membership.societyName}  ·  $flat',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _OutstandingHero extends StatelessWidget {
  const _OutstandingHero({required this.dashboard, required this.onViewBills});

  final FinanceDashboard dashboard;
  final VoidCallback onViewBills;

  @override
  Widget build(BuildContext context) {
    final outstanding = dashboard.outstandingAmount;
    final paid = dashboard.collectedAmount;
    final nextDue = dashboard.nextDueDate;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.navy, AppColors.navyMuted],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: AppColors.navy.withValues(alpha: 0.16),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'OUTSTANDING DUES',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: outstanding > 0
                      ? Colors.white.withValues(alpha: 0.14)
                      : AppColors.success.withValues(alpha: 0.28),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  outstanding > 0 ? 'Payment due' : 'All clear',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              financeMoney(outstanding),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 38,
                fontWeight: FontWeight.w700,
                letterSpacing: -1.2,
              ),
            ),
          ),
          if (dashboard.overdueAmount > 0 || nextDue != null) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (dashboard.overdueAmount > 0)
                  _HeroInfoPill(
                    icon: Icons.warning_amber_rounded,
                    label: '${financeMoney(dashboard.overdueAmount)} overdue',
                    color: const Color(0xFFFFD6D6),
                  ),
                if (nextDue != null)
                  _HeroInfoPill(
                    icon: Icons.event_outlined,
                    label: 'Due ${_dateLabel(nextDue)}',
                    color: const Color(0xFFFFE0A6),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 18),
          Container(height: 1, color: Colors.white24),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _AmountSummary(
                  label: 'Paid',
                  amount: paid,
                  icon: Icons.check_circle_outline,
                  color: const Color(0xFF86EFAC),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _AmountSummary(
                  label: 'Awaiting verification',
                  amount: dashboard.pendingVerificationAmount,
                  detail:
                      '${dashboard.pendingVerificationCount} payment${dashboard.pendingVerificationCount == 1 ? '' : 's'}',
                  icon: Icons.hourglass_bottom_rounded,
                  color: const Color(0xFFFFE0A6),
                ),
              ),
            ],
          ),
          if (outstanding > 0) ...[
            const SizedBox(height: 17),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: onViewBills,
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: AppColors.navy,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                label: const Text(
                  'Pay a bill',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _HeroInfoPill extends StatelessWidget {
  const _HeroInfoPill({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

class _AmountSummary extends StatelessWidget {
  const _AmountSummary({
    required this.label,
    required this.amount,
    required this.icon,
    required this.color,
    this.detail,
  });

  final String label;
  final num amount;
  final IconData icon;
  final Color color;
  final String? detail;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 18, color: color),
      const SizedBox(width: 7),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(color: Colors.white70, fontSize: 11),
            ),
            const SizedBox(height: 2),
            Text(
              financeMoney(amount),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (detail != null) ...[
              const SizedBox(height: 2),
              Text(
                detail!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white70, fontSize: 10),
              ),
            ],
          ],
        ),
      ),
    ],
  );
}

class _QuickActions extends StatelessWidget {
  const _QuickActions({required this.onNavigate, required this.onMakePayment});

  final ValueChanged<int> onNavigate;
  final VoidCallback onMakePayment;

  @override
  Widget build(BuildContext context) {
    const actions = [
      (Icons.receipt_long_outlined, 'View bills', 1, false),
      (Icons.payments_outlined, 'Make payment', 1, true),
      (Icons.history_rounded, 'Payment history', 2, false),
      (Icons.description_outlined, 'View receipts', 3, false),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth < 340 ? 2 : 2;
        final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final (icon, label, index, makePayment) in actions)
              SizedBox(
                width: width,
                child: _QuickActionCard(
                  icon: icon,
                  label: label,
                  onTap: makePayment ? onMakePayment : () => onNavigate(index),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _QuickActionCard extends StatelessWidget {
  const _QuickActionCard({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surface,
    borderRadius: BorderRadius.circular(16),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        constraints: const BoxConstraints(minHeight: 72),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppColors.blueSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: AppColors.blue, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _RecentBills extends StatelessWidget {
  const _RecentBills({
    required this.bills,
    required this.pendingBillIds,
    required this.onOpen,
  });

  final List<FinanceBill> bills;
  final Set<String> pendingBillIds;
  final ValueChanged<FinanceBill> onOpen;

  @override
  Widget build(BuildContext context) => _ListCard(
    children: [
      for (var i = 0; i < bills.length; i++) ...[
        _BillRow(
          bill: bills[i],
          paymentPending: pendingBillIds.contains(bills[i].id),
          onTap: () => onOpen(bills[i]),
        ),
        if (i != bills.length - 1) const _RowDivider(),
      ],
    ],
  );
}

class _BillRow extends StatelessWidget {
  const _BillRow({
    required this.bill,
    required this.paymentPending,
    required this.onTap,
  });

  final FinanceBill bill;
  final bool paymentPending;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    key: Key('resident-recent-bill-${bill.id}'),
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: Row(
        children: [
          _DateTile(month: bill.billingMonth, year: bill.billingYear),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  bill.billingPeriod,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 5),
                Text(
                  '${bill.billNumber}\nDue ${_dateLabel(bill.dueDate)}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 104),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  financeMoney(bill.totalAmount),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 5),
                FinanceStatusBadge(
                  status: bill.status == 'paid'
                      ? bill.status
                      : paymentPending
                      ? 'pending_verification'
                      : bill.status,
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _ResidentBillDetailsDialog extends StatefulWidget {
  const _ResidentBillDetailsDialog({
    required this.repository,
    required this.membership,
    required this.billId,
  });

  final FinanceRepository repository;
  final SocietyMembership membership;
  final String billId;

  @override
  State<_ResidentBillDetailsDialog> createState() =>
      _ResidentBillDetailsDialogState();
}

class _ResidentBillDetailsDialogState
    extends State<_ResidentBillDetailsDialog> {
  late Future<_ResidentBillDetailData> _future = _load();

  Future<_ResidentBillDetailData> _load() async {
    final bill = await widget.repository.getBill(
      widget.membership.societyId,
      widget.billId,
      role: widget.membership.role,
    );
    final payments = await widget.repository.listPayments(
      widget.membership.societyId,
      role: widget.membership.role,
      billId: widget.billId,
      status: 'pending_verification',
    );
    return _ResidentBillDetailData(
      bill: bill,
      pendingVerification: payments.items.isNotEmpty,
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Bill details'),
    content: FutureBuilder<_ResidentBillDetailData>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SizedBox(
            height: 110,
            child: FinanceLoadingState(label: 'Loading bill details…'),
          );
        }
        if (snapshot.hasError) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Unable to load this bill.'),
              TextButton(
                onPressed: () => setState(() => _future = _load()),
                child: const Text('Try again'),
              ),
            ],
          );
        }
        final data = snapshot.data!;
        final bill = data.bill;
        final status = bill.status == 'paid'
            ? 'Paid'
            : data.pendingVerification
            ? 'Pending verification'
            : bill.status == 'overdue'
            ? 'Overdue'
            : 'Unpaid';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(bill.billNumber),
            Text(bill.billingPeriod),
            const SizedBox(height: 10),
            for (final entry in bill.charges.entries)
              _BillDetailLine(
                label: _billChargeLabel(entry.key),
                value: financeMoney(entry.value),
              ),
            const Divider(),
            _BillDetailLine(
              label: 'Bill total',
              value: financeMoney(bill.totalAmount),
            ),
            _BillDetailLine(
              label: 'Outstanding amount',
              value: financeMoney(bill.status == 'paid' ? 0 : bill.totalAmount),
            ),
            _BillDetailLine(label: 'Payment status', value: status),
            _BillDetailLine(label: 'Due date', value: _dateLabel(bill.dueDate)),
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
}

class _ResidentBillDetailData {
  const _ResidentBillDetailData({
    required this.bill,
    required this.pendingVerification,
  });

  final FinanceBill bill;
  final bool pendingVerification;
}

class _BillDetailLine extends StatelessWidget {
  const _BillDetailLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 10),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
      ],
    ),
  );
}

class _RecentPayments extends StatelessWidget {
  const _RecentPayments({required this.payments});

  final List<FinancePayment> payments;

  @override
  Widget build(BuildContext context) => _ListCard(
    children: [
      for (var i = 0; i < payments.length; i++) ...[
        _PaymentRow(payment: payments[i]),
        if (i != payments.length - 1) const _RowDivider(),
      ],
    ],
  );
}

class _PaymentRow extends StatelessWidget {
  const _PaymentRow({required this.payment});

  final FinancePayment payment;

  @override
  Widget build(BuildContext context) {
    final detail = [
      _paymentDateLabel(payment),
      _paymentMethodLabel(payment),
      if (payment.transactionReference?.isNotEmpty == true)
        'Ref ${payment.transactionReference}',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: switch (payment.status) {
                'completed' => AppColors.successSoft,
                'rejected' || 'failed' => AppColors.errorSoft,
                _ => AppColors.blueSoft,
              },
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(
              switch (payment.status) {
                'completed' => Icons.check_rounded,
                'rejected' || 'failed' => Icons.close_rounded,
                _ => Icons.hourglass_bottom_rounded,
              },
              color: switch (payment.status) {
                'completed' => AppColors.success,
                'rejected' || 'failed' => AppColors.error,
                _ => AppColors.blue,
              },
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  payment.billNumber ?? 'Maintenance payment',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 108),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  financeMoney(payment.amount),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 5),
                FinanceStatusBadge(status: payment.status),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FlatDetails extends StatelessWidget {
  const _FlatDetails({required this.membership});

  final SocietyMembership membership;

  @override
  Widget build(BuildContext context) {
    final details = <(IconData, String, String)>[
      (Icons.apartment_outlined, 'Flat', _flatLabel(membership)),
      if (membership.flatType != null)
        (Icons.home_outlined, 'Configuration', membership.flatType!),
      if (membership.floor != null)
        (Icons.stairs_outlined, 'Floor', '${membership.floor}'),
      if (membership.flatAreaSqFt != null)
        (
          Icons.square_foot_rounded,
          'Area',
          '${membership.flatAreaSqFt!.toStringAsFixed(0)} sq.ft.',
        ),
      if (membership.parkingNumber != null || membership.parkingDetails != null)
        (
          Icons.local_parking_outlined,
          'Parking',
          [
            membership.parkingNumber,
            membership.parkingDetails,
          ].whereType<String>().where((value) => value.isNotEmpty).join(' · '),
        ),
    ];
    return _ListCard(
      children: [
        for (var i = 0; i < details.length; i++) ...[
          _DetailRow(
            icon: details[i].$1,
            label: details[i].$2,
            value: details[i].$3,
          ),
          if (i != details.length - 1) const _RowDivider(),
        ],
        if (membership.parkingNumber == null &&
            membership.parkingDetails == null)
          const _DetailRow(
            icon: Icons.local_parking_outlined,
            label: 'Parking',
            value: 'No parking assigned',
          ),
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    child: Row(
      children: [
        Icon(icon, size: 19, color: AppColors.blue),
        const SizedBox(width: 11),
        Expanded(
          child: Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

class _DateTile extends StatelessWidget {
  const _DateTile({required this.month, required this.year});

  final int month;
  final int year;

  @override
  Widget build(BuildContext context) => Container(
    width: 44,
    height: 48,
    decoration: BoxDecoration(
      color: AppColors.blueSoft,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          _monthShort(month),
          style: const TextStyle(
            color: AppColors.blue,
            fontSize: 10,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          '$year'.substring(2),
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: 10,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 3),
              Text(
                subtitle!,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
              ),
            ],
          ],
        ),
      ),
      if (actionLabel != null)
        TextButton(
          onPressed: onAction,
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          ),
          child: Text(actionLabel!),
        ),
    ],
  );
}

class _InlineEmpty extends StatelessWidget {
  const _InlineEmpty({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppColors.surface,
      border: Border.all(color: AppColors.border),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      children: [
        Icon(icon, color: AppColors.textSecondary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 3),
              Text(
                message,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _ListCard extends StatelessWidget {
  const _ListCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: AppColors.surface,
      border: Border.all(color: AppColors.border),
      borderRadius: BorderRadius.circular(17),
    ),
    child: Column(children: children),
  );
}

class _RowDivider extends StatelessWidget {
  const _RowDivider();

  @override
  Widget build(BuildContext context) => const Divider(
    height: 1,
    thickness: 1,
    indent: 14,
    endIndent: 14,
    color: AppColors.border,
  );
}

String _flatLabel(SocietyMembership membership) {
  final number = membership.flatNumber;
  if (number == null) return 'Your flat';
  if (membership.wing == null || number.startsWith('${membership.wing}-')) {
    return number;
  }
  return '${membership.wing}-$number';
}

String _monthShort(int month) {
  const names = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  if (month < 1 || month > 12) return '—';
  return names[month - 1];
}

String _dateLabel(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')} ${_monthShort(date.month)} ${date.year}';

String _paymentMethodLabel(FinancePayment payment) {
  if (payment.offlineMode != null && payment.offlineMode!.isNotEmpty) {
    return payment.offlineMode!.replaceAll('_', ' ').toUpperCase();
  }
  return payment.paymentMethod.replaceAll('_', ' ').toUpperCase();
}

String _billChargeLabel(String key) => switch (key) {
  'maintenance' => 'Maintenance',
  'water' => 'Water',
  'sinkingFund' => 'Sinking fund',
  'repairFund' => 'Repair fund',
  'parking' => 'Parking',
  'other' => 'Other charges',
  _ => key,
};

String _paymentDateLabel(FinancePayment payment) =>
    payment.status == 'completed' && payment.verificationDate != null
    ? 'Verified ${_dateLabel(payment.verificationDate!)}'
    : 'Submitted ${_dateLabel(payment.createdAt)}';
