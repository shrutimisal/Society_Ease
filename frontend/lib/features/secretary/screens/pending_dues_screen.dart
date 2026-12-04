import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../data/models/flat_model.dart';
import '../../../data/society_provider.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/metric_card.dart';

class PendingDuesScreen extends StatefulWidget {
  const PendingDuesScreen({super.key});

  @override
  State<PendingDuesScreen> createState() => _PendingDuesScreenState();
}

class _PendingDuesScreenState extends State<PendingDuesScreen> {
  String _selectedWing = 'All';

  void _simulateNoticeAction(BuildContext context, FlatModel flat) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Secretary notice logged for Flat ${flat.flatNumber} (${flat.residentName}). Outstanding: ${AppFormatters.formatCurrency(flat.currentDue)}.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = SocietyProvider.of(context);
    final allDefaulters = repo.flats.where((f) => f.currentDue > 0).toList()
      ..sort((a, b) => b.currentDue.compareTo(a.currentDue));

    final filtered = allDefaulters.where((f) {
      if (_selectedWing != 'All' && f.wing != _selectedWing) return false;
      return true;
    }).toList();

    final totalOutstanding = filtered.fold(0.0, (sum, f) => sum + f.currentDue);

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
      ),
      body: Column(
        children: [
          // Total Dues Overview Banner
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
                        value: AppFormatters.formatCurrency(totalOutstanding),
                        subtitle:
                            '${filtered.length} Flats with outstanding dues',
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
                        'Filter Wing: ',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      ...['All', 'A', 'B', 'C', 'D'].map((w) {
                        final isSel = _selectedWing == w;
                        final count = w == 'All'
                            ? allDefaulters.length
                            : allDefaulters.where((f) => f.wing == w).length;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(
                              w == 'All' ? 'All ($count)' : 'Wing $w ($count)',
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
              ],
            ),
          ),

          // Defaulters List
          Expanded(
            child: filtered.isEmpty
                ? const EmptyStateView(
                    icon: Icons.check_circle_outline,
                    title: 'No Pending Dues!',
                    message:
                        'All flats under this filter have cleared their society maintenance.',
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final flat = filtered[index];
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFEBEE),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Center(
                                child: Text(
                                  flat.flatNumber,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFFC62828),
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
                                    flat.residentName,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.navy,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${flat.type} · ${flat.contactPhone}',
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
                                  AppFormatters.formatCurrency(flat.currentDue),
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.error,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                TextButton.icon(
                                  onPressed: () =>
                                      _simulateNoticeAction(context, flat),
                                  style: TextButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                    foregroundColor: AppColors.blue,
                                  ),
                                  icon: const Icon(
                                    Icons.notification_add_outlined,
                                    size: 14,
                                  ),
                                  label: const Text(
                                    'Log Reminder',
                                    style: TextStyle(fontSize: 11),
                                  ),
                                ),
                              ],
                            ),
                          ],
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
