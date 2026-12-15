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

enum _SecretaryUnitsKind { flats, shops }

class SecretaryUnitsDirectoryScreen extends StatefulWidget {
  const SecretaryUnitsDirectoryScreen({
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
  State<SecretaryUnitsDirectoryScreen> createState() =>
      _SecretaryUnitsDirectoryScreenState();
}

class _SecretaryUnitsDirectoryScreenState
    extends State<SecretaryUnitsDirectoryScreen> {
  _SecretaryUnitsKind _kind = _SecretaryUnitsKind.flats;
  String _selectedWing = 'All';
  String _selectedStatus = 'All';
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  late Future<_FlatsPayload> _flatsFuture;
  Future<_ShopsPayload>? _shopsFuture;

  @override
  void initState() {
    super.initState();
    _flatsFuture = _loadFlats();
  }

  @override
  void didUpdateWidget(covariant SecretaryUnitsDirectoryScreen oldWidget) {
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

  Future<_FlatsPayload> _loadFlats() async {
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
    ]);
    return _FlatsPayload(
      flats: results[0] as List<FinanceFlat>,
      config: results[1] as MaintenanceConfig,
      bills: (results[2] as FinancePage<FinanceBill>).items,
    );
  }

  Future<_ShopsPayload> _loadShops() async {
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
    ]);
    return _ShopsPayload(
      shops: results[0] as List<FinanceShop>,
      config: results[1] as ShopMaintenanceConfig,
      bills: (results[2] as FinancePage<FinanceBill>).items,
    );
  }

  void _selectKind(_SecretaryUnitsKind kind) {
    setState(() {
      _kind = kind;
      if (kind == _SecretaryUnitsKind.shops && _shopsFuture == null) {
        _shopsFuture = _loadShops();
      }
    });
  }

  Future<void> _refreshCurrent() async {
    if (_kind == _SecretaryUnitsKind.flats) {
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
      builder: (_) => _SecretaryShopEditorDialog(shop: existing),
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

  void _showFlatDetailsReadOnly(
    BuildContext context, {
    required FinanceFlat flat,
    required MaintenanceConfig config,
    required List<FinanceBill> bills,
    required String status,
    required double dueAmount,
  }) {
    final flatTitle = flat.flatNumber.startsWith('${flat.wing}-')
        ? flat.flatNumber
        : '${flat.wing}-${flat.flatNumber}';
    final maintenance = maintenanceAmountForFlat(flat, config);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (bottomCtx) {
        return Container(
          decoration: const BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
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
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: AppColors.navy,
                            ),
                          ),
                          if (flat.flatType != null)
                            Text(
                              flat.flatType!,
                              style: const TextStyle(
                                fontSize: 13,
                                color: AppColors.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (bills.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      StatusBadge(status: status, isLarge: true),
                    ],
                  ],
                ),
                const SizedBox(height: 16),
                const Divider(color: AppColors.border),
                const SizedBox(height: 12),
                if (flat.flatType != null || flat.areaSqFt != null)
                  _DetailSheetRow(
                    label: 'Apartment Configuration',
                    value: [
                      if (flat.flatType != null) flat.flatType!,
                      if (flat.areaSqFt != null)
                        '${flat.areaSqFt!.toStringAsFixed(0)} sq.ft',
                    ].join(' · '),
                  ),
                _DetailSheetRow(
                  label: 'Wing & Floor',
                  value: flat.floor != null
                      ? 'Wing ${flat.wing}, Floor ${flat.floor}'
                      : 'Wing ${flat.wing}',
                ),
                _DetailSheetRow(
                  label: 'Parking Allotted',
                  value: flat.hasParking
                      ? 'Yes · ${flat.parkingNumber}'
                      : 'No',
                ),
                if (maintenance != null)
                  _DetailSheetRow(
                    label: 'Monthly Maintenance',
                    value: AppFormatters.formatCurrency(maintenance),
                  ),
                if (flat.hasParking)
                  _DetailSheetRow(
                    label: 'Monthly Parking Maintenance',
                    value: AppFormatters.formatCurrency(config.parkingPerSlot),
                  ),
                const SizedBox(height: 8),
                const Divider(color: AppColors.border),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Text(
                        'Outstanding Balance',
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
                          AppFormatters.formatCurrency(dueAmount),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: dueAmount > 0
                                ? AppColors.error
                                : AppColors.success,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (bills.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  const Text(
                    'Issued Bills (Read-Only)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (final bill in bills.take(4))
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '${bill.billingPeriod} · ${bill.billNumber}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.navy,
                        ),
                      ),
                      subtitle: Text(
                        'Due: ${AppFormatters.formatDate(bill.dueDate)}',
                        style: const TextStyle(fontSize: 11),
                      ),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            AppFormatters.formatCurrency(bill.totalAmount),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.navy,
                            ),
                          ),
                          StatusBadge(status: bill.status),
                        ],
                      ),
                      onTap: () {
                        Navigator.of(bottomCtx).pop();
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
                ],
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.fieldFill,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'Secretary can configure society rates; bill generation and payment verification remain with the Treasurer.',
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () => Navigator.of(bottomCtx).pop(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.blue,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('Close'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showShopDetailsReadOnly(
    BuildContext context, {
    required FinanceShop shop,
    required ShopMaintenanceConfig config,
    required List<FinanceBill> bills,
    required String status,
    required double dueAmount,
  }) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (bottomCtx) {
        return Container(
          decoration: const BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
                          Text(
                            shop.isActive
                                ? 'Active Commercial Unit'
                                : 'Inactive Commercial Unit',
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (bills.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      StatusBadge(status: status, isLarge: true),
                    ],
                  ],
                ),
                const SizedBox(height: 16),
                const Divider(color: AppColors.border),
                const SizedBox(height: 12),
                _DetailSheetRow(label: 'Shop Number', value: shop.shopNumber),
                if (shop.shopName != null && shop.shopName!.isNotEmpty)
                  _DetailSheetRow(label: 'Shop Name', value: shop.shopName!),
                _DetailSheetRow(
                  label: 'Billing Status',
                  value: shop.isActive ? 'Included in commercial billing' : 'Excluded (Inactive)',
                ),
                if (config.fixedMonthlyAmount != null)
                  _DetailSheetRow(
                    label: 'Society Shop Rate',
                    value: AppFormatters.formatCurrency(
                      config.fixedMonthlyAmount!,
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
                        'Outstanding Balance',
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
                          AppFormatters.formatCurrency(dueAmount),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: dueAmount > 0
                                ? AppColors.error
                                : AppColors.success,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (bills.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  const Text(
                    'Commercial Bills (Read-Only)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (final bill in bills.take(4))
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '${bill.billingPeriod} · ${bill.billNumber}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.navy,
                        ),
                      ),
                      subtitle: Text(
                        'Due: ${AppFormatters.formatDate(bill.dueDate)}',
                        style: const TextStyle(fontSize: 11),
                      ),
                      trailing: Text(
                        AppFormatters.formatCurrency(bill.totalAmount),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                      onTap: () {
                        Navigator.of(bottomCtx).pop();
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
                ],
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () => Navigator.of(bottomCtx).pop(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.blue,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('Close'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: Text(
          _kind == _SecretaryUnitsKind.flats
              ? 'Flat-Wise Payment Status'
              : 'Commercial Shops Directory',
          style: const TextStyle(
            color: AppColors.navy,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          if (_kind == _SecretaryUnitsKind.shops)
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
              child: SegmentedButton<_SecretaryUnitsKind>(
                segments: const [
                  ButtonSegment(
                    value: _SecretaryUnitsKind.flats,
                    icon: Icon(Icons.apartment_outlined),
                    label: Text('Flats'),
                  ),
                  ButtonSegment(
                    value: _SecretaryUnitsKind.shops,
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
            child: _kind == _SecretaryUnitsKind.flats
                ? _buildFlatsView()
                : _buildShopsView(),
          ),
        ],
      ),
    );
  }

  Widget _buildFlatsView() {
    return FutureBuilder<_FlatsPayload>(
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
        final wings = flats.map((f) => f.wing).toSet().toList()..sort();

        String flatStatus(FinanceFlat flat) {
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

        final effectiveWing =
            _selectedWing == 'All' || wings.contains(_selectedWing)
            ? _selectedWing
            : 'All';

        final filtered = flats.where((flat) {
          if (effectiveWing != 'All' && flat.wing != effectiveWing) {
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
                              selected: effectiveWing == 'All',
                              onSelected: (_) =>
                                  setState(() => _selectedWing = 'All'),
                              selectedColor: AppColors.navy,
                              labelStyle: TextStyle(
                                color: effectiveWing == 'All'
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
                                selected: effectiveWing == wing,
                                onSelected: (_) =>
                                    setState(() => _selectedWing = wing),
                                selectedColor: AppColors.navy,
                                labelStyle: TextStyle(
                                  color: effectiveWing == wing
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
                        _StatusChip(
                          label: 'All',
                          isSelected: _selectedStatus == 'All',
                          onSelect: () =>
                              setState(() => _selectedStatus = 'All'),
                        ),
                        _StatusChip(
                          label: 'Paid',
                          isSelected: _selectedStatus == 'paid',
                          onSelect: () =>
                              setState(() => _selectedStatus = 'paid'),
                        ),
                        _StatusChip(
                          label: 'Pending Dues',
                          isSelected: _selectedStatus == 'unpaid',
                          onSelect: () =>
                              setState(() => _selectedStatus = 'unpaid'),
                        ),
                        _StatusChip(
                          label: 'Overdue',
                          isSelected: _selectedStatus == 'overdue',
                          onSelect: () =>
                              setState(() => _selectedStatus = 'overdue'),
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
                                : 'No Flats Found',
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
                          final flatBills = data.bills
                              .where((b) => b.flatId == flat.id)
                              .toList(growable: false);
                          final status = flatStatus(flat);
                          final due = flatDue(flat);
                          final unitTitle =
                              flat.flatNumber.startsWith('${flat.wing}-')
                              ? flat.flatNumber
                              : '${flat.wing}-${flat.flatNumber}';
                          final rate = maintenanceAmountForFlat(
                            flat,
                            data.config,
                          );
                          final specs = [
                            if (flat.flatType != null) flat.flatType!,
                            if (flat.areaSqFt != null)
                              '${flat.areaSqFt!.toStringAsFixed(0)} sq.ft',
                            flat.hasParking
                                ? 'Parking ${flat.parkingNumber}'
                                : 'No parking',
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
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => _showFlatDetailsReadOnly(
                                  context,
                                  flat: flat,
                                  config: data.config,
                                  bills: flatBills,
                                  status: status,
                                  dueAmount: due,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 48,
                                        height: 48,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.fieldFill,
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        child: Center(
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Text(
                                              unitTitle,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: AppColors.navy,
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
                                              'Flat $unitTitle',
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
                                              specs,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 11,
                                                color: AppColors.textSecondary,
                                              ),
                                            ),
                                            if (rate != null)
                                              Text(
                                                'Rate: ${AppFormatters.formatCurrency(rate)}/mo',
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  color:
                                                      AppColors.textSecondary,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          if (flatBills.isNotEmpty)
                                            StatusBadge(status: status),
                                          const SizedBox(height: 4),
                                          Text(
                                            flatBills.isEmpty
                                                ? 'No bills'
                                                : due > 0
                                                ? AppFormatters.formatCurrency(
                                                    due,
                                                  )
                                                : 'Clear',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: flatBills.isEmpty
                                                  ? AppColors.textSecondary
                                                  : due > 0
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
                        },
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildShopsView() {
    return FutureBuilder<_ShopsPayload>(
      future: _shopsFuture ??= _loadShops(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const FinanceLoadingState(label: 'Loading commercial shops…');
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
        final filteredShops = data.shops.where((shop) {
          if (_searchQuery.isEmpty) return true;
          final q = _searchQuery.toLowerCase();
          return shop.shopNumber.toLowerCase().contains(q) ||
              (shop.shopName ?? '').toLowerCase().contains(q);
        }).toList(growable: false);

        return Column(
          children: [
            Container(
              color: AppColors.surface,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _searchController,
                    onChanged: (val) =>
                        setState(() => _searchQuery = val.trim()),
                    decoration: InputDecoration(
                      hintText: 'Search by shop number or name...',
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
                  FilledButton.icon(
                    onPressed: () => _createOrEditShop(),
                    icon: const Icon(Icons.add_business_outlined),
                    label: const Text('Add commercial shop'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: filteredShops.isEmpty
                  ? RefreshIndicator(
                      onRefresh: _refreshCurrent,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: const [
                          SizedBox(height: 80),
                          EmptyStateView(
                            icon: Icons.storefront_outlined,
                            title: 'No Commercial Shops Found',
                            message:
                                'Add commercial shops to track commercial billing and dues.',
                          ),
                        ],
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _refreshCurrent,
                      child: ListView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.all(16),
                        itemCount: filteredShops.length,
                        itemBuilder: (context, index) {
                          final shop = filteredShops[index];
                          final shopBills = data.bills
                              .where((b) => b.shopId == shop.id)
                              .toList(growable: false);
                          final status = shopBills.isEmpty
                              ? 'unbilled'
                              : shopBills.any((b) => b.status == 'overdue')
                              ? 'overdue'
                              : shopBills.any((b) => b.status == 'unpaid')
                              ? 'unpaid'
                              : 'paid';
                          final due = shopBills
                              .where((b) => b.status != 'paid')
                              .fold<double>(0, (sum, b) => sum + b.totalAmount);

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
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => _showShopDetailsReadOnly(
                                  context,
                                  shop: shop,
                                  config: data.config,
                                  bills: shopBills,
                                  status: status,
                                  dueAmount: due,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Container(
                                            width: 48,
                                            height: 48,
                                            decoration: BoxDecoration(
                                              color: AppColors.blueSoft,
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                            child: const Icon(
                                              Icons.storefront_outlined,
                                              color: AppColors.navy,
                                              size: 22,
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  shop.displayLabel,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w700,
                                                    color: AppColors.navy,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  shop.isActive &&
                                                          data.config
                                                                  .fixedMonthlyAmount !=
                                                              null
                                                      ? 'Fixed rate: ${AppFormatters.formatCurrency(data.config.fixedMonthlyAmount!)}/mo'
                                                      : shop.isActive
                                                      ? 'Active commercial shop'
                                                      : 'Inactive · Excluded from billing',
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                    color:
                                                        AppColors.textSecondary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: shop.isActive
                                                  ? AppColors.successSoft
                                                  : AppColors.border,
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              shop.isActive
                                                  ? 'Active'
                                                  : 'Inactive',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: shop.isActive
                                                    ? AppColors.success
                                                    : AppColors.textSecondary,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      SizedBox(
                                        width: double.infinity,
                                        child: Wrap(
                                          alignment:
                                              WrapAlignment.spaceBetween,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          spacing: 8,
                                          runSpacing: 4,
                                          children: [
                                            if (shopBills.isNotEmpty)
                                              StatusBadge(status: status)
                                            else
                                              const Text(
                                                'No bills issued yet',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color:
                                                      AppColors.textSecondary,
                                                ),
                                              ),
                                            TextButton.icon(
                                              onPressed: () =>
                                                  _createOrEditShop(shop),
                                              icon: const Icon(
                                                Icons.edit_outlined,
                                                size: 16,
                                              ),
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
                        },
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _FlatsPayload {
  const _FlatsPayload({
    required this.flats,
    required this.config,
    required this.bills,
  });

  final List<FinanceFlat> flats;
  final MaintenanceConfig config;
  final List<FinanceBill> bills;
}

class _ShopsPayload {
  const _ShopsPayload({
    required this.shops,
    required this.config,
    required this.bills,
  });

  final List<FinanceShop> shops;
  final ShopMaintenanceConfig config;
  final List<FinanceBill> bills;
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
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

class _DetailSheetRow extends StatelessWidget {
  const _DetailSheetRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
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
}

class _SecretaryShopEditorDialog extends StatefulWidget {
  const _SecretaryShopEditorDialog({this.shop});

  final FinanceShop? shop;

  @override
  State<_SecretaryShopEditorDialog> createState() =>
      _SecretaryShopEditorDialogState();
}

class _SecretaryShopEditorDialogState
    extends State<_SecretaryShopEditorDialog> {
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
  Widget build(BuildContext context) {
    return AlertDialog(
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
              title: const Text('Active shop'),
              subtitle: const Text(
                'Active shops are included in commercial shop billing.',
              ),
              value: _isActive,
              onChanged: (value) => setState(() => _isActive = value),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.of(context).pop({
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
}
