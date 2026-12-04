import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../data/models/flat_model.dart';
import '../../../data/society_provider.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/status_badge.dart';

class SecretaryFlatsScreen extends StatefulWidget {
  const SecretaryFlatsScreen({super.key});

  @override
  State<SecretaryFlatsScreen> createState() => _SecretaryFlatsScreenState();
}

class _SecretaryFlatsScreenState extends State<SecretaryFlatsScreen> {
  String _selectedWing = 'All';
  String _selectedStatus = 'All';
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _showFlatDetailsReadOnly(BuildContext context, FlatModel flat) {
    showModalBottomSheet(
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
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Flat ${flat.flatNumber}',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                      Text(
                        flat.residentName,
                        style: const TextStyle(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  StatusBadge(status: flat.paymentStatus, isLarge: true),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(color: AppColors.border),
              const SizedBox(height: 12),
              _Row(
                label: 'Apartment Type',
                value: '${flat.type} (${flat.carpetAreaSqFt} sq.ft)',
              ),
              _Row(
                label: 'Wing & Floor',
                value: 'Wing ${flat.wing}, Floor ${flat.floor}',
              ),
              _Row(label: 'Occupancy', value: flat.occupancyStatus),
              _Row(
                label: 'Parking Allotted',
                value: flat.hasParking ? 'Yes · ${flat.parkingSlot}' : 'No',
              ),
              _Row(
                label: 'Monthly Maintenance',
                value: AppFormatters.formatCurrency(
                  SocietyProvider.read(context).maintenanceAmountForFlat(flat),
                ),
              ),
              if (flat.hasParking)
                _Row(
                  label: 'Monthly Parking Maintenance',
                  value: AppFormatters.formatCurrency(
                    SocietyProvider.read(context).parkingAmountForFlat(flat),
                  ),
                ),
              _Row(label: 'Contact Phone', value: flat.contactPhone),
              _Row(label: 'Email', value: flat.contactEmail),
              const SizedBox(height: 8),
              const Divider(color: AppColors.border),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Outstanding Balance',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  Text(
                    AppFormatters.formatCurrency(flat.currentDue),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: flat.currentDue > 0
                          ? AppColors.error
                          : AppColors.success,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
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
        );
      },
    );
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
          'Flat-Wise Payment Status (${allFlats.length})',
          style: const TextStyle(
            color: AppColors.navy,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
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
                    hintText: 'Search by flat (e.g. C-303) or resident...',
                    prefixIcon: const Icon(Icons.search, color: AppColors.navy),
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
                      ...['All', 'paid', 'unpaid', 'pending_verification'].map((
                        s,
                      ) {
                        final isSel = _selectedStatus == s;
                        String label = s == 'All'
                            ? 'All'
                            : (s == 'paid'
                                  ? 'Paid'
                                  : (s == 'unpaid'
                                        ? 'Pending Dues'
                                        : 'Verification'));
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: FilterChip(
                            label: Text(label),
                            selected: isSel,
                            onSelected: (_) =>
                                setState(() => _selectedStatus = s),
                            selectedColor: AppColors.blueSoft,
                            checkmarkColor: AppColors.navy,
                            labelStyle: TextStyle(
                              color: isSel
                                  ? AppColors.navy
                                  : AppColors.textSecondary,
                              fontSize: 11,
                              fontWeight: isSel
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        );
                      }),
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
                            onTap: () =>
                                _showFlatDetailsReadOnly(context, flat),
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
                                    ),
                                    child: Center(
                                      child: Text(
                                        flat.flatNumber,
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
                                          flat.residentName,
                                          style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.navy,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${flat.type} · ${flat.occupancyStatus} · ${flat.hasParking ? "Parking ${flat.parkingSlot}" : "No parking"}',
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
                                      StatusBadge(status: flat.paymentStatus),
                                      const SizedBox(height: 4),
                                      Text(
                                        flat.currentDue > 0
                                            ? AppFormatters.formatCurrency(
                                                flat.currentDue,
                                              )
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
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final String label;
  final String value;

  const _Row({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.navy,
            ),
          ),
        ],
      ),
    );
  }
}
