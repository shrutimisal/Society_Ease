import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../auth/data/auth_provider.dart';
import '../../finance/data/finance_models.dart';
import '../../finance/screens/finance_widgets.dart';
import '../data/resident_finance_state.dart';

class ResidentProfileScreen extends StatelessWidget {
  const ResidentProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = AuthProvider.of(context);
    final user = auth.session!.user;
    final membership = auth.selectedMembership!;
    final finance = ResidentFinanceProvider.of(context);
    final flat = finance.data!.flat;
    final isShopOwnerOnly = finance.isShopOwnerOnly;
    final shops = finance.shops.isNotEmpty
        ? finance.shops
        : membership.shops
              .map(
                (s) => FinanceShop(
                  id: s.id,
                  societyId: membership.societyId,
                  shopNumber: s.shopNumber,
                  shopName: s.shopName,
                  isActive: s.isActive,
                ),
              )
              .toList(growable: false);
    final details = <({String label, String? value})>[
      (label: 'Username', value: user.username),
      (label: 'Email', value: user.email),
      (label: 'Phone', value: user.phone),
      if (!isShopOwnerOnly) ...[
        (label: 'Flat', value: flat?.flatNumber ?? membership.flatNumber),
        (label: 'Wing', value: flat?.wing ?? membership.wing),
        (
          label: 'Floor',
          value: flat?.floor?.toString() ?? membership.floor?.toString(),
        ),
        (label: 'Configuration', value: flat?.flatType ?? membership.flatType),
        (
          label: 'Area',
          value: (flat?.areaSqFt ?? membership.flatAreaSqFt) == null
              ? null
              : '${(flat?.areaSqFt ?? membership.flatAreaSqFt)!.toStringAsFixed(0)} sq.ft',
        ),
        (
          label: 'Parking',
          value: flat?.parkingNumber ?? membership.parkingNumber,
        ),
      ] else
        const (label: 'Account Role', value: 'Shop Owner'),
    ];
    final profileError = isShopOwnerOnly
        ? finance.shopsError
        : finance.flatError;
    final retryProfile = isShopOwnerOnly
        ? finance.retryShops
        : finance.retryFlat;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        title: const Text(
          'Resident Profile & Settings',
          style: TextStyle(
            color: AppColors.navy,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: profileError != null
          ? FinanceErrorState(error: profileError, onRetry: retryProfile)
          : ListView(
              padding: const EdgeInsets.all(16),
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
                          user.fullName.trim().isEmpty
                              ? 'RS'
                              : user.fullName
                                    .trim()
                                    .split(RegExp(r'\s+'))
                                    .take(2)
                                    .map((part) => part[0].toUpperCase())
                                    .join(),
                          style: const TextStyle(
                            color: AppColors.navy,
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        user.fullName,
                        style: const TextStyle(
                          color: AppColors.navy,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        membership.societyName,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isShopOwnerOnly
                            ? 'Shop Owner Details'
                            : 'Resident Details',
                        style: const TextStyle(
                          color: AppColors.navy,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 12),
                      for (final detail in details)
                        if (detail.value != null && detail.value!.isNotEmpty)
                          _ProfileRow(
                            label: detail.label,
                            value: detail.value!,
                          ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Housing Society Details',
                        style: TextStyle(
                          color: AppColors.navy,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _ProfileRow(
                        label: 'Society Name',
                        value: membership.societyName,
                      ),
                      _ProfileRow(
                        label: 'Membership Status',
                        value: membership.status,
                      ),
                      _ProfileRow(
                        label: 'Account Role',
                        value: membership.role.replaceAll('_', ' '),
                      ),
                    ],
                  ),
                ),
                if (shops.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          shops.length == 1
                              ? 'Commercial Shop'
                              : 'Commercial Shops (${shops.length})',
                          style: const TextStyle(
                            color: AppColors.navy,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 12),
                        for (final shop in shops) ...[
                          _ProfileRow(
                            label: 'Shop ${shop.shopNumber}',
                            value: shop.shopName ?? 'Active shop',
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: auth.logout,
                  icon: const Icon(Icons.logout_outlined),
                  label: const Text('Sign out'),
                ),
              ],
            ),
    );
  }
}

class _ProfileRow extends StatelessWidget {
  const _ProfileRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(color: AppColors.textSecondary),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}
