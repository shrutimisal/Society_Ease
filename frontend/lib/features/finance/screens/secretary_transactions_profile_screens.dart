import 'package:flutter/material.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../auth/data/auth_models.dart';
import '../../auth/data/auth_provider.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/status_badge.dart';
import '../data/finance_models.dart';
import '../data/finance_repository.dart';
import 'finance_widgets.dart';
import 'secretary_reports_screens.dart';
import 'treasurer_common.dart';
import 'treasurer_profile_and_ledger_screens.dart';

class SecretaryTransactionsScreen extends StatefulWidget {
  const SecretaryTransactionsScreen({
    super.key,
    required this.repository,
    required this.membership,
  });

  final FinanceRepository repository;
  final SocietyMembership membership;

  @override
  State<SecretaryTransactionsScreen> createState() =>
      _SecretaryTransactionsScreenState();
}

class _SecretaryTransactionsScreenState
    extends State<SecretaryTransactionsScreen> {
  String _searchQuery = '';
  String _selectedChannel = 'all';
  final TextEditingController _searchController = TextEditingController();
  late Future<
    ({List<FinancePayment> payments, List<FinanceReceipt> receipts, int total})
  >
  _future;
  final List<FinancePayment> _extraPayments = [];
  bool _loadingMore = false;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<
    ({List<FinancePayment> payments, List<FinanceReceipt> receipts, int total})
  >
  _load() async {
    final results = await Future.wait<Object>([
      widget.repository.listPayments(
        widget.membership.societyId,
        role: widget.membership.role,
      ),
      widget.repository.listReceipts(
        widget.membership.societyId,
        role: widget.membership.role,
      ),
    ]);
    final paymentsPage = results[0] as FinancePage<FinancePayment>;
    final receiptsPage = results[1] as FinancePage<FinanceReceipt>;
    return (
      payments: paymentsPage.items,
      receipts: receiptsPage.items,
      total: paymentsPage.total,
    );
  }

  Future<void> _refresh() async {
    _extraPayments.clear();
    final next = _load();
    setState(() {
      _future = next;
    });
    await next;
  }

  Future<void> _loadMore(int loadedCount) async {
    if (_loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final page = await widget.repository.listPayments(
        widget.membership.societyId,
        role: widget.membership.role,
        page: loadedCount ~/ 100 + 1,
      );
      if (mounted) setState(() => _extraPayments.addAll(page.items));
    } on ApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) setState(() => _loadingMore = false);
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
          'Society Audit & Transactions',
          style: TextStyle(
            color: AppColors.navy,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh ledger',
            icon: const Icon(Icons.refresh, color: AppColors.navy),
            onPressed: _refresh,
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: AppColors.blueSoft,
            child: const Row(
              children: [
                Icon(Icons.shield_outlined, size: 16, color: AppColors.blue),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Secretary View: Read-only audit log',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData) {
                  return const FinanceLoadingState(
                    label: 'Loading transaction audit log…',
                  );
                }
                if (snapshot.hasError && !snapshot.hasData) {
                  return FinanceErrorState(
                    error: snapshot.error!,
                    onRetry: _refresh,
                  );
                }

                final data = snapshot.data!;
                final allPayments = [...data.payments, ..._extraPayments];
                final receiptsByPayment = <String, FinanceReceipt>{
                  for (final r in data.receipts) r.paymentId: r,
                };

                final filtered = allPayments.where((p) {
                  final isOffline = p.paymentMethod == 'offline';
                  if (_selectedChannel == 'online' && isOffline) return false;
                  if (_selectedChannel == 'offline' && !isOffline) return false;
                  if (_searchQuery.isNotEmpty) {
                    final q = _searchQuery.toLowerCase();
                    final matchUnit = p.unitDisplayLabel.toLowerCase().contains(
                      q,
                    );
                    final matchRef = (p.transactionReference ?? '')
                        .toLowerCase()
                        .contains(q);
                    final matchBill = (p.billNumber ?? '')
                        .toLowerCase()
                        .contains(q);
                    if (!matchUnit && !matchRef && !matchBill) return false;
                  }
                  return true;
                }).toList(growable: false);

                return Column(
                  children: [
                    Container(
                      color: AppColors.surface,
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          TextField(
                            controller: _searchController,
                            onChanged: (val) =>
                                setState(() => _searchQuery = val.trim()),
                            decoration: InputDecoration(
                              hintText:
                                  'Search audit ledger by flat, shop, or reference...',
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
                                _AuditChannelChip(
                                  label: 'All (${allPayments.length})',
                                  isSelected: _selectedChannel == 'all',
                                  onSelect: () =>
                                      setState(() => _selectedChannel = 'all'),
                                ),
                                const SizedBox(width: 8),
                                _AuditChannelChip(
                                  label:
                                      'Online (${allPayments.where((p) => p.paymentMethod != 'offline').length})',
                                  isSelected: _selectedChannel == 'online',
                                  onSelect: () => setState(
                                    () => _selectedChannel = 'online',
                                  ),
                                ),
                                const SizedBox(width: 8),
                                _AuditChannelChip(
                                  label:
                                      'Offline (${allPayments.where((p) => p.paymentMethod == 'offline').length})',
                                  isSelected: _selectedChannel == 'offline',
                                  onSelect: () => setState(
                                    () => _selectedChannel = 'offline',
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
                                    icon: Icons.history_edu,
                                    title: 'No Transactions Found',
                                    message:
                                        'Transactions matching search will appear here.',
                                  ),
                                ],
                              ),
                            )
                          : RefreshIndicator(
                              onRefresh: _refresh,
                              child: ListView.builder(
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding: const EdgeInsets.all(16),
                                itemCount:
                                    filtered.length +
                                    (allPayments.length < data.total ? 1 : 0),
                                itemBuilder: (context, index) {
                                  if (index >= filtered.length) {
                                    return Center(
                                      child: OutlinedButton(
                                        onPressed: _loadingMore
                                            ? null
                                            : () => _loadMore(
                                                allPayments.length,
                                              ),
                                        child: _loadingMore
                                            ? const SizedBox.square(
                                                dimension: 18,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                    ),
                                              )
                                            : const Text('Load more payments'),
                                      ),
                                    );
                                  }
                                  final item = filtered[index];
                                  final receipt = receiptsByPayment[item.id];
                                  return Container(
                                    margin: const EdgeInsets.only(bottom: 10),
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: AppColors.surface,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: AppColors.border,
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                    vertical: 3,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: AppColors.navy,
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                treasurerUnitShortBadge(item),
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
                                                item.billNumber ??
                                                    treasurerPaymentUnitTitle(
                                                      item,
                                                    ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w700,
                                                  color: AppColors.navy,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            StatusBadge(status: item.status),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    '${treasurerPaymentMethodDisplay(item)} · Ref: ${item.transactionReference ?? 'Online'}',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontSize: 12,
                                                      color:
                                                          AppColors.textPrimary,
                                                    ),
                                                  ),
                                                  Text(
                                                    AppFormatters.formatDate(
                                                      item.verificationDate ??
                                                          item.createdAt,
                                                    ),
                                                    style: const TextStyle(
                                                      fontSize: 11,
                                                      color: AppColors
                                                          .textSecondary,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Text(
                                              AppFormatters.formatCurrency(
                                                item.amount,
                                              ),
                                              style: const TextStyle(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w700,
                                                color: AppColors.navy,
                                              ),
                                            ),
                                          ],
                                        ),
                                        if (receipt != null) ...[
                                          const SizedBox(height: 8),
                                          Align(
                                            alignment: Alignment.centerRight,
                                            child: TextButton.icon(
                                              onPressed: () {
                                                Navigator.of(context).push(
                                                  MaterialPageRoute(
                                                    builder: (_) =>
                                                        TreasurerReceiptDetailsScreen(
                                                          repository:
                                                              widget.repository,
                                                          membership:
                                                              widget.membership,
                                                          receipt: receipt,
                                                        ),
                                                  ),
                                                );
                                              },
                                              style: TextButton.styleFrom(
                                                visualDensity:
                                                    VisualDensity.compact,
                                                foregroundColor: AppColors.blue,
                                              ),
                                              icon: const Icon(
                                                Icons.receipt,
                                                size: 14,
                                              ),
                                              label: Text(
                                                'View Receipt (${receipt.receiptNumber})',
                                                style: const TextStyle(
                                                  fontSize: 11,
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
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class SecretaryAuthenticatedProfileScreen extends StatelessWidget {
  const SecretaryAuthenticatedProfileScreen({
    super.key,
    required this.repository,
    required this.membership,
    required this.user,
    required this.onRatesChanged,
    required this.onSignOut,
  });

  final FinanceRepository repository;
  final SocietyMembership membership;
  final AuthUser user;
  final VoidCallback onRatesChanged;
  final VoidCallback onSignOut;

  String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) {
      return parts.first
          .substring(0, parts.first.length >= 2 ? 2 : 1)
          .toUpperCase();
    }
    return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
  }

  Future<void> _pickDashboardRole(BuildContext context) async {
    final auth = AuthProvider.maybeOf(context);
    if (auth == null || membership.dashboardRoles.length <= 1) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Switch Dashboard Role',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.navy,
                ),
              ),
              const SizedBox(height: 12),
              for (final role in membership.dashboardRoles)
                ListTile(
                  leading: Icon(
                    role == membership.role
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    color: AppColors.blue,
                  ),
                  title: Text('${treasurerRoleLabel(role)} dashboard'),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    auth.chooseDashboardRole(role);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final flatLabel = treasurerMembershipFlatLabel(membership);
    final roleBadge = flatLabel.isNotEmpty
        ? 'Secretary · Flat $flatLabel'
        : 'Secretary · Governance & Rate Configuration';
    final assignedRolesLabel = membership.roles
        .map(treasurerRoleLabel)
        .join(', ');

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: const Text(
          'Secretary Profile',
          style: TextStyle(
            color: AppColors.navy,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [TreasurerSwitchDashboardButton(membership: membership)],
      ),
      body: SingleChildScrollView(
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
                  CircleAvatar(
                    radius: 36,
                    backgroundColor: AppColors.blueSoft,
                    child: Text(
                      _initials(user.fullName),
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: AppColors.blue,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    user.fullName,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.blueSoft,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      roleBadge,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.blue,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Divider(color: AppColors.border),
                  const SizedBox(height: 12),
                  _ProfileInfoRow(
                    label: 'Society',
                    value: membership.societyName,
                  ),
                  const _ProfileInfoRow(
                    label: 'Active Role',
                    value: 'Secretary',
                  ),
                  if (membership.roles.length > 1)
                    _ProfileInfoRow(
                      label: 'Assigned Roles',
                      value: assignedRolesLabel,
                    ),
                  if (user.username != null && user.username!.isNotEmpty)
                    _ProfileInfoRow(
                      label: 'Username',
                      value: user.username!,
                    ),
                  if (flatLabel.isNotEmpty)
                    _ProfileInfoRow(label: 'Flat Number', value: flatLabel),
                  if (membership.shops.isNotEmpty)
                    _ProfileInfoRow(
                      label: 'Linked Shops',
                      value: membership.shops
                          .map((s) => s.displayLabel)
                          .join(', '),
                    ),
                  if (user.phone != null && user.phone!.isNotEmpty)
                    _ProfileInfoRow(label: 'Contact Phone', value: user.phone!),
                  if (user.email != null && user.email!.isNotEmpty)
                    _ProfileInfoRow(label: 'Email', value: user.email!),
                  const _ProfileInfoRow(
                    label: 'System Privileges',
                    value:
                        'Rates & shops: editable · Bills & verification: Treasurer',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            ListTile(
              tileColor: AppColors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: AppColors.border),
              ),
              leading: const Icon(
                Icons.notifications_outlined,
                color: AppColors.navy,
              ),
              title: const Text(
                'Notifications & Notices',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              trailing: const Icon(Icons.arrow_forward_ios, size: 14),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const TreasurerNotificationsScreen(),
                ),
              ),
            ),
            const SizedBox(height: 10),
            ListTile(
              tileColor: AppColors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: AppColors.border),
              ),
              leading: const Icon(Icons.history_edu, color: AppColors.navy),
              title: const Text(
                'Society Audit & Transaction Log',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              trailing: const Icon(Icons.arrow_forward_ios, size: 14),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SecretaryTransactionsScreen(
                    repository: repository,
                    membership: membership,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            ListTile(
              tileColor: AppColors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: AppColors.border),
              ),
              leading: const Icon(
                Icons.receipt_long_outlined,
                color: AppColors.navy,
              ),
              title: const Text(
                'Society Bills Overview (Read-Only)',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              trailing: const Icon(Icons.arrow_forward_ios, size: 14),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SecretaryBillsOverviewScreen(
                    repository: repository,
                    membership: membership,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            ListTile(
              tileColor: AppColors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: AppColors.border),
              ),
              leading: const Icon(
                Icons.verified_outlined,
                color: AppColors.navy,
              ),
              title: const Text(
                'Confirmed Society Receipts',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              trailing: const Icon(Icons.arrow_forward_ios, size: 14),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => TreasurerReceiptsArchiveScreen(
                    repository: repository,
                    membership: membership,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            ListTile(
              tileColor: AppColors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: AppColors.border),
              ),
              leading: const Icon(Icons.tune, color: AppColors.navy),
              title: const Text(
                'Maintenance & Parking Rates',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              trailing: const Icon(Icons.arrow_forward_ios, size: 14),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => TreasurerRatesScreen(
                    repository: repository,
                    membership: membership,
                    onChanged: onRatesChanged,
                  ),
                ),
              ),
            ),
            if (membership.dashboardRoles.length > 1) ...[
              const SizedBox(height: 20),
              OutlinedButton.icon(
                onPressed: () => _pickDashboardRole(context),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.blue,
                  side: const BorderSide(color: AppColors.blue),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.swap_horiz, size: 20),
                label: const Text(
                  'Switch Dashboard Role',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: onSignOut,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.error,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.logout, size: 18),
              label: const Text(
                'Sign Out',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileInfoRow extends StatelessWidget {
  const _ProfileInfoRow({required this.label, required this.value});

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
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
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

class _AuditChannelChip extends StatelessWidget {
  const _AuditChannelChip({
    required this.label,
    required this.isSelected,
    required this.onSelect,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (_) => onSelect(),
      selectedColor: AppColors.navy,
      labelStyle: TextStyle(
        color: isSelected ? Colors.white : AppColors.textPrimary,
        fontSize: 11,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}
