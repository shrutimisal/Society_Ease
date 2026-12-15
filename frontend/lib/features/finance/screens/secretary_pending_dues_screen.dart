import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../auth/data/auth_models.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/metric_card.dart';
import '../../shared/widgets/status_badge.dart';
import '../data/finance_models.dart';
import '../data/finance_repository.dart';
import 'finance_widgets.dart';
import 'treasurer_bill_management_screen.dart';
import 'treasurer_common.dart';

class SecretaryPendingDuesScreen extends StatefulWidget {
  const SecretaryPendingDuesScreen({
    super.key,
    required this.repository,
    required this.membership,
    this.refreshVersion = 0,
  });

  final FinanceRepository repository;
  final SocietyMembership membership;
  final int refreshVersion;

  @override
  State<SecretaryPendingDuesScreen> createState() =>
      _SecretaryPendingDuesScreenState();
}

class _SecretaryPendingDuesScreenState
    extends State<SecretaryPendingDuesScreen> {
  String _selectedFilter = 'All';
  late Future<_PendingDuesPayload> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void didUpdateWidget(covariant SecretaryPendingDuesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshVersion != oldWidget.refreshVersion) {
      _future = _load();
    }
  }

  Future<_PendingDuesPayload> _load() async {
    final results = await Future.wait<Object>([
      widget.repository.listBills(
        widget.membership.societyId,
        role: widget.membership.role,
      ),
      widget.repository.listFlats(
        widget.membership.societyId,
        role: widget.membership.role,
      ),
    ]);
    final bills = (results[0] as FinancePage<FinanceBill>).items;
    final flats = results[1] as List<FinanceFlat>;
    return _PendingDuesPayload(bills: bills, flats: flats);
  }

  Future<void> _refresh() async {
    final next = _load();
    setState(() {
      _future = next;
    });
    await next;
  }

  void _openUnitBills(BuildContext context, _UnitDueGroup unit) {
    if (unit.bills.length == 1) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => TreasurerBillBreakdownScreen(
            repository: widget.repository,
            membership: widget.membership,
            bill: unit.bills.first,
          ),
        ),
      );
      return;
    }

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => Container(
        decoration: const BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${unit.title} · Unpaid Bills',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.navy,
                ),
              ),
              const SizedBox(height: 12),
              for (final bill in unit.bills)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${bill.billingPeriod} · ${bill.billNumber}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  subtitle: Text(
                    'Due: ${AppFormatters.formatDate(bill.dueDate)}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        AppFormatters.formatCurrency(bill.totalAmount),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.error,
                        ),
                      ),
                      StatusBadge(status: bill.status),
                    ],
                  ),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => TreasurerBillBreakdownScreen(
                          repository: widget.repository,
                          membership: widget.membership,
                          bill: bill,
                        ),
                      ),
                    );
                  },
                ),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: () => Navigator.of(sheetCtx).pop(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.blue,
                  foregroundColor: Colors.white,
                ),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: const Text(
          'Pending Dues & Defaulters',
          style: TextStyle(
            color: AppColors.navy,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          TreasurerSwitchDashboardButton(membership: widget.membership),
          IconButton(
            tooltip: 'Refresh dues',
            icon: const Icon(Icons.refresh, color: AppColors.navy),
            onPressed: _refresh,
          ),
        ],
      ),
      body: FutureBuilder<_PendingDuesPayload>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const FinanceLoadingState(label: 'Loading pending dues…');
          }
          if (snapshot.hasError && !snapshot.hasData) {
            return FinanceErrorState(
              error: snapshot.error!,
              onRetry: _refresh,
            );
          }

          final data = snapshot.data!;
          final flatById = {for (final flat in data.flats) flat.id: flat};
          final grouped = _groupUnpaidUnits(data.bills, flatById);
          final wings =
              grouped
                  .where((u) => !u.isShop && u.wing != null && u.wing!.isNotEmpty)
                  .map((u) => u.wing!)
                  .toSet()
                  .toList()
                ..sort();
          final shopCount = grouped.where((u) => u.isShop).length;

          final validSelection =
              _selectedFilter == 'All' ||
              (_selectedFilter == 'Shops' && shopCount > 0) ||
              wings.contains(_selectedFilter);
          final activeFilter = validSelection ? _selectedFilter : 'All';

          final filtered = grouped.where((u) {
            if (activeFilter == 'All') return true;
            if (activeFilter == 'Shops') return u.isShop;
            return !u.isShop && u.wing == activeFilter;
          }).toList(growable: false);

          final totalOutstanding = filtered.fold<double>(
            0,
            (sum, u) => sum + u.totalDue,
          );
          final overdueUnitsCount = filtered.where((u) => u.hasOverdue).length;

          return Column(
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                color: AppColors.surface,
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: MetricCard(
                            title: 'Total Overdue Exposure',
                            value: AppFormatters.formatCurrency(
                              totalOutstanding,
                            ),
                            subtitle:
                                '${filtered.length} Units with dues · $overdueUnitsCount overdue',
                            icon: Icons.warning_amber_rounded,
                            iconColor: AppColors.error,
                            iconBgColor: const Color(0xFFFFEBEE),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          const Text(
                            'Filter: ',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text('All (${grouped.length})'),
                              selected: activeFilter == 'All',
                              onSelected: (_) =>
                                  setState(() => _selectedFilter = 'All'),
                              selectedColor: AppColors.navy,
                              labelStyle: TextStyle(
                                color: activeFilter == 'All'
                                    ? Colors.white
                                    : AppColors.textPrimary,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          for (final wing in wings)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(
                                  'Wing $wing (${grouped.where((u) => !u.isShop && u.wing == wing).length})',
                                ),
                                selected: activeFilter == wing,
                                onSelected: (_) =>
                                    setState(() => _selectedFilter = wing),
                                selectedColor: AppColors.navy,
                                labelStyle: TextStyle(
                                  color: activeFilter == wing
                                      ? Colors.white
                                      : AppColors.textPrimary,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          if (shopCount > 0)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text('Shops ($shopCount)'),
                                selected: activeFilter == 'Shops',
                                onSelected: (_) =>
                                    setState(() => _selectedFilter = 'Shops'),
                                selectedColor: AppColors.navy,
                                labelStyle: TextStyle(
                                  color: activeFilter == 'Shops'
                                      ? Colors.white
                                      : AppColors.textPrimary,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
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
                          children: const [
                            SizedBox(height: 80),
                            EmptyStateView(
                              icon: Icons.check_circle_outline,
                              title: 'No Pending Dues!',
                              message:
                                  'All units under this filter have cleared their society maintenance.',
                            ),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _refresh,
                        child: ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(16),
                          itemCount: filtered.length,
                          itemBuilder: (context, index) {
                            final unit = filtered[index];
                            return Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: AppColors.surface,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        width: 48,
                                        height: 48,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFFEBEE),
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        child: Center(
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Text(
                                              unit.shortBadge,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFFC62828),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              unit.title,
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
                                              '${unit.isShop ? 'Commercial' : 'Residential'} · ${unit.bills.length} unpaid ${unit.bills.length == 1 ? 'bill' : 'bills'}',
                                              maxLines: 1,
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
                                      Text(
                                        AppFormatters.formatCurrency(
                                          unit.totalDue,
                                        ),
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.error,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  SizedBox(
                                    width: double.infinity,
                                    child: Wrap(
                                      alignment: WrapAlignment.spaceBetween,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      spacing: 8,
                                      runSpacing: 4,
                                      children: [
                                        StatusBadge(
                                          status: unit.hasOverdue
                                              ? 'overdue'
                                              : 'unpaid',
                                        ),
                                        TextButton.icon(
                                          onPressed: () =>
                                              _openUnitBills(context, unit),
                                          style: TextButton.styleFrom(
                                            visualDensity:
                                                VisualDensity.compact,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                            ),
                                            foregroundColor: AppColors.blue,
                                          ),
                                          icon: const Icon(
                                            Icons.receipt_long_outlined,
                                            size: 14,
                                          ),
                                          label: const Text(
                                            'View Bills',
                                            style: TextStyle(fontSize: 11),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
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
    );
  }

  List<_UnitDueGroup> _groupUnpaidUnits(
    List<FinanceBill> bills,
    Map<String, FinanceFlat> flatById,
  ) {
    final map = <String, _MutableDueGroup>{};
    for (final bill in bills) {
      if (bill.status == 'paid') continue;
      final isShop = bill.isShopBill;
      final key = isShop
          ? 'shop:${bill.shopId ?? bill.shopNumber ?? bill.id}'
          : 'flat:${bill.flatId ?? bill.flatNumber ?? bill.id}';
      final flat = !isShop && bill.flatId != null ? flatById[bill.flatId] : null;
      final wing = !isShop ? (bill.wing ?? flat?.wing) : null;
      final shortBadge = isShop
          ? (bill.shopNumber ?? 'Shop')
          : (() {
              final numLabel = bill.flatNumber ?? flat?.flatNumber ?? 'Flat';
              if (wing != null &&
                  wing.isNotEmpty &&
                  !numLabel.startsWith('$wing-')) {
                return '$wing-$numLabel';
              }
              return numLabel;
            })();
      final group = map.putIfAbsent(
        key,
        () => _MutableDueGroup(
          title: bill.unitDisplayLabel,
          shortBadge: shortBadge,
          wing: wing,
          isShop: isShop,
        ),
      );
      group.bills.add(bill);
      group.totalDue += bill.totalAmount;
      if (bill.status == 'overdue') {
        group.hasOverdue = true;
      }
    }

    final result = map.values
        .map(
          (g) => _UnitDueGroup(
            title: g.title,
            shortBadge: g.shortBadge,
            wing: g.wing,
            isShop: g.isShop,
            totalDue: g.totalDue,
            hasOverdue: g.hasOverdue,
            bills: g.bills.toList(growable: false),
          ),
        )
        .toList(growable: false);
    result.sort((a, b) => b.totalDue.compareTo(a.totalDue));
    return result;
  }
}

class _PendingDuesPayload {
  const _PendingDuesPayload({required this.bills, required this.flats});

  final List<FinanceBill> bills;
  final List<FinanceFlat> flats;
}

class _MutableDueGroup {
  _MutableDueGroup({
    required this.title,
    required this.shortBadge,
    required this.wing,
    required this.isShop,
  });

  final String title;
  final String shortBadge;
  final String? wing;
  final bool isShop;
  double totalDue = 0;
  bool hasOverdue = false;
  final List<FinanceBill> bills = [];
}

class _UnitDueGroup {
  const _UnitDueGroup({
    required this.title,
    required this.shortBadge,
    required this.wing,
    required this.isShop,
    required this.totalDue,
    required this.hasOverdue,
    required this.bills,
  });

  final String title;
  final String shortBadge;
  final String? wing;
  final bool isShop;
  final double totalDue;
  final bool hasOverdue;
  final List<FinanceBill> bills;
}
