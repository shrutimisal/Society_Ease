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

class TreasurerBillManagementScreen extends StatefulWidget {
  const TreasurerBillManagementScreen({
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
  State<TreasurerBillManagementScreen> createState() =>
      _TreasurerBillManagementScreenState();
}

class _TreasurerBillManagementScreenState
    extends State<TreasurerBillManagementScreen> {
  String _selectedStatus = 'All';
  String _unitFilter = 'all';
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  late Future<_BillsPayload> _future;
  final List<FinanceBill> _additionalBills = [];
  bool _loadingMore = false;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void didUpdateWidget(covariant TreasurerBillManagementScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshVersion != oldWidget.refreshVersion) {
      _additionalBills.clear();
      _future = _load();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<_BillsPayload> _load() async {
    final results = await Future.wait<Object>([
      widget.repository.listBills(
        widget.membership.societyId,
        role: widget.membership.role,
      ),
      widget.repository.listPayments(
        widget.membership.societyId,
        role: widget.membership.role,
        status: 'pending_verification',
      ),
    ]);
    final billsPage = results[0] as FinancePage<FinanceBill>;
    final pendingPayments = results[1] as FinancePage<FinancePayment>;
    return _BillsPayload(
      bills: billsPage.items,
      total: billsPage.total,
      pendingBillIds: pendingPayments.items.map((p) => p.billId).toSet(),
    );
  }

  Future<void> _refresh() async {
    _additionalBills.clear();
    final future = _load();
    setState(() {
      _future = future;
    });
    await future;
  }

  Future<void> _loadMore(_BillsPayload data) async {
    if (_loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final page = await widget.repository.listBills(
        widget.membership.societyId,
        role: widget.membership.role,
        page: (_additionalBills.length + data.bills.length) ~/ 100 + 1,
      );
      if (mounted) {
        setState(() => _additionalBills.addAll(page.items));
      }
    } on ApiException catch (error) {
      if (mounted) _showError(error.message);
    } on FormatException catch (error) {
      if (mounted) _showError(financeFormatError(error));
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openGenerateBills() async {
    final generated = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => TreasurerGenerateBillsScreen(
          repository: widget.repository,
          membership: widget.membership,
          onRatesUpdated: widget.onChanged,
        ),
      ),
    );
    if (generated == true && mounted) {
      await _refresh();
      widget.onChanged();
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
          'Maintenance Bills Management',
          style: TextStyle(
            color: AppColors.navy,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Generate Monthly Bills',
            icon: const Icon(Icons.add_box_outlined, color: AppColors.navy),
            onPressed: _openGenerateBills,
          ),
          TreasurerSwitchDashboardButton(membership: widget.membership),
        ],
      ),
      body: FutureBuilder<_BillsPayload>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const FinanceLoadingState(label: 'Loading bills…');
          }
          if (snapshot.hasError && !snapshot.hasData) {
            return FinanceErrorState(
              error: snapshot.error!,
              onRetry: _refresh,
            );
          }
          final data = snapshot.data!;
          final allBills = [...data.bills, ..._additionalBills];
          final pendingBillIds = data.pendingBillIds;

          String effectiveStatus(FinanceBill bill) =>
              pendingBillIds.contains(bill.id)
                  ? 'pending_verification'
                  : bill.status;

          final unitScoped = allBills.where((bill) {
            if (_unitFilter == 'shop') return bill.isShopBill;
            if (_unitFilter == 'flat') return !bill.isShopBill;
            return true;
          }).toList(growable: false);

          final filtered = unitScoped.where((bill) {
            final status = effectiveStatus(bill);
            if (_selectedStatus != 'All') {
              if (_selectedStatus == 'unpaid') {
                if (bill.status != 'unpaid' && bill.status != 'overdue') {
                  return false;
                }
              } else if (status != _selectedStatus) {
                return false;
              }
            }
            if (_searchQuery.isNotEmpty) {
              final q = _searchQuery.toLowerCase();
              final matchUnit = bill.unitDisplayLabel.toLowerCase().contains(q);
              final matchFlat = (bill.flatNumber ?? '').toLowerCase().contains(
                q,
              );
              final matchShop = (bill.shopNumber ?? '').toLowerCase().contains(
                q,
              );
              final matchBill = bill.billNumber.toLowerCase().contains(q);
              final matchPeriod = bill.billingPeriod.toLowerCase().contains(q);
              if (!matchUnit &&
                  !matchFlat &&
                  !matchShop &&
                  !matchBill &&
                  !matchPeriod) {
                return false;
              }
            }
            return true;
          }).toList(growable: false);

          final unpaidCount = unitScoped
              .where((b) => b.status == 'unpaid' || b.status == 'overdue')
              .length;
          final paidCount = unitScoped.where((b) => b.status == 'paid').length;
          final pendingCount = unitScoped
              .where((b) => pendingBillIds.contains(b.id))
              .length;
          final totalFilteredAmount = filtered.fold<double>(
            0,
            (sum, b) => sum + b.totalAmount,
          );
          final hasShopBills = allBills.any((b) => b.isShopBill);

          return Column(
            children: [
              Container(
                color: AppColors.surface,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Column(
                  children: [
                    TextField(
                      controller: _searchController,
                      onChanged: (val) =>
                          setState(() => _searchQuery = val.trim()),
                      decoration: InputDecoration(
                        hintText:
                            'Search by flat (e.g. A-101), shop, or bill no...',
                        prefixIcon: const Icon(
                          Icons.search,
                          color: AppColors.navy,
                        ),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _searchQuery = '');
                                },
                              )
                            : null,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _FilterPill(
                            label: 'All (${unitScoped.length})',
                            isSelected: _selectedStatus == 'All',
                            onSelect: () =>
                                setState(() => _selectedStatus = 'All'),
                          ),
                          _FilterPill(
                            label: 'Unpaid ($unpaidCount)',
                            isSelected: _selectedStatus == 'unpaid',
                            onSelect: () =>
                                setState(() => _selectedStatus = 'unpaid'),
                          ),
                          _FilterPill(
                            label: 'Paid ($paidCount)',
                            isSelected: _selectedStatus == 'paid',
                            onSelect: () =>
                                setState(() => _selectedStatus = 'paid'),
                          ),
                          _FilterPill(
                            label: 'Pending ($pendingCount)',
                            isSelected:
                                _selectedStatus == 'pending_verification',
                            onSelect: () => setState(
                              () => _selectedStatus = 'pending_verification',
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (hasShopBills) ...[
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final option in const [
                              ('all', 'All units'),
                              ('flat', 'Residential flats'),
                              ('shop', 'Commercial shops'),
                            ])
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: FilterChip(
                                  label: Text(option.$2),
                                  selected: _unitFilter == option.$1,
                                  onSelected: (_) =>
                                      setState(() => _unitFilter = option.$1),
                                  selectedColor: AppColors.blueSoft,
                                  checkmarkColor: AppColors.navy,
                                  labelStyle: TextStyle(
                                    color: _unitFilter == option.$1
                                        ? AppColors.navy
                                        : AppColors.textSecondary,
                                    fontSize: 11,
                                    fontWeight: _unitFilter == option.$1
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                color: AppColors.blueSoft,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _unitFilter == 'all' &&
                                _selectedStatus == 'All' &&
                                _searchQuery.isEmpty
                            ? 'Showing ${filtered.length} of ${data.total} bills'
                            : 'Showing ${filtered.length} bills',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.navy,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          'Total: ${AppFormatters.formatCurrency(totalFilteredAmount)}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: filtered.isEmpty
                    ? RefreshIndicator(
                        onRefresh: _refresh,
                        child: ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: [
                            const SizedBox(height: 80),
                            EmptyStateView(
                              icon: Icons.receipt_long_outlined,
                              title: allBills.isEmpty
                                  ? 'No Bills Generated Yet'
                                  : 'No Bills Matching Filters',
                              message: allBills.isEmpty
                                  ? 'Generate monthly flat or shop bills once society rates are configured.'
                                  : 'Try clearing your filters or search keywords.',
                            ),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _refresh,
                        child: ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
                          itemCount:
                              filtered.length +
                              (allBills.length < data.total ? 1 : 0),
                          itemBuilder: (context, index) {
                            if (index >= filtered.length) {
                              return Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                  ),
                                  child: OutlinedButton(
                                    onPressed: _loadingMore
                                        ? null
                                        : () => _loadMore(data),
                                    child: _loadingMore
                                        ? const SizedBox.square(
                                            dimension: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Text('Load more bills'),
                                  ),
                                ),
                              );
                            }
                            final bill = filtered[index];
                            final status = effectiveStatus(bill);
                            return _BillListCard(
                              bill: bill,
                              effectiveStatus: status,
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => TreasurerBillBreakdownScreen(
                                    repository: widget.repository,
                                    membership: widget.membership,
                                    bill: bill,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
              ),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.blue,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('Generate New Bills'),
        onPressed: _openGenerateBills,
      ),
    );
  }
}

class _BillsPayload {
  const _BillsPayload({
    required this.bills,
    required this.total,
    required this.pendingBillIds,
  });

  final List<FinanceBill> bills;
  final int total;
  final Set<String> pendingBillIds;
}

class _BillListCard extends StatelessWidget {
  const _BillListCard({
    required this.bill,
    required this.effectiveStatus,
    required this.onTap,
  });

  final FinanceBill bill;
  final String effectiveStatus;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final unitShort = bill.isShopBill
        ? (bill.shopNumber ?? 'Shop')
        : (bill.wing != null &&
                  bill.wing!.isNotEmpty &&
                  bill.flatNumber != null &&
                  !bill.flatNumber!.startsWith('${bill.wing}-')
              ? '${bill.wing}-${bill.flatNumber}'
              : (bill.flatNumber ?? 'Flat'));
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 50,
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    color: bill.isShopBill
                        ? AppColors.blueSoft
                        : AppColors.fieldFill,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Center(
                    child: Text(
                      unitShort,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${bill.unitDisplayLabel} · ${bill.billingPeriod}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        bill.isShopBill
                            ? 'Commercial · ${bill.billNumber} · Due: ${AppFormatters.formatDate(bill.dueDate)}'
                            : 'Bill: ${bill.billNumber} · Due: ${AppFormatters.formatDate(bill.dueDate)}',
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
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      AppFormatters.formatCurrency(bill.totalAmount),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 2),
                    StatusBadge(status: effectiveStatus),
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

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.isSelected,
    required this.onSelect,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(label),
        selected: isSelected,
        onSelected: (_) => onSelect(),
        selectedColor: AppColors.navy,
        labelStyle: TextStyle(
          color: isSelected ? Colors.white : AppColors.textPrimary,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class TreasurerBillBreakdownScreen extends StatefulWidget {
  const TreasurerBillBreakdownScreen({
    super.key,
    required this.repository,
    required this.membership,
    required this.bill,
  });

  final FinanceRepository repository;
  final SocietyMembership membership;
  final FinanceBill bill;

  @override
  State<TreasurerBillBreakdownScreen> createState() =>
      _TreasurerBillBreakdownScreenState();
}

class _TreasurerBillBreakdownScreenState
    extends State<TreasurerBillBreakdownScreen> {
  late Future<
    ({
      FinanceBill bill,
      List<FinancePayment> payments,
      List<FinanceReceipt> receipts,
    })
  >
  _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<
    ({
      FinanceBill bill,
      List<FinancePayment> payments,
      List<FinanceReceipt> receipts,
    })
  >
  _load() async {
    final bill = await widget.repository.getBill(
      widget.membership.societyId,
      widget.bill.id,
      role: widget.membership.role,
    );
    final payments = await widget.repository.listPayments(
      widget.membership.societyId,
      role: widget.membership.role,
      billId: bill.id,
    );
    var receipts = const <FinanceReceipt>[];
    if (bill.status == 'paid') {
      final receiptsPage = await widget.repository.listReceipts(
        widget.membership.societyId,
        role: widget.membership.role,
        flatId: bill.flatId,
        shopId: bill.shopId,
      );
      receipts = receiptsPage.items
          .where((r) => r.billId == bill.id)
          .toList(growable: false);
    }
    return (bill: bill, payments: payments.items, receipts: receipts);
  }

  @override
  Widget build(BuildContext context) {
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
      body: FutureBuilder(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const FinanceLoadingState(label: 'Loading bill details…');
          }
          if (snapshot.hasError && !snapshot.hasData) {
            return FinanceErrorState(
              error: snapshot.error!,
              onRetry: () => setState(() {
                _future = _load();
              }),
            );
          }
          final data = snapshot.data!;
          final bill = data.bill;
          final payments = data.payments;
          final receipts = data.receipts;
          final isPending = payments.any(
            (p) => p.status == 'pending_verification',
          );
          final isPaid = bill.status == 'paid';
          final badgeStatus = isPending ? 'pending_verification' : bill.status;
          final charges = bill.isShopBill
              ? bill.charges.entries
                    .where((e) => e.key == 'maintenance' || e.value > 0)
                    .toList(growable: false)
              : bill.charges.entries.toList(growable: false);

          return RefreshIndicator(
            onRefresh: () async {
              final next = _load();
              setState(() {
                _future = next;
              });
              await next;
            },
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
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
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                bill.billingPeriod,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.navy,
                                ),
                              ),
                            ),
                            StatusBadge(status: badgeStatus, isLarge: true),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const Divider(color: AppColors.border),
                        const SizedBox(height: 12),
                        _BillInfoRow(
                          label: 'Bill Number',
                          value: bill.billNumber,
                        ),
                        const SizedBox(height: 8),
                        _BillInfoRow(
                          label: bill.isShopBill ? 'Shop' : 'Flat Number',
                          value: bill.unitDisplayLabel,
                        ),
                        if (bill.isShopBill) ...[
                          const SizedBox(height: 8),
                          const _BillInfoRow(
                            label: 'Category',
                            value: 'Commercial',
                          ),
                        ],
                        const SizedBox(height: 8),
                        _BillInfoRow(
                          label: 'Billing Cycle',
                          value: bill.billingPeriod,
                        ),
                        const SizedBox(height: 8),
                        _BillInfoRow(
                          label: 'Due Date',
                          value: AppFormatters.formatDate(bill.dueDate),
                          valueColor: bill.status == 'overdue'
                              ? AppColors.error
                              : AppColors.textPrimary,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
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
                        for (final entry in charges)
                          if (entry.value > 0 || entry.key == 'maintenance')
                            _ChargeLineRow(
                              label: treasurerChargeLabel(entry.key),
                              amount: entry.value,
                            ),
                        const Divider(height: 24, color: AppColors.border),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Expanded(
                              child: Text(
                                'Total Payable Amount',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.navy,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerRight,
                                child: Text(
                                  AppFormatters.formatCurrency(bill.totalAmount),
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.navy,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (isPending) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE3F2FD),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFF90CAF9)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.hourglass_top,
                            color: Color(0xFF1565C0),
                            size: 22,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Offline Payment Pending Verification',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                    color: Color(0xFF0D47A1),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  widget.membership.role == 'treasurer'
                                      ? 'Review this submission in the Verify tab to approve or reject against bank records.'
                                      : 'This payment submission is awaiting Treasurer verification.',
                                  style: const TextStyle(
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
                  ],
                  if (isPaid && receipts.isNotEmpty) ...[
                    const SizedBox(height: 16),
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
                            backgroundColor: AppColors.success,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: const Icon(Icons.receipt, size: 20),
                          label: Text(
                            'View Official Receipt · ${receipt.receiptNumber}',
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
            ),
          );
        },
      ),
    );
  }
}

class _BillInfoRow extends StatelessWidget {
  const _BillInfoRow({
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Expanded(
        child: Text(
          label,
          style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
      ),
      const SizedBox(width: 8),
      Flexible(
        child: Text(
          value,
          textAlign: TextAlign.end,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: valueColor ?? AppColors.textPrimary,
          ),
        ),
      ),
    ],
  );
}

class _ChargeLineRow extends StatelessWidget {
  const _ChargeLineRow({required this.label, required this.amount});

  final String label;
  final double amount;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(fontSize: 13, color: AppColors.textPrimary),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          AppFormatters.formatCurrency(amount),
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppColors.navy,
          ),
        ),
      ],
    ),
  );
}

enum _GenerateScope { flats, shops }

class TreasurerGenerateBillsScreen extends StatefulWidget {
  const TreasurerGenerateBillsScreen({
    super.key,
    required this.repository,
    required this.membership,
    required this.onRatesUpdated,
  });

  final FinanceRepository repository;
  final SocietyMembership membership;
  final VoidCallback onRatesUpdated;

  @override
  State<TreasurerGenerateBillsScreen> createState() =>
      _TreasurerGenerateBillsScreenState();
}

class _TreasurerGenerateBillsScreenState
    extends State<TreasurerGenerateBillsScreen> {
  _GenerateScope _scope = _GenerateScope.flats;
  late int _billingMonth = DateTime.now().month;
  late int _billingYear = DateTime.now().year;
  bool _generating = false;

  late Future<MaintenanceConfig> _flatConfigFuture;
  Future<ShopMaintenanceConfig>? _shopConfigFuture;

  @override
  void initState() {
    super.initState();
    _flatConfigFuture = widget.repository.getMaintenanceConfig(
      widget.membership.societyId,
      role: widget.membership.role,
    );
  }

  void _selectScope(_GenerateScope scope) {
    setState(() {
      _scope = scope;
      if (scope == _GenerateScope.shops && _shopConfigFuture == null) {
        _shopConfigFuture = widget.repository.getShopMaintenanceConfig(
          widget.membership.societyId,
          role: widget.membership.role,
        );
      }
    });
  }

  Future<void> _submitGenerate() async {
    final isShops = _scope == _GenerateScope.shops;
    final cycleLabel = '${_monthName(_billingMonth)} $_billingYear';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        scrollable: true,
        title: Text(
          isShops ? 'Generate shop bills?' : 'Generate monthly bills?',
        ),
        content: Text(
          isShops
              ? 'This creates commercial maintenance bills for every active shop for $cycleLabel using the configured fixed monthly shop amount.'
              : 'This creates server-calculated residential bills for every flat for $cycleLabel. A billing cycle cannot be generated twice.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: Text(isShops ? 'Generate Shop Bills' : 'Generate Bills'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _generating = true);
    try {
      final bills = isShops
          ? await widget.repository.generateShopBills(
              widget.membership.societyId,
              role: widget.membership.role,
              billingMonth: _billingMonth,
              billingYear: _billingYear,
            )
          : await widget.repository.generateBills(
              widget.membership.societyId,
              role: widget.membership.role,
              billingMonth: _billingMonth,
              billingYear: _billingYear,
            );
      if (!mounted) return;
      setState(() => _generating = false);
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogCtx) => AlertDialog(
          scrollable: true,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Row(
            children: [
              Icon(Icons.check_circle, color: AppColors.success, size: 28),
              SizedBox(width: 10),
              Expanded(child: Text('Bills Generated!')),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Generated ${bills.length} ${isShops ? 'commercial shop' : 'residential flat'} bills for $cycleLabel.',
                style: const TextStyle(fontSize: 14, height: 1.4),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.fieldFill,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Total Bills: ${bills.length}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      'Cycle: $cycleLabel',
                      style: const TextStyle(fontSize: 12),
                    ),
                    const Text(
                      'Status: Issued as Unpaid',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            ElevatedButton(
              onPressed: () {
                Navigator.of(dialogCtx).pop();
                Navigator.of(context).pop(true);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.blue,
                foregroundColor: Colors.white,
              ),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    } on ApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } on FormatException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(financeFormatError(error))));
      }
    } finally {
      if (mounted) setState(() => _generating = false);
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
          'Generate Monthly Bills',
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
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.blueSoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.blue.withValues(alpha: 0.3),
                ),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, color: AppColors.navy, size: 20),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Bills are calculated server-side using your saved society maintenance & parking rates. Generate monthly bills for residential flats or commercial shops.',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.navy,
                        height: 1.4,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            SegmentedButton<_GenerateScope>(
              segments: const [
                ButtonSegment(
                  value: _GenerateScope.flats,
                  icon: Icon(Icons.apartment_outlined),
                  label: Text('Residential Flats'),
                ),
                ButtonSegment(
                  value: _GenerateScope.shops,
                  icon: Icon(Icons.storefront_outlined),
                  label: Text('Commercial Shops'),
                ),
              ],
              selected: {_scope},
              onSelectionChanged: (s) => _selectScope(s.first),
            ),
            const SizedBox(height: 16),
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
                    '1. Select Billing Cycle',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: DropdownButtonFormField<int>(
                          isExpanded: true,
                          initialValue: _billingMonth,
                          decoration: const InputDecoration(labelText: 'Month'),
                          items: [
                            for (var m = 1; m <= 12; m++)
                              DropdownMenuItem(
                                value: m,
                                child: Text(_monthName(m)),
                              ),
                          ],
                          onChanged: _generating
                              ? null
                              : (val) => setState(() => _billingMonth = val!),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: DropdownButtonFormField<int>(
                          isExpanded: true,
                          initialValue: _billingYear,
                          decoration: const InputDecoration(labelText: 'Year'),
                          items: [
                            for (
                              var y = DateTime.now().year - 1;
                              y <= DateTime.now().year + 1;
                              y++
                            )
                              DropdownMenuItem(value: y, child: Text('$y')),
                          ],
                          onChanged: _generating
                              ? null
                              : (val) => setState(() => _billingYear = val!),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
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
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          '2. Configured Rate Rules',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => TreasurerRatesScreen(
                                repository: widget.repository,
                                membership: widget.membership,
                                onChanged: widget.onRatesUpdated,
                              ),
                            ),
                          );
                          if (!mounted) return;
                          setState(() {
                            _flatConfigFuture = widget.repository
                                .getMaintenanceConfig(
                                  widget.membership.societyId,
                                  role: widget.membership.role,
                                );
                            if (_shopConfigFuture != null) {
                              _shopConfigFuture = widget.repository
                                  .getShopMaintenanceConfig(
                                    widget.membership.societyId,
                                    role: widget.membership.role,
                                  );
                            }
                          });
                        },
                        child: const Text('Edit Rates'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_scope == _GenerateScope.flats)
                    FutureBuilder<MaintenanceConfig>(
                      future: _flatConfigFuture,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return const LinearProgressIndicator();
                        }
                        if (snapshot.hasError || !snapshot.hasData) {
                          return const Text(
                            'Unable to load flat maintenance rate preview.',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          );
                        }
                        final cfg = snapshot.data!;
                        final method = cfg.maintenanceMethod == 'by_bhk'
                            ? 'By BHK Configuration'
                            : 'Fixed Monthly per Flat';
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _BillInfoRow(label: 'Method', value: method),
                            const SizedBox(height: 6),
                            if (cfg.maintenanceMethod != 'by_bhk' &&
                                cfg.fixedMonthlyAmount != null) ...[
                              _BillInfoRow(
                                label: 'Monthly Flat Rate',
                                value: AppFormatters.formatCurrency(
                                  cfg.fixedMonthlyAmount!,
                                ),
                              ),
                              const SizedBox(height: 6),
                            ],
                            for (final rate in cfg.bhkRates) ...[
                              _BillInfoRow(
                                label: '${rate.bhkType} Rate',
                                value: AppFormatters.formatCurrency(
                                  rate.amount,
                                ),
                              ),
                              const SizedBox(height: 6),
                            ],
                            _BillInfoRow(
                              label: 'Parking Per Slot',
                              value: AppFormatters.formatCurrency(
                                cfg.parkingPerSlot,
                              ),
                            ),
                            const SizedBox(height: 6),
                            _BillInfoRow(
                              label: 'Due Day',
                              value: 'Day ${cfg.dueDay} of cycle',
                            ),
                          ],
                        );
                      },
                    )
                  else
                    FutureBuilder<ShopMaintenanceConfig>(
                      future: _shopConfigFuture,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return const LinearProgressIndicator();
                        }
                        if (snapshot.hasError || !snapshot.hasData) {
                          return const Text(
                            'Unable to load shop maintenance rate preview.',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          );
                        }
                        final cfg = snapshot.data!;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const _BillInfoRow(
                              label: 'Billing Model',
                              value: 'Fixed Monthly per Active Shop',
                            ),
                            const SizedBox(height: 6),
                            _BillInfoRow(
                              label: 'Fixed Monthly Amount',
                              value: cfg.fixedMonthlyAmount != null
                                  ? AppFormatters.formatCurrency(
                                      cfg.fixedMonthlyAmount!,
                                    )
                                  : 'Not configured',
                            ),
                            const SizedBox(height: 6),
                            _BillInfoRow(
                              label: 'Due Day',
                              value: 'Day ${cfg.dueDay} of cycle',
                            ),
                          ],
                        );
                      },
                    ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              key: const ValueKey('treasurer-generate-bills-submit'),
              onPressed: _generating ? null : _submitGenerate,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.blue,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: _generating
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.publish, size: 20),
              label: Text(
                _generating
                    ? 'Generating…'
                    : _scope == _GenerateScope.shops
                    ? 'Generate Commercial Shop Bills'
                    : 'Generate Monthly Bills',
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
