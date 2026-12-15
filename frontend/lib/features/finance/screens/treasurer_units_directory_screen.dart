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
import 'treasurer_bill_management_screen.dart';
import 'treasurer_common.dart';

enum _UnitsKind { flats, shops }

class TreasurerUnitsDirectoryScreen extends StatefulWidget {
  const TreasurerUnitsDirectoryScreen({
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
  State<TreasurerUnitsDirectoryScreen> createState() =>
      _TreasurerUnitsDirectoryScreenState();
}

class _TreasurerUnitsDirectoryScreenState
    extends State<TreasurerUnitsDirectoryScreen> {
  _UnitsKind _kind = _UnitsKind.flats;
  String _selectedWing = 'All';
  String _selectedStatus = 'All';
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  late Future<_FlatsDirectoryPayload> _flatsFuture;
  Future<_ShopsDirectoryPayload>? _shopsFuture;

  @override
  void initState() {
    super.initState();
    _flatsFuture = _loadFlats();
  }

  @override
  void didUpdateWidget(covariant TreasurerUnitsDirectoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshVersion != oldWidget.refreshVersion) {
      _flatsFuture = _loadFlats();
      if (_shopsFuture != null) {
        _shopsFuture = _loadShops();
      }
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<_FlatsDirectoryPayload> _loadFlats() async {
    final results = await Future.wait<Object>([
      widget.repository.listFlats(
        widget.membership.societyId,
        role: widget.membership.role,
      ),
      widget.repository.getMaintenanceConfig(
        widget.membership.societyId,
        role: widget.membership.role,
      ),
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
    return _FlatsDirectoryPayload(
      flats: results[0] as List<FinanceFlat>,
      config: results[1] as MaintenanceConfig,
      bills: (results[2] as FinancePage<FinanceBill>).items,
      pendingPayments: (results[3] as FinancePage<FinancePayment>).items,
    );
  }

  Future<_ShopsDirectoryPayload> _loadShops() async {
    final results = await Future.wait<Object>([
      widget.repository.listShops(
        widget.membership.societyId,
        role: widget.membership.role,
      ),
      widget.repository.getShopMaintenanceConfig(
        widget.membership.societyId,
        role: widget.membership.role,
      ),
      widget.repository.listBills(
        widget.membership.societyId,
        role: widget.membership.role,
        unitType: 'shop',
      ),
      widget.repository.listPayments(
        widget.membership.societyId,
        role: widget.membership.role,
        unitType: 'shop',
        status: 'pending_verification',
      ),
    ]);
    return _ShopsDirectoryPayload(
      shops: results[0] as List<FinanceShop>,
      config: results[1] as ShopMaintenanceConfig,
      bills: (results[2] as FinancePage<FinanceBill>).items,
      pendingPayments: (results[3] as FinancePage<FinancePayment>).items,
    );
  }

  void _selectKind(_UnitsKind kind) {
    setState(() {
      _kind = kind;
      if (kind == _UnitsKind.shops && _shopsFuture == null) {
        _shopsFuture = _loadShops();
      }
    });
  }

  Future<void> _refreshCurrent() async {
    if (_kind == _UnitsKind.flats) {
      final f = _loadFlats();
      setState(() {
        _flatsFuture = f;
      });
      await f;
    } else {
      final f = _loadShops();
      setState(() {
        _shopsFuture = f;
      });
      await f;
    }
  }

  Future<void> _createOrEditShop([FinanceShop? existing]) async {
    final payload = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _TreasurerShopEditorDialog(shop: existing),
    );
    if (payload == null || !mounted) return;
    try {
      if (existing == null) {
        await widget.repository.createShop(
          widget.membership.societyId,
          payload,
          role: widget.membership.role,
        );
      } else {
        await widget.repository.updateShop(
          widget.membership.societyId,
          existing.id,
          payload,
          role: widget.membership.role,
        );
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(existing == null ? 'Shop added.' : 'Shop updated.'),
        ),
      );
      widget.onChanged();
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
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: Text(
          _kind == _UnitsKind.flats
              ? 'All Flats Directory'
              : 'Commercial Shops Directory',
          style: const TextStyle(
            color: AppColors.navy,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          if (_kind == _UnitsKind.shops)
            IconButton(
              tooltip: 'Add commercial shop',
              icon: const Icon(
                Icons.add_business_outlined,
                color: AppColors.navy,
              ),
              onPressed: () => _createOrEditShop(),
            ),
          TreasurerSwitchDashboardButton(membership: widget.membership),
          IconButton(
            tooltip: 'Refresh units',
            icon: const Icon(Icons.refresh, color: AppColors.navy),
            onPressed: _refreshCurrent,
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            color: AppColors.surface,
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<_UnitsKind>(
                segments: const [
                  ButtonSegment(
                    value: _UnitsKind.flats,
                    icon: Icon(Icons.apartment_outlined),
                    label: Text('Flats'),
                  ),
                  ButtonSegment(
                    value: _UnitsKind.shops,
                    icon: Icon(Icons.storefront_outlined),
                    label: Text('Shops'),
                  ),
                ],
                selected: {_kind},
                onSelectionChanged: (sel) => _selectKind(sel.first),
              ),
            ),
          ),
          Expanded(
            child: _kind == _UnitsKind.flats
                ? _buildFlatsTab()
                : _buildShopsTab(),
          ),
        ],
      ),
    );
  }

  Widget _buildFlatsTab() {
    return FutureBuilder<_FlatsDirectoryPayload>(
      future: _flatsFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const FinanceLoadingState(label: 'Loading flat directory…');
        }
        if (snapshot.hasError && !snapshot.hasData) {
          return FinanceErrorState(
            error: snapshot.error!,
            onRetry: () => setState(() {
              _flatsFuture = _loadFlats();
            }),
          );
        }
        final data = snapshot.data!;
        final flats = data.flats;
        final pendingFlatIds = data.pendingPayments
            .map((p) => p.flatId)
            .whereType<String>()
            .toSet();
        final wings = flats.map((f) => f.wing).toSet().toList()..sort();

        String flatStatus(FinanceFlat flat) {
          if (pendingFlatIds.contains(flat.id)) {
            return 'pending_verification';
          }
          final flatBills = data.bills
              .where((b) => b.flatId == flat.id)
              .toList(growable: false);
          if (flatBills.isEmpty) return 'unbilled';
          if (flatBills.any((b) => b.status == 'overdue')) return 'overdue';
          if (flatBills.any((b) => b.status == 'unpaid')) return 'unpaid';
          return 'paid';
        }

        double flatDue(FinanceFlat flat) => data.bills
            .where((b) => b.flatId == flat.id && b.status != 'paid')
            .fold<double>(0, (sum, b) => sum + b.totalAmount);

        final effectiveSelectedWing =
            _selectedWing == 'All' || wings.contains(_selectedWing)
            ? _selectedWing
            : 'All';

        final filtered = flats.where((flat) {
          if (effectiveSelectedWing != 'All' &&
              flat.wing != effectiveSelectedWing) {
            return false;
          }
          final status = flatStatus(flat);
          if (_selectedStatus != 'All') {
            if (_selectedStatus == 'unpaid') {
              if (status != 'unpaid' && status != 'overdue') return false;
            } else if (status != _selectedStatus) {
              return false;
            }
          }
          if (_searchQuery.isNotEmpty) {
            final q = _searchQuery.toLowerCase();
            final full = '${flat.wing}-${flat.flatNumber}'.toLowerCase();
            final numOnly = flat.flatNumber.toLowerCase();
            final type = (flat.flatType ?? '').toLowerCase();
            if (!full.contains(q) &&
                !numOnly.contains(q) &&
                !type.contains(q)) {
              return false;
            }
          }
          return true;
        }).toList(growable: false);

        return Column(
          children: [
            Container(
              color: AppColors.surface,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Column(
                children: [
                  TextField(
                    controller: _searchController,
                    onChanged: (val) =>
                        setState(() => _searchQuery = val.trim()),
                    decoration: InputDecoration(
                      hintText: 'Search by flat (e.g. A-101) or BHK type...',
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
                  if (wings.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          const Text(
                            'Wing: ',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text('All (${flats.length})'),
                              selected: effectiveSelectedWing == 'All',
                              onSelected: (_) =>
                                  setState(() => _selectedWing = 'All'),
                              selectedColor: AppColors.navy,
                              labelStyle: TextStyle(
                                color: effectiveSelectedWing == 'All'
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
                                  'Wing $wing (${flats.where((f) => f.wing == wing).length})',
                                ),
                                selected: effectiveSelectedWing == wing,
                                onSelected: (_) =>
                                    setState(() => _selectedWing = wing),
                                selectedColor: AppColors.navy,
                                labelStyle: TextStyle(
                                  color: effectiveSelectedWing == wing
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
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        const Text(
                          'Status: ',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        _StatusFilterChip(
                          label: 'All',
                          isSelected: _selectedStatus == 'All',
                          onSelect: () =>
                              setState(() => _selectedStatus = 'All'),
                        ),
                        _StatusFilterChip(
                          label: 'Paid',
                          isSelected: _selectedStatus == 'paid',
                          onSelect: () =>
                              setState(() => _selectedStatus = 'paid'),
                        ),
                        _StatusFilterChip(
                          label: 'Pending Dues',
                          isSelected: _selectedStatus == 'unpaid',
                          onSelect: () =>
                              setState(() => _selectedStatus = 'unpaid'),
                        ),
                        _StatusFilterChip(
                          label: 'Verification Pending',
                          isSelected: _selectedStatus == 'pending_verification',
                          onSelect: () => setState(
                            () => _selectedStatus = 'pending_verification',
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
                      onRefresh: _refreshCurrent,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: [
                          const SizedBox(height: 80),
                          EmptyStateView(
                            icon: Icons.apartment_outlined,
                            title: flats.isEmpty
                                ? 'No Flats Found'
                                : 'No Flats Matching Filters',
                            message: flats.isEmpty
                                ? 'No flat records are available in this society.'
                                : 'Try clearing the search query or changing filters.',
                          ),
                        ],
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _refreshCurrent,
                      child: ListView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.all(16),
                        itemCount: filtered.length,
                        itemBuilder: (context, index) {
                          final flat = filtered[index];
                          final status = flatStatus(flat);
                          final due = flatDue(flat);
                          final maintenance = maintenanceAmountForFlat(
                            flat,
                            data.config,
                          );
                          return _TreasurerFlatCard(
                            flat: flat,
                            status: status,
                            dueAmount: due,
                            hasBills: data.bills.any((b) => b.flatId == flat.id),
                            monthlyMaintenancePreview: maintenance,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => TreasurerFlatDetailsScreen(
                                  repository: widget.repository,
                                  membership: widget.membership,
                                  flat: flat,
                                  config: data.config,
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
    );
  }

  Widget _buildShopsTab() {
    return FutureBuilder<_ShopsDirectoryPayload>(
      future: _shopsFuture ??= _loadShops(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const FinanceLoadingState(label: 'Loading shop directory…');
        }
        if (snapshot.hasError && !snapshot.hasData) {
          return FinanceErrorState(
            error: snapshot.error!,
            onRetry: () => setState(() {
              _shopsFuture = _loadShops();
            }),
          );
        }
        final data = snapshot.data!;
        final shops = data.shops;
        final pendingShopIds = data.pendingPayments
            .map((p) => p.shopId)
            .whereType<String>()
            .toSet();

        return RefreshIndicator(
          onRefresh: _refreshCurrent,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              FilledButton.icon(
                onPressed: () => _createOrEditShop(),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.blue,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.add_business_outlined),
                label: const Text('Add commercial shop'),
              ),
              const SizedBox(height: 12),
              if (shops.isEmpty)
                const EmptyStateView(
                  icon: Icons.storefront_outlined,
                  title: 'No Commercial Shops Found',
                  message:
                      'Add shops in this society to manage fixed monthly commercial billing.',
                )
              else
                for (final shop in shops)
                  _TreasurerShopCard(
                    shop: shop,
                    config: data.config,
                    pendingVerification: pendingShopIds.contains(shop.id),
                    bills: data.bills
                        .where((b) => b.shopId == shop.id)
                        .toList(growable: false),
                    onEdit: () => _createOrEditShop(shop),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => TreasurerShopDetailsScreen(
                          repository: widget.repository,
                          membership: widget.membership,
                          shop: shop,
                          config: data.config,
                          onUpdated: () {
                            setState(() {
                              _shopsFuture = _loadShops();
                            });
                            widget.onChanged();
                          },
                        ),
                      ),
                    ),
                  ),
            ],
          ),
        );
      },
    );
  }
}

class _FlatsDirectoryPayload {
  const _FlatsDirectoryPayload({
    required this.flats,
    required this.config,
    required this.bills,
    required this.pendingPayments,
  });

  final List<FinanceFlat> flats;
  final MaintenanceConfig config;
  final List<FinanceBill> bills;
  final List<FinancePayment> pendingPayments;
}

class _ShopsDirectoryPayload {
  const _ShopsDirectoryPayload({
    required this.shops,
    required this.config,
    required this.bills,
    required this.pendingPayments,
  });

  final List<FinanceShop> shops;
  final ShopMaintenanceConfig config;
  final List<FinanceBill> bills;
  final List<FinancePayment> pendingPayments;
}

class _StatusFilterChip extends StatelessWidget {
  const _StatusFilterChip({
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
      child: FilterChip(
        label: Text(label),
        selected: isSelected,
        onSelected: (_) => onSelect(),
        selectedColor: AppColors.blueSoft,
        checkmarkColor: AppColors.navy,
        labelStyle: TextStyle(
          color: isSelected ? AppColors.navy : AppColors.textSecondary,
          fontSize: 11,
          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
    );
  }
}

class _TreasurerFlatCard extends StatelessWidget {
  const _TreasurerFlatCard({
    required this.flat,
    required this.status,
    required this.dueAmount,
    required this.hasBills,
    required this.monthlyMaintenancePreview,
    required this.onTap,
  });

  final FinanceFlat flat;
  final String status;
  final double dueAmount;
  final bool hasBills;
  final double? monthlyMaintenancePreview;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final unitTitle = flat.flatNumber.startsWith('${flat.wing}-')
        ? flat.flatNumber
        : '${flat.wing}-${flat.flatNumber}';
    final specs = [
      if (flat.flatType != null) flat.flatType!,
      if (flat.floor != null) 'Floor ${flat.floor}',
      flat.hasParking ? 'Parking ${flat.parkingNumber}' : 'No parking',
    ].join(' · ');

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
                  width: 52,
                  height: 52,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    color: AppColors.blueSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        unitTitle,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Flat $unitTitle',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        specs,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      if (monthlyMaintenancePreview != null)
                        Text(
                          'Rate: ${AppFormatters.formatCurrency(monthlyMaintenancePreview!)}/mo',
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
                    if (hasBills) StatusBadge(status: status),
                    const SizedBox(height: 4),
                    Text(
                      !hasBills
                          ? 'No bills'
                          : dueAmount > 0
                          ? 'Due: ${AppFormatters.formatCurrency(dueAmount)}'
                          : 'Clear',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: !hasBills
                            ? AppColors.textSecondary
                            : dueAmount > 0
                            ? AppColors.error
                            : AppColors.success,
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

class _TreasurerShopCard extends StatelessWidget {
  const _TreasurerShopCard({
    required this.shop,
    required this.config,
    required this.pendingVerification,
    required this.bills,
    required this.onEdit,
    required this.onTap,
  });

  final FinanceShop shop;
  final ShopMaintenanceConfig config;
  final bool pendingVerification;
  final List<FinanceBill> bills;
  final VoidCallback onEdit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final due = bills
        .where((b) => b.status != 'paid')
        .fold<double>(0, (sum, b) => sum + b.totalAmount);
    final status = pendingVerification
        ? 'pending_verification'
        : bills.any((b) => b.status == 'overdue')
        ? 'overdue'
        : bills.any((b) => b.status == 'unpaid')
        ? 'unpaid'
        : 'paid';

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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: AppColors.blueSoft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.storefront_outlined,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            shop.displayLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppColors.navy,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            shop.isActive && config.fixedMonthlyAmount != null
                                ? 'Fixed maintenance: ${AppFormatters.formatCurrency(config.fixedMonthlyAmount!)}/mo'
                                : shop.isActive
                                ? 'Active commercial shop'
                                : 'Inactive · Excluded from billing',
                            style: const TextStyle(
                              fontSize: 12,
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
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: shop.isActive
                                ? AppColors.successSoft
                                : AppColors.border,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            shop.isActive ? 'Active' : 'Inactive',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: shop.isActive
                                  ? AppColors.success
                                  : AppColors.textSecondary,
                            ),
                          ),
                        ),
                        if (bills.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            due > 0
                                ? 'Due: ${AppFormatters.formatCurrency(due)}'
                                : 'Clear',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: due > 0
                                  ? AppColors.error
                                  : AppColors.success,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      if (bills.isNotEmpty)
                        StatusBadge(status: status)
                      else
                        const Text(
                          'No bills issued yet',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      TextButton.icon(
                        onPressed: onEdit,
                        icon: const Icon(Icons.edit_outlined, size: 16),
                        label: const Text('Edit shop'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TreasurerShopEditorDialog extends StatefulWidget {
  const _TreasurerShopEditorDialog({this.shop});

  final FinanceShop? shop;

  @override
  State<_TreasurerShopEditorDialog> createState() =>
      _TreasurerShopEditorDialogState();
}

class _TreasurerShopEditorDialogState
    extends State<_TreasurerShopEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _shopNumber = TextEditingController(
    text: widget.shop?.shopNumber ?? '',
  );
  late final TextEditingController _shopName = TextEditingController(
    text: widget.shop?.shopName ?? '',
  );
  late bool _isActive = widget.shop?.isActive ?? true;

  @override
  void dispose() {
    _shopNumber.dispose();
    _shopName.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.shop == null ? 'Add commercial shop' : 'Edit shop'),
    content: Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            controller: _shopNumber,
            decoration: const InputDecoration(labelText: 'Shop number *'),
            validator: (value) {
              if ((value ?? '').trim().isEmpty) {
                return 'Shop number is required';
              }
              return null;
            },
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _shopName,
            decoration: const InputDecoration(labelText: 'Shop name *'),
            validator: (value) {
              if ((value ?? '').trim().isEmpty) {
                return 'Shop name is required';
              }
              return null;
            },
          ),
          const SizedBox(height: 10),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Active for billing'),
            value: _isActive,
            onChanged: (value) => setState(() => _isActive = value),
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
          Navigator.pop(context, <String, Object?>{
            'shopNumber': _shopNumber.text.trim().toUpperCase(),
            'shopName': _shopName.text.trim(),
            'isActive': _isActive,
          });
        },
        child: Text(widget.shop == null ? 'Add shop' : 'Save'),
      ),
    ],
  );
}

class TreasurerFlatDetailsScreen extends StatefulWidget {
  const TreasurerFlatDetailsScreen({
    super.key,
    required this.repository,
    required this.membership,
    required this.flat,
    required this.config,
  });

  final FinanceRepository repository;
  final SocietyMembership membership;
  final FinanceFlat flat;
  final MaintenanceConfig config;

  @override
  State<TreasurerFlatDetailsScreen> createState() =>
      _TreasurerFlatDetailsScreenState();
}

class _TreasurerFlatDetailsScreenState
    extends State<TreasurerFlatDetailsScreen> {
  late Future<({List<FinanceBill> bills, List<FinancePayment> payments})>
  _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<({List<FinanceBill> bills, List<FinancePayment> payments})> _load() async {
    final results = await Future.wait<Object>([
      widget.repository.listBills(
        widget.membership.societyId,
        role: widget.membership.role,
        flatId: widget.flat.id,
      ),
      widget.repository.listPayments(
        widget.membership.societyId,
        role: widget.membership.role,
        flatId: widget.flat.id,
      ),
    ]);
    return (
      bills: (results[0] as FinancePage<FinanceBill>).items,
      payments: (results[1] as FinancePage<FinancePayment>).items,
    );
  }

  @override
  Widget build(BuildContext context) {
    final flat = widget.flat;
    final flatTitle = flat.flatNumber.startsWith('${flat.wing}-')
        ? flat.flatNumber
        : '${flat.wing}-${flat.flatNumber}';
    final maintenance = maintenanceAmountForFlat(flat, widget.config);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: Text(
          'Flat $flatTitle Details',
          style: const TextStyle(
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
            return const FinanceLoadingState(label: 'Loading flat details…');
          }
          if (snapshot.hasError && !snapshot.hasData) {
            return FinanceErrorState(
              error: snapshot.error!,
              onRetry: () => setState(() {
                _future = _load();
              }),
            );
          }
          final bills = snapshot.data!.bills;
          final payments = snapshot.data!.payments;
          final due = bills
              .where((b) => b.status != 'paid')
              .fold<double>(0, (sum, b) => sum + b.totalAmount);
          final pending = payments.any(
            (p) => p.status == 'pending_verification',
          );
          final overallStatus = pending
              ? 'pending_verification'
              : bills.any((b) => b.status == 'overdue')
              ? 'overdue'
              : bills.any((b) => b.status == 'unpaid')
              ? 'unpaid'
              : 'paid';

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
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Flat $flatTitle',
                                  style: const TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.navy,
                                  ),
                                ),
                                if (flat.flatType != null)
                                  Text(
                                    flat.flatType!,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (bills.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            StatusBadge(status: overallStatus, isLarge: true),
                          ],
                        ],
                      ),
                      const SizedBox(height: 16),
                      const Divider(color: AppColors.border),
                      const SizedBox(height: 12),
                      _UnitInfoItem(
                        label: 'Wing / Floor',
                        value: flat.floor != null
                            ? 'Wing ${flat.wing}, Floor ${flat.floor}'
                            : 'Wing ${flat.wing}',
                      ),
                      if (flat.flatType != null || flat.areaSqFt != null)
                        _UnitInfoItem(
                          label: 'Apartment Configuration',
                          value: [
                            if (flat.flatType != null) flat.flatType!,
                            if (flat.areaSqFt != null)
                              '${flat.areaSqFt!.toStringAsFixed(0)} sq.ft.',
                          ].join(' · '),
                        ),
                      _UnitInfoItem(
                        label: 'Allotted Parking',
                        value: flat.hasParking
                            ? 'Yes · ${flat.parkingNumber}'
                            : 'No',
                      ),
                      if (maintenance != null)
                        _UnitInfoItem(
                          label: 'Monthly Maintenance',
                          value: AppFormatters.formatCurrency(maintenance),
                        ),
                      if (flat.hasParking)
                        _UnitInfoItem(
                          label: 'Monthly Parking Maintenance',
                          value: AppFormatters.formatCurrency(
                            widget.config.parkingPerSlot,
                          ),
                        ),
                      const SizedBox(height: 8),
                      const Divider(color: AppColors.border),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: Text(
                              'Total Outstanding Dues',
                              style: TextStyle(
                                fontSize: 14,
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
                                AppFormatters.formatCurrency(due),
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: due > 0
                                      ? AppColors.error
                                      : AppColors.success,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Maintenance Bills for this Flat',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
                const SizedBox(height: 10),
                if (bills.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No bills recorded for this flat.'),
                  )
                else
                  for (final bill in bills)
                    _UnitBillRowCard(
                      bill: bill,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => TreasurerBillBreakdownScreen(
                            repository: widget.repository,
                            membership: widget.membership,
                            bill: bill,
                          ),
                        ),
                      ),
                    ),
                const SizedBox(height: 20),
                const Text(
                  'Payments & Transactions',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
                const SizedBox(height: 10),
                if (payments.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No payment records found for this flat.'),
                  )
                else
                  for (final payment in payments)
                    _UnitPaymentRowCard(payment: payment),
              ],
            ),
          );
        },
      ),
    );
  }
}

class TreasurerShopDetailsScreen extends StatefulWidget {
  const TreasurerShopDetailsScreen({
    super.key,
    required this.repository,
    required this.membership,
    required this.shop,
    required this.config,
    required this.onUpdated,
  });

  final FinanceRepository repository;
  final SocietyMembership membership;
  final FinanceShop shop;
  final ShopMaintenanceConfig config;
  final VoidCallback onUpdated;

  @override
  State<TreasurerShopDetailsScreen> createState() =>
      _TreasurerShopDetailsScreenState();
}

class _TreasurerShopDetailsScreenState
    extends State<TreasurerShopDetailsScreen> {
  late Future<({List<FinanceBill> bills, List<FinancePayment> payments})>
  _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<({List<FinanceBill> bills, List<FinancePayment> payments})> _load() async {
    final results = await Future.wait<Object>([
      widget.repository.listBills(
        widget.membership.societyId,
        role: widget.membership.role,
        shopId: widget.shop.id,
      ),
      widget.repository.listPayments(
        widget.membership.societyId,
        role: widget.membership.role,
        shopId: widget.shop.id,
      ),
    ]);
    return (
      bills: (results[0] as FinancePage<FinanceBill>).items,
      payments: (results[1] as FinancePage<FinancePayment>).items,
    );
  }

  @override
  Widget build(BuildContext context) {
    final shop = widget.shop;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: Text(
          'Shop ${shop.shopNumber} Details',
          style: const TextStyle(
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
            return const FinanceLoadingState(label: 'Loading shop details…');
          }
          if (snapshot.hasError && !snapshot.hasData) {
            return FinanceErrorState(
              error: snapshot.error!,
              onRetry: () => setState(() {
                _future = _load();
              }),
            );
          }
          final bills = snapshot.data!.bills;
          final payments = snapshot.data!.payments;
          final due = bills
              .where((b) => b.status != 'paid')
              .fold<double>(0, (sum, b) => sum + b.totalAmount);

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
                                  shop.displayLabel,
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.navy,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  shop.isActive
                                      ? 'Active Commercial Shop'
                                      : 'Inactive Commercial Shop',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          StatusBadge(
                            status: shop.isActive ? 'paid' : 'unpaid',
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const Divider(color: AppColors.border),
                      const SizedBox(height: 12),
                      _UnitInfoItem(
                        label: 'Shop Number',
                        value: shop.shopNumber,
                      ),
                      if (shop.shopName != null && shop.shopName!.isNotEmpty)
                        _UnitInfoItem(
                          label: 'Shop Name',
                          value: shop.shopName!,
                        ),
                      _UnitInfoItem(
                        label: 'Billing Status',
                        value: shop.isActive ? 'Active' : 'Inactive',
                      ),
                      if (widget.config.fixedMonthlyAmount != null)
                        _UnitInfoItem(
                          label: 'Society Shop Rate',
                          value: AppFormatters.formatCurrency(
                            widget.config.fixedMonthlyAmount!,
                          ),
                        ),
                      const SizedBox(height: 8),
                      const Divider(color: AppColors.border),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: Text(
                              'Total Outstanding Dues',
                              style: TextStyle(
                                fontSize: 14,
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
                                AppFormatters.formatCurrency(due),
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: due > 0
                                      ? AppColors.error
                                      : AppColors.success,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Commercial Bills for this Shop',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
                const SizedBox(height: 10),
                if (bills.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No bills recorded for this shop.'),
                  )
                else
                  for (final bill in bills)
                    _UnitBillRowCard(
                      bill: bill,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => TreasurerBillBreakdownScreen(
                            repository: widget.repository,
                            membership: widget.membership,
                            bill: bill,
                          ),
                        ),
                      ),
                    ),
                const SizedBox(height: 20),
                const Text(
                  'Payments & Transactions',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
                const SizedBox(height: 10),
                if (payments.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No payment records found for this shop.'),
                  )
                else
                  for (final payment in payments)
                    _UnitPaymentRowCard(payment: payment),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _UnitInfoItem extends StatelessWidget {
  const _UnitInfoItem({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.navy,
            ),
          ),
        ),
      ],
    ),
  );
}

class _UnitBillRowCard extends StatelessWidget {
  const _UnitBillRowCard({required this.bill, required this.onTap});

  final FinanceBill bill;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AppColors.border),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                bill.billingPeriod,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.navy,
                ),
              ),
              Text(
                'Due: ${AppFormatters.formatDate(bill.dueDate)}',
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        Row(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  AppFormatters.formatCurrency(bill.totalAmount),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
                StatusBadge(status: bill.status),
              ],
            ),
            const SizedBox(width: 8),
            IconButton(
              icon: const Icon(
                Icons.arrow_forward_ios,
                size: 14,
                color: AppColors.navy,
              ),
              onPressed: onTap,
            ),
          ],
        ),
      ],
    ),
  );
}

class _UnitPaymentRowCard extends StatelessWidget {
  const _UnitPaymentRowCard({required this.payment});

  final FinancePayment payment;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AppColors.border),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                treasurerPaymentMethodDisplay(payment),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.navy,
                ),
              ),
              Text(
                'Ref: ${payment.transactionReference ?? 'Online'} · ${AppFormatters.formatDate(payment.createdAt)}',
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
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              AppFormatters.formatCurrency(payment.amount),
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppColors.navy,
              ),
            ),
            StatusBadge(status: payment.status),
          ],
        ),
      ],
    ),
  );
}
