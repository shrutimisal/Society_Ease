import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../data/models/flat_model.dart';
import '../../../data/society_provider.dart';
import '../../resident/screens/bill_details_screen.dart';
import '../../shared/widgets/status_badge.dart';

class FlatDetailsScreen extends StatelessWidget {
  final FlatModel flat;

  const FlatDetailsScreen({super.key, required this.flat});

  @override
  Widget build(BuildContext context) {
    final repo = SocietyProvider.of(context);
    // Fetch live flat state
    final liveFlat = repo.flats.firstWhere(
      (f) => f.id == flat.id,
      orElse: () => flat,
    );

    final flatBills = repo.bills
        .where((b) => b.flatNumber == liveFlat.flatNumber)
        .toList();
    final flatPayments = repo.payments
        .where((p) => p.flatNumber == liveFlat.flatNumber)
        .toList();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: Text(
          'Flat ${liveFlat.flatNumber} Details',
          style: const TextStyle(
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
            // Flat Overview Card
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
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Flat ${liveFlat.flatNumber}',
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              color: AppColors.navy,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            liveFlat.residentName,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      StatusBadge(
                        status: liveFlat.paymentStatus,
                        isLarge: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Divider(color: AppColors.border),
                  const SizedBox(height: 12),
                  _InfoItem(
                    label: 'Wing / Floor',
                    value: 'Wing ${liveFlat.wing}, Floor ${liveFlat.floor}',
                  ),
                  _InfoItem(
                    label: 'Apartment Type',
                    value:
                        '${liveFlat.type} (${liveFlat.carpetAreaSqFt} sq.ft carpet)',
                  ),
                  _InfoItem(
                    label: 'Occupancy Status',
                    value: liveFlat.occupancyStatus,
                  ),
                  _InfoItem(
                    label: 'Allotted Parking',
                    value: liveFlat.hasParking
                        ? 'Yes · ${liveFlat.parkingSlot}'
                        : 'No',
                  ),
                  _InfoItem(
                    label: 'Monthly Maintenance',
                    value: AppFormatters.formatCurrency(
                      repo.maintenanceAmountForFlat(liveFlat),
                    ),
                  ),
                  if (liveFlat.hasParking)
                    _InfoItem(
                      label: 'Monthly Parking Maintenance',
                      value: AppFormatters.formatCurrency(
                        repo.parkingAmountForFlat(liveFlat),
                      ),
                    ),
                  _InfoItem(
                    label: 'Contact Phone',
                    value: liveFlat.contactPhone,
                  ),
                  _InfoItem(label: 'Email', value: liveFlat.contactEmail),
                  const SizedBox(height: 8),
                  const Divider(color: AppColors.border),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Total Outstanding Dues',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                      Text(
                        AppFormatters.formatCurrency(liveFlat.currentDue),
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: liveFlat.currentDue > 0
                              ? AppColors.error
                              : AppColors.success,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            // Billing History for this Flat
            const Text(
              'Maintenance Bills for this Flat',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(height: 10),

            if (flatBills.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('No bills recorded for this flat.'),
              )
            else
              ...flatBills.map(
                (b) => Container(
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
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            b.month,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppColors.navy,
                            ),
                          ),
                          Text(
                            'Due: ${AppFormatters.formatDate(b.dueDate)}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                AppFormatters.formatCurrency(b.totalAmount),
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.navy,
                                ),
                              ),
                              StatusBadge(status: b.status),
                            ],
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            icon: const Icon(
                              Icons.arrow_forward_ios,
                              size: 14,
                              color: AppColors.navy,
                            ),
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => BillDetailsScreen(bill: b),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

            const SizedBox(height: 20),

            // Payment Records for this Flat
            const Text(
              'Payments & Transactions',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(height: 10),

            if (flatPayments.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('No payment records found for this flat.'),
              )
            else
              ...flatPayments.map(
                (p) => Container(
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
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.method,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppColors.navy,
                            ),
                          ),
                          Text(
                            'Ref: ${p.referenceNumber} · ${AppFormatters.formatDate(p.date)}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            AppFormatters.formatCurrency(p.amount),
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppColors.navy,
                            ),
                          ),
                          StatusBadge(status: p.status),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _InfoItem extends StatelessWidget {
  final String label;
  final String value;

  const _InfoItem({required this.label, required this.value});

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
