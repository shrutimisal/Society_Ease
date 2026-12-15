import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../data/society_provider.dart';
import '../../prototype/resident/screens/demo_bill_details_screen.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/status_badge.dart';
import 'generate_bills_screen.dart';

class BillManagementScreen extends StatefulWidget {
  const BillManagementScreen({super.key});

  @override
  State<BillManagementScreen> createState() => _BillManagementScreenState();
}

class _BillManagementScreenState extends State<BillManagementScreen> {
  String _selectedStatus =
      'All'; // 'All', 'unpaid', 'paid', 'pending_verification'
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repo = SocietyProvider.of(context);
    final allBills = repo.bills;

    final filtered = allBills.where((b) {
      if (_selectedStatus != 'All') {
        if (_selectedStatus == 'unpaid') {
          if (b.status != 'unpaid' && b.status != 'overdue') return false;
        } else if (b.status != _selectedStatus) {
          return false;
        }
      }
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final matchNumber = b.flatNumber.toLowerCase().contains(q);
        final matchBill = b.billNumber.toLowerCase().contains(q);
        final matchResident = b.residentName.toLowerCase().contains(q);
        if (!matchNumber && !matchBill && !matchResident) return false;
      }
      return true;
    }).toList();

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
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const GenerateBillsScreen()),
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          // Filter & Search Header
          Container(
            color: AppColors.surface,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              children: [
                TextField(
                  controller: _searchController,
                  onChanged: (val) => setState(() => _searchQuery = val.trim()),
                  decoration: InputDecoration(
                    hintText:
                        'Search by flat (e.g. B-101), resident, or bill no...',
                    prefixIcon: const Icon(Icons.search, color: AppColors.navy),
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
                        label: 'All (${allBills.length})',
                        isSelected: _selectedStatus == 'All',
                        onSelect: () => setState(() => _selectedStatus = 'All'),
                      ),
                      _FilterPill(
                        label:
                            'Unpaid (${allBills.where((b) => b.status == "unpaid" || b.status == "overdue").length})',
                        isSelected: _selectedStatus == 'unpaid',
                        onSelect: () =>
                            setState(() => _selectedStatus = 'unpaid'),
                      ),
                      _FilterPill(
                        label:
                            'Paid (${allBills.where((b) => b.status == "paid").length})',
                        isSelected: _selectedStatus == 'paid',
                        onSelect: () =>
                            setState(() => _selectedStatus = 'paid'),
                      ),
                      _FilterPill(
                        label:
                            'Pending (${allBills.where((b) => b.status == "pending_verification").length})',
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

          // Total Stats Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: AppColors.blueSoft,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Showing ${filtered.length} bills',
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
                      'Total: ${AppFormatters.formatCurrency(filtered.fold(0.0, (sum, b) => sum + b.totalAmount))}',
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

          // Bills List
          Expanded(
            child: filtered.isEmpty
                ? const EmptyStateView(
                    icon: Icons.receipt_long_outlined,
                    title: 'No Bills Matching Filters',
                    message: 'Try clearing your filters or search keywords.',
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final bill = filtered[index];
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
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      DemoBillDetailsScreen(bill: bill),
                                ),
                              );
                            },
                            borderRadius: BorderRadius.circular(12),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Row(
                                children: [
                                  Container(
                                    width: 48,
                                    height: 48,
                                    decoration: BoxDecoration(
                                      color: AppColors.fieldFill,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: AppColors.border,
                                      ),
                                    ),
                                    child: Center(
                                      child: Text(
                                        bill.flatNumber,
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
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${bill.residentName} · ${bill.month}',
                                          style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.navy,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Bill: ${bill.billNumber} · Due: ${AppFormatters.formatDate(bill.dueDate)}',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        AppFormatters.formatCurrency(
                                          bill.totalAmount,
                                        ),
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.navy,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      StatusBadge(status: bill.status),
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
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.blue,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('Generate New Bills'),
        onPressed: () {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const GenerateBillsScreen()),
          );
        },
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onSelect;

  const _FilterPill({
    required this.label,
    required this.isSelected,
    required this.onSelect,
  });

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
