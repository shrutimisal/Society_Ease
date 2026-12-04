import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../data/models/flat_model.dart';
import '../../../data/society_provider.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/status_badge.dart';
import 'flat_details_screen.dart';

class AllFlatsScreen extends StatefulWidget {
  const AllFlatsScreen({super.key});

  @override
  State<AllFlatsScreen> createState() => _AllFlatsScreenState();
}

class _AllFlatsScreenState extends State<AllFlatsScreen> {
  String _selectedWing = 'All'; // 'All', 'A', 'B', 'C', 'D'
  String _selectedStatus =
      'All'; // 'All', 'paid', 'unpaid', 'pending_verification'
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
    final allFlats = repo.flats;

    final filtered = allFlats.where((f) {
      if (_selectedWing != 'All' && f.wing != _selectedWing) return false;
      if (_selectedStatus != 'All') {
        if (_selectedStatus == 'unpaid') {
          if (f.paymentStatus != 'unpaid' && f.paymentStatus != 'overdue') {
            return false;
          }
        } else if (f.paymentStatus != _selectedStatus) {
          return false;
        }
      }
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final matchNumber = f.flatNumber.toLowerCase().contains(q);
        final matchResident = f.residentName.toLowerCase().contains(q);
        if (!matchNumber && !matchResident) return false;
      }
      return true;
    }).toList();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: Text(
          'All Flats Directory (${allFlats.length} Flats)',
          style: const TextStyle(
            color: AppColors.navy,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: Column(
        children: [
          // Search & Filter Header
          Container(
            color: AppColors.surface,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              children: [
                // Search Field
                TextField(
                  controller: _searchController,
                  onChanged: (val) => setState(() => _searchQuery = val.trim()),
                  decoration: InputDecoration(
                    hintText: 'Search by flat (e.g. A-402) or resident name...',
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

                // Wing Filter Chips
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
                      ...['All', 'A', 'B', 'C', 'D'].map((w) {
                        final isSel = _selectedWing == w;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(
                              w == 'All' ? 'All (140)' : 'Wing $w (35)',
                            ),
                            selected: isSel,
                            onSelected: (_) =>
                                setState(() => _selectedWing = w),
                            selectedColor: AppColors.navy,
                            labelStyle: TextStyle(
                              color: isSel
                                  ? Colors.white
                                  : AppColors.textPrimary,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
                const SizedBox(height: 6),

                // Status Filter Chips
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
                        onSelect: () => setState(() => _selectedStatus = 'All'),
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

          // Flats List
          Expanded(
            child: filtered.isEmpty
                ? const EmptyStateView(
                    icon: Icons.apartment_outlined,
                    title: 'No Flats Found',
                    message:
                        'Try clearing the search query or changing filters.',
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final flat = filtered[index];
                      return _FlatCard(
                        flat: flat,
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => FlatDetailsScreen(flat: flat),
                            ),
                          );
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onSelect;

  const _StatusChip({
    required this.label,
    required this.isSelected,
    required this.onSelect,
  });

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

class _FlatCard extends StatelessWidget {
  final FlatModel flat;
  final VoidCallback onTap;

  const _FlatCard({required this.flat, required this.onTap});

  @override
  Widget build(BuildContext context) {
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
                  decoration: BoxDecoration(
                    color: AppColors.blueSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Center(
                    child: Text(
                      flat.flatNumber,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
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
                        flat.residentName,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${flat.type} · Floor ${flat.floor} · ${flat.occupancyStatus} · ${flat.hasParking ? "Parking ${flat.parkingSlot}" : "No parking"}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    StatusBadge(status: flat.paymentStatus),
                    const SizedBox(height: 4),
                    Text(
                      flat.currentDue > 0
                          ? 'Due: ${AppFormatters.formatCurrency(flat.currentDue)}'
                          : 'Clear',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: flat.currentDue > 0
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
