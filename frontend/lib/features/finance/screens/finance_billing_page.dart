import 'package:flutter/material.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../auth/data/auth_models.dart';
import '../data/finance_models.dart';
import '../data/finance_repository.dart';
import 'finance_widgets.dart';

class FinanceBillingPage extends StatefulWidget {
  const FinanceBillingPage({
    super.key,
    required this.repository,
    required this.membership,
    required this.onChanged,
    required this.canGenerateBills,
    this.startPayment = false,
  });

  final FinanceRepository repository;
  final SocietyMembership membership;
  final VoidCallback onChanged;
  final bool canGenerateBills;
  final bool startPayment;

  @override
  State<FinanceBillingPage> createState() => _FinanceBillingPageState();
}

class _FinanceBillingPageState extends State<FinanceBillingPage> {
  late Future<_BillsData> _future;
  final List<FinanceBill> _additionalBills = [];
  bool _loadingMore = false;
  String _unitFilter = 'all';

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  String? get _scopedFlatId =>
      widget.membership.role == 'resident' && !widget.membership.hasShops
          ? widget.membership.flatId
          : null;

  Future<_BillsData> _load() async {
    final bills = await widget.repository.listBills(
      widget.membership.societyId,
      role: widget.membership.role,
      flatId: _scopedFlatId,
    );
    final payments = widget.membership.role == 'resident'
        ? await widget.repository.listPayments(
            widget.membership.societyId,
            role: widget.membership.role,
            flatId: _scopedFlatId,
            status: 'pending_verification',
          )
        : const FinancePage<FinancePayment>(items: [], total: 0);
    return _BillsData(
      bills: bills.items,
      total: bills.total,
      pendingPayments: payments.items,
    );
  }

  Future<void> _refresh() async {
    _additionalBills.clear();
    setState(() {
      _future = _load();
    });
    await _future;
  }

  Future<void> _loadMore(_BillsData data) async {
    if (_loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final page = await widget.repository.listBills(
        widget.membership.societyId,
        role: widget.membership.role,
        flatId: _scopedFlatId,
        page: (_additionalBills.length + data.bills.length) ~/ 100 + 1,
      );
      if (mounted) setState(() => _additionalBills.addAll(page.items));
    } on ApiException catch (error) {
      if (mounted) _showError(error.message);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _generateBills() async {
    final cycle = await showDialog<({int month, int year})>(
      context: context,
      builder: (context) => const _BillingCycleDialog(),
    );
    if (cycle == null || !mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Generate monthly bills?'),
        content: Text(
          'This creates server-calculated bills for every flat for '
          '${_monthName(cycle.month)} ${cycle.year}. A billing cycle cannot '
          'be generated twice.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Generate'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final bills = await widget.repository.generateBills(
        widget.membership.societyId,
        role: widget.membership.role,
        billingMonth: cycle.month,
        billingYear: cycle.year,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${bills.length} bills generated.')),
      );
      await _refresh();
      if (mounted) widget.onChanged();
    } on ApiException catch (error) {
      if (mounted) _showError(error.message);
    } on FormatException catch (error) {
      if (mounted) _showError(financeFormatError(error));
    }
  }

  Future<void> _generateShopBills() async {
    final cycle = await showDialog<({int month, int year})>(
      context: context,
      builder: (context) => const _BillingCycleDialog(),
    );
    if (cycle == null || !mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Generate shop bills?'),
        content: Text(
          'This creates commercial maintenance bills for every active shop for '
          '${_monthName(cycle.month)} ${cycle.year} using the configured fixed monthly shop amount.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Generate shop bills'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final bills = await widget.repository.generateShopBills(
        widget.membership.societyId,
        role: widget.membership.role,
        billingMonth: cycle.month,
        billingYear: cycle.year,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${bills.length} shop bills generated.')),
      );
      await _refresh();
      if (mounted) widget.onChanged();
    } on ApiException catch (error) {
      if (mounted) _showError(error.message);
    } on FormatException catch (error) {
      if (mounted) _showError(financeFormatError(error));
    }
  }

  Future<void> _selectBillForPayment(
    FinanceBill bill,
    Set<String> pendingIds,
  ) async {
    if (bill.status == 'paid' || pendingIds.contains(bill.id)) {
      _showError(
        bill.status == 'paid'
            ? 'This bill is already paid.'
            : 'A payment for this bill is already awaiting verification.',
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text('Pay ${bill.billingPeriod}?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(bill.billNumber),
            const SizedBox(height: 8),
            for (final entry in bill.charges.entries)
              _ChargeLine(label: _chargeLabel(entry.key), amount: entry.value),
            const Divider(),
            _ChargeLine(
              label: 'Amount due',
              amount: bill.totalAmount,
              bold: true,
            ),
            const SizedBox(height: 8),
            Text(
              'Due ${_dateLabel(bill.dueDate)} · ${_statusLabel(bill.status)}',
            ),
            const SizedBox(height: 8),
            const Text(
              'Payment remains pending until the Treasurer verifies your offline payment.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await _submitOfflinePayment(bill);
  }

  Future<void> _submitOfflinePayment(FinanceBill bill) async {
    if (bill.status == 'paid') {
      _showError('This bill is already paid.');
      return;
    }
    final input = await showDialog<_OfflinePaymentInput>(
      context: context,
      builder: (context) => const _OfflinePaymentDialog(),
    );
    if (input == null || !mounted) return;
    try {
      await widget.repository.submitOfflinePayment(
        widget.membership.societyId,
        bill.id,
        role: widget.membership.role,
        offlineMode: input.mode,
        transactionReference: input.reference,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Payment submitted for Treasurer verification.'),
        ),
      );
      await _refresh();
      if (mounted) widget.onChanged();
    } on ApiException catch (error) {
      if (mounted) _showError(error.message);
    } on FormatException catch (error) {
      if (mounted) _showError(financeFormatError(error));
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_BillsData>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const FinanceLoadingState(label: 'Loading bills…');
        }
        if (snapshot.hasError) {
          return FinanceErrorState(
            error: snapshot.error!,
            onRetry: () {
              _additionalBills.clear();
              setState(() {
                _future = _load();
              });
            },
          );
        }
        final data = snapshot.data!;
        final shownBills = [...data.bills, ..._additionalBills];
        final filteredBills = shownBills
            .where((bill) {
              if (_unitFilter == 'shop') return bill.isShopBill;
              if (_unitFilter == 'flat') return !bill.isShopBill;
              return true;
            })
            .toList(growable: false);
        final hasShopBills = shownBills.any((bill) => bill.isShopBill);
        final pendingIds = data.pendingPayments
            .map((item) => item.billId)
            .toSet();
        final eligibleBills = shownBills
            .where(
              (bill) => bill.status != 'paid' && !pendingIds.contains(bill.id),
            )
            .toList(growable: false);
        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            children: [
              if (widget.startPayment &&
                  widget.membership.role == 'resident') ...[
                Text(
                  'Choose a bill to pay',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  'Select an unpaid bill, review its charges, then submit your offline payment details.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                if (eligibleBills.isEmpty)
                  const FinanceEmptyState(
                    title: 'No bills available for payment',
                    message:
                        'All bills are paid or already have a payment awaiting verification.',
                    icon: Icons.verified_outlined,
                  )
                else
                  for (final bill in eligibleBills)
                    _PaymentBillChoice(
                      bill: bill,
                      onTap: () => _selectBillForPayment(bill, pendingIds),
                    ),
                const SizedBox(height: 20),
                const Divider(),
              ],
              if (widget.canGenerateBills) ...[
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    FilledButton.icon(
                      onPressed: _generateBills,
                      icon: const Icon(Icons.add),
                      label: const Text('Generate monthly bills'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _generateShopBills,
                      icon: const Icon(Icons.storefront_outlined),
                      label: const Text('Generate shop bills'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
              ],
              if (hasShopBills || widget.canGenerateBills) ...[
                Wrap(
                  spacing: 8,
                  children: [
                    for (final option in const [
                      ('all', 'All units'),
                      ('flat', 'Residential flats'),
                      ('shop', 'Commercial shops'),
                    ])
                      ChoiceChip(
                        label: Text(option.$2),
                        selected: _unitFilter == option.$1,
                        onSelected: (_) =>
                            setState(() => _unitFilter = option.$1),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              if (filteredBills.isEmpty)
                FinanceEmptyState(
                  title: 'No bills found',
                  message: widget.canGenerateBills
                      ? 'Generate a billing cycle after rates and unit details are configured.'
                      : 'Bills issued by your society will appear here.',
                  icon: Icons.receipt_long_outlined,
                )
              else ...[
                Text(
                  _unitFilter == 'all'
                      ? '${filteredBills.length} of ${data.total} bills'
                      : '${filteredBills.length} matching bills',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                for (final bill in filteredBills)
                  _BillCard(
                    bill: bill,
                    isResident: widget.membership.role == 'resident',
                    paymentPending: pendingIds.contains(bill.id),
                    onPay: () => _selectBillForPayment(bill, pendingIds),
                  ),
                if (shownBills.length < data.total)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: OutlinedButton(
                        onPressed: _loadingMore ? null : () => _loadMore(data),
                        child: _loadingMore
                            ? const SizedBox(
                                height: 18,
                                width: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Load more bills'),
                      ),
                    ),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _BillsData {
  const _BillsData({
    required this.bills,
    required this.total,
    required this.pendingPayments,
  });

  final List<FinanceBill> bills;
  final int total;
  final List<FinancePayment> pendingPayments;
}

class _PaymentBillChoice extends StatelessWidget {
  const _PaymentBillChoice({required this.bill, required this.onTap});

  final FinanceBill bill;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    key: Key('payment-choice-${bill.id}'),
    margin: const EdgeInsets.symmetric(vertical: 5),
    child: ListTile(
      leading: const CircleAvatar(
        backgroundColor: AppColors.blueSoft,
        child: Icon(Icons.receipt_long_outlined, color: AppColors.blue),
      ),
      title: Text(bill.billingPeriod),
      subtitle: Text(
        '${bill.billNumber}\nDue ${_dateLabel(bill.dueDate)} · ${_statusLabel(bill.status)}',
      ),
      isThreeLine: true,
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(financeMoney(bill.totalAmount)),
          const Icon(Icons.chevron_right_rounded),
        ],
      ),
      onTap: onTap,
    ),
  );
}

class _BillCard extends StatelessWidget {
  const _BillCard({
    required this.bill,
    required this.isResident,
    required this.paymentPending,
    required this.onPay,
  });

  final FinanceBill bill;
  final bool isResident;
  final bool paymentPending;
  final VoidCallback onPay;

  @override
  Widget build(BuildContext context) {
    final status = paymentPending ? 'pending_verification' : bill.status;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        title: Text(
          bill.billingPeriod,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Text(
            bill.isShopBill
                ? '${bill.unitDisplayLabel} · Commercial · ${bill.billNumber}'
                : '${bill.flatNumber ?? (bill.flatId != null ? 'Flat ${bill.flatId}' : 'Flat')} · ${bill.billNumber}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              financeMoney(bill.totalAmount),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            FinanceStatusBadge(status: status),
          ],
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          const Divider(),
          for (final entry in bill.charges.entries)
            if (entry.value > 0)
              _ChargeLine(label: _chargeLabel(entry.key), amount: entry.value),
          if (_snapshotSummary(bill) case final snapshotText?)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                snapshotText,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
              ),
            ),
          if (isResident) ...[
            _ChargeLine(
              label: 'Bill total',
              amount: bill.totalAmount,
              bold: true,
            ),
            _ChargeLine(
              label: 'Outstanding amount',
              amount: bill.status == 'paid' ? 0 : bill.totalAmount,
            ),
          ] else
            _ChargeLine(
              label: 'Total payable',
              amount: bill.totalAmount,
              bold: true,
            ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Due ${_dateLabel(bill.dueDate)}',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
          ),
          if (isResident && bill.status != 'paid' && !paymentPending) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: onPay,
                icon: const Icon(Icons.account_balance_outlined),
                label: const Text('Submit offline payment'),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Online payments are not enabled. Your offline submission is not marked paid until verified.',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
          ],
          if (paymentPending)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'A payment for this bill is already awaiting verification.',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: AppColors.blue),
              ),
            ),
        ],
      ),
    );
  }
}

class _ChargeLine extends StatelessWidget {
  const _ChargeLine({
    required this.label,
    required this.amount,
    this.bold = false,
  });

  final String label;
  final double amount;
  final bool bold;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: bold ? const TextStyle(fontWeight: FontWeight.w700) : null,
          ),
        ),
        const SizedBox(width: 8),
        Text(
          financeMoney(amount),
          style: bold ? const TextStyle(fontWeight: FontWeight.w700) : null,
        ),
      ],
    ),
  );
}

class _BillingCycleDialog extends StatefulWidget {
  const _BillingCycleDialog();

  @override
  State<_BillingCycleDialog> createState() => _BillingCycleDialogState();
}

class _BillingCycleDialogState extends State<_BillingCycleDialog> {
  late int _month = DateTime.now().month;
  late int _year = DateTime.now().year;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Choose billing cycle'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<int>(
            initialValue: _month,
            decoration: const InputDecoration(labelText: 'Month'),
            items: [
              for (var month = 1; month <= 12; month++)
                DropdownMenuItem(value: month, child: Text(_monthName(month))),
            ],
            onChanged: (value) => setState(() => _month = value!),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: _year,
            decoration: const InputDecoration(labelText: 'Year'),
            items: [
              for (
                var year = DateTime.now().year - 1;
                year <= DateTime.now().year + 1;
                year++
              )
                DropdownMenuItem(value: year, child: Text('$year')),
            ],
            onChanged: (value) => setState(() => _year = value!),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, (month: _month, year: _year)),
          child: const Text('Continue'),
        ),
      ],
    );
  }
}

class _OfflinePaymentInput {
  const _OfflinePaymentInput({required this.mode, this.reference});

  final String mode;
  final String? reference;
}

class _OfflinePaymentDialog extends StatefulWidget {
  const _OfflinePaymentDialog();

  @override
  State<_OfflinePaymentDialog> createState() => _OfflinePaymentDialogState();
}

class _OfflinePaymentDialogState extends State<_OfflinePaymentDialog> {
  final _formKey = GlobalKey<FormState>();
  final _reference = TextEditingController();
  String _mode = 'upi';

  bool get _requiresReference => _mode != 'cash';

  @override
  void dispose() {
    _reference.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('Submit offline payment'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Enter the payment method and reference. The server will use the bill amount; Treasurer verification is required before the bill is marked paid.',
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _mode,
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
              onChanged: (value) => setState(() => _mode = value ?? 'upi'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _reference,
              enabled: _requiresReference,
              decoration: InputDecoration(
                labelText: 'Transaction reference',
                hintText: 'UTR or cheque number',
                helperText: _requiresReference
                    ? '3–128 letters, digits, dot, underscore, slash or hyphen'
                    : 'Reference is optional for cash',
              ),
              maxLength: 128,
              validator: (value) {
                final text = value?.trim() ?? '';
                if (!_requiresReference && text.isEmpty) return null;
                if (text.length < 3 ||
                    !RegExp(
                      r'^[A-Za-z0-9][A-Za-z0-9._/-]{2,127}$',
                    ).hasMatch(text)) {
                  return 'Enter a valid reference (3–128 characters)';
                }
                return null;
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (!(_formKey.currentState?.validate() ?? false)) return;
            Navigator.pop(
              context,
              _OfflinePaymentInput(
                mode: _mode,
                reference: _reference.text.trim().isEmpty
                    ? null
                    : _reference.text.trim(),
              ),
            );
          },
          child: const Text('Submit for verification'),
        ),
      ],
    );
  }
}

String _chargeLabel(String key) => switch (key) {
  'maintenance' => 'Regular maintenance',
  'water' => 'Water charges',
  'sinkingFund' => 'Sinking fund',
  'repairFund' => 'Repair fund',
  'parking' => 'Parking maintenance',
  'other' => 'Other charges',
  _ => key,
};

String? _snapshotSummary(FinanceBill bill) {
  final rates = bill.billingCalculationSnapshot?.rates;
  if (rates == null) return null;
  return switch (rates.maintenanceMethod) {
    'fixed_per_flat' when rates.fixedMonthlyAmount != null =>
      'Calculation snapshot: Fixed ${financeMoney(rates.fixedMonthlyAmount!)}/month',
    'by_bhk' => 'Calculation snapshot: BHK-based monthly rate',
    'fixed_per_shop' when rates.fixedMonthlyAmount != null =>
      'Calculation snapshot: Fixed shop rate ${financeMoney(rates.fixedMonthlyAmount!)}/month',
    _ => null,
  };
}

String _statusLabel(String status) => switch (status) {
  'unpaid' => 'Unpaid',
  'overdue' => 'Overdue',
  'paid' => 'Paid',
  'pending_verification' => 'Pending verification',
  _ => status,
};

String _monthName(int month) {
  const names = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  return names[month - 1];
}

String _dateLabel(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
