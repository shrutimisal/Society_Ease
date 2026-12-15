import 'package:flutter/material.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../auth/data/auth_models.dart';
import '../../auth/data/auth_provider.dart';
import '../../shared/widgets/empty_state.dart';
import '../data/finance_models.dart';
import '../data/finance_repository.dart';
import 'finance_operations_pages.dart';
import 'finance_widgets.dart';

String treasurerRoleLabel(String role) => switch (role) {
  'resident' => 'Resident',
  'shop_owner' => 'Shop Owner',
  'treasurer' => 'Treasurer',
  'secretary' => 'Secretary',
  _ => role,
};

String treasurerMembershipFlatLabel(SocietyMembership membership) {
  final number = membership.flatNumber?.trim();
  if (number == null || number.isEmpty) return '';
  final wing = membership.wing?.trim();
  if (wing != null && wing.isNotEmpty && !number.startsWith('$wing-')) {
    return '$wing-$number';
  }
  return number;
}

String treasurerPaymentMethodDisplay(FinancePayment payment) {
  final raw = payment.offlineMode?.trim().isNotEmpty == true
      ? payment.offlineMode!
      : payment.paymentMethod;
  return switch (raw.toLowerCase()) {
    'upi' => 'UPI',
    'bank_transfer' => 'Bank Transfer',
    'cheque' => 'Cheque',
    'dd' => 'Demand Draft',
    'cash' => 'Cash',
    'online' => 'Online Gateway',
    'razorpay' => 'Razorpay Online',
    _ => raw.replaceAll('_', ' ').toUpperCase(),
  };
}

String treasurerUnitShortBadge(FinancePayment payment) {
  if (payment.isShopPayment) {
    return payment.shopNumber ?? 'Shop';
  }
  final number = payment.flatNumber?.trim();
  if (number == null || number.isEmpty) return 'Flat';
  final wing = payment.wing?.trim();
  if (wing != null && wing.isNotEmpty && !number.startsWith('$wing-')) {
    return '$wing-$number';
  }
  return number;
}

String treasurerPaymentUnitTitle(FinancePayment payment) {
  if (payment.isShopPayment) {
    return '${payment.unitDisplayLabel} · Commercial';
  }
  final badge = treasurerUnitShortBadge(payment);
  return payment.flatNumber != null ? 'Flat $badge' : 'Residential Flat';
}

String treasurerChargeLabel(String key) => switch (key) {
  'maintenance' => 'Society Maintenance Charges',
  'water' => 'Water Charges',
  'sinkingFund' => 'Sinking Fund Contribution',
  'repairFund' => 'Repair & Maintenance Fund',
  'parking' => 'Parking Maintenance',
  'other' => 'Other Charges',
  _ => key,
};

class TreasurerSwitchDashboardButton extends StatelessWidget {
  const TreasurerSwitchDashboardButton({
    super.key,
    required this.membership,
    this.iconColor = AppColors.navy,
  });

  final SocietyMembership membership;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    if (membership.dashboardRoles.length <= 1) {
      return const SizedBox.shrink();
    }
    return PopupMenuButton<String>(
      tooltip: 'Switch dashboard',
      icon: Icon(Icons.swap_horiz, color: iconColor),
      onSelected: (role) => AuthProvider.maybeOf(context)?.chooseDashboardRole(role),
      itemBuilder: (context) => [
        for (final role in membership.dashboardRoles)
          PopupMenuItem(
            value: role,
            child: Text('${treasurerRoleLabel(role)} dashboard'),
          ),
      ],
    );
  }
}

class TreasurerNotificationsScreen extends StatelessWidget {
  const TreasurerNotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: AppBar(
      backgroundColor: AppColors.surface,
      elevation: 0,
      title: const Text(
        'Notifications & Notices',
        style: TextStyle(
          color: AppColors.navy,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    body: const EmptyStateView(
      icon: Icons.notifications_none,
      title: 'Notifications Unavailable',
      message:
          'A live notifications service is not connected yet. No sample notices are shown.',
    ),
  );
}

class TreasurerRatesScreen extends StatelessWidget {
  const TreasurerRatesScreen({
    super.key,
    required this.repository,
    required this.membership,
    required this.onChanged,
  });

  final FinanceRepository repository;
  final SocietyMembership membership;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: AppBar(
      backgroundColor: AppColors.surface,
      elevation: 0,
      title: const Text(
        'Maintenance & Parking Rates',
        style: TextStyle(
          color: AppColors.navy,
          fontSize: 17,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    body: MaintenanceConfigurationPage(
      repository: repository,
      societyId: membership.societyId,
      role: membership.role,
      onChanged: onChanged,
    ),
  );
}

class TreasurerReceiptDetailsScreen extends StatefulWidget {
  const TreasurerReceiptDetailsScreen({
    super.key,
    required this.repository,
    required this.membership,
    required this.receipt,
  });

  final FinanceRepository repository;
  final SocietyMembership membership;
  final FinanceReceipt receipt;

  @override
  State<TreasurerReceiptDetailsScreen> createState() =>
      _TreasurerReceiptDetailsScreenState();
}

class _TreasurerReceiptDetailsScreenState
    extends State<TreasurerReceiptDetailsScreen> {
  late Future<
    ({
      FinanceReceipt receipt,
      FinanceBill bill,
      FinanceFlat? flat,
      FinanceShop? shop,
      FinancePayment? payment,
    })
  >
  _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<
    ({
      FinanceReceipt receipt,
      FinanceBill bill,
      FinanceFlat? flat,
      FinanceShop? shop,
      FinancePayment? payment,
    })
  >
  _load() async {
    final detailedReceipt = await widget.repository.getReceipt(
      widget.membership.societyId,
      widget.receipt.id,
      role: widget.membership.role,
    );
    final bill = await widget.repository.getBill(
      widget.membership.societyId,
      detailedReceipt.billId,
      role: widget.membership.role,
    );
    final FinanceFlat? flat = detailedReceipt.flatId == null
        ? null
        : await widget.repository.getFlat(
            widget.membership.societyId,
            detailedReceipt.flatId!,
            role: widget.membership.role,
          );
    final FinanceShop? shop = detailedReceipt.shopId == null
        ? null
        : await widget.repository.getShop(
            widget.membership.societyId,
            detailedReceipt.shopId!,
            role: widget.membership.role,
          );
    final payments = await widget.repository.listPayments(
      widget.membership.societyId,
      role: widget.membership.role,
      billId: detailedReceipt.billId,
    );
    FinancePayment? payment;
    for (final candidate in payments.items) {
      if (candidate.id == detailedReceipt.paymentId) {
        payment = candidate;
        break;
      }
    }
    return (
      receipt: detailedReceipt,
      bill: bill,
      flat: flat,
      shop: shop,
      payment: payment,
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
          'Official Society Receipt',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppColors.navy,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: FutureBuilder(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const FinanceLoadingState(label: 'Loading receipt…');
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return FinanceErrorState(
              error: snapshot.error ?? ApiException(message: 'Receipt unavailable.'),
              onRetry: () => setState(() {
                _future = _load();
              }),
            );
          }
          final data = snapshot.data!;
          final receipt = data.receipt;
          final bill = data.bill;
          final payment = data.payment;
          final isParking = receipt.chargeType == 'parking';
          final unitValue = receipt.isShopReceipt
              ? (data.shop != null
                    ? 'Shop ${data.shop!.displayLabel} (Commercial)'
                    : '${bill.unitDisplayLabel} (Commercial)')
              : (data.flat != null
                    ? 'Flat ${data.flat!.wing}-${data.flat!.flatNumber}'
                    : bill.unitDisplayLabel);

          final chargeLines = <MapEntry<String, double>>[
            if (isParking && (bill.charges['parking'] ?? 0) > 0)
              MapEntry('Parking Maintenance', bill.charges['parking']!)
            else
              for (final entry in bill.charges.entries)
                if (entry.value > 0 &&
                    (receipt.chargeType == 'legacy_combined' ||
                        entry.key != 'parking'))
                  MapEntry(treasurerChargeLabel(entry.key), entry.value),
          ];

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.border),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.04),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Text(
                          widget.membership.societyName,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Divider(color: AppColors.navy, thickness: 1.5),
                      const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isParking
                                      ? 'PARKING MAINTENANCE RECEIPT'
                                      : 'MAINTENANCE RECEIPT',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.navy,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  receipt.receiptNumber,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.blue,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              const Text(
                                'Date of Issue',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                AppFormatters.formatDate(
                                  receipt.paymentDate ?? receipt.issuedAt,
                                ),
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const Divider(color: AppColors.border),
                      const SizedBox(height: 12),
                      _ReceiptDetailRow(
                        label: receipt.isShopReceipt
                            ? 'Shop / Unit:'
                            : 'Flat / Unit Number:',
                        value: unitValue,
                        isBold: true,
                      ),
                      if (isParking && data.flat?.parkingNumber != null)
                        _ReceiptDetailRow(
                          label: 'Parking Space:',
                          value: data.flat!.parkingNumber!,
                          isBold: true,
                        ),
                      _ReceiptDetailRow(
                        label: 'Against Bill Number:',
                        value: bill.billNumber,
                      ),
                      _ReceiptDetailRow(
                        label: 'Billing Cycle / Period:',
                        value: bill.billingPeriod,
                      ),
                      if (payment != null)
                        _ReceiptDetailRow(
                          label: 'Payment Method:',
                          value: treasurerPaymentMethodDisplay(payment),
                        ),
                      if (payment?.transactionReference != null)
                        _ReceiptDetailRow(
                          label: 'Bank Reference / UTR:',
                          value: payment!.transactionReference!,
                        ),
                      const _ReceiptDetailRow(
                        label: 'Payment Status:',
                        value: 'Paid · Confirmed',
                      ),
                      if (chargeLines.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        const Divider(color: AppColors.border),
                        const SizedBox(height: 12),
                        const Text(
                          'Charges Cleared:',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                        const SizedBox(height: 8),
                        for (final line in chargeLines)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    line.key,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  AppFormatters.formatCurrency(line.value),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.navy,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                      const SizedBox(height: 12),
                      const Divider(color: AppColors.navy, thickness: 1.2),
                      const SizedBox(height: 8),
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        runSpacing: 4,
                        children: [
                          const Text(
                            'TOTAL RECEIVED',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppColors.navy,
                            ),
                          ),
                          Text(
                            AppFormatters.formatCurrency(
                              receipt.amountReceived,
                            ),
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: AppColors.success,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Amount in words: ${AppFormatters.numberToWords(receipt.amountReceived)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontStyle: FontStyle.italic,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 22),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.successSoft,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFA5D6A7)),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.verified,
                              size: 16,
                              color: AppColors.success,
                            ),
                            SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'DIGITALLY VERIFIED RECEIPT',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.success,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Confirmed society receipts are archived in the payment ledger and receipt directory.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ReceiptDetailRow extends StatelessWidget {
  const _ReceiptDetailRow({
    required this.label,
    required this.value,
    this.isBold = false,
  });

  final String label;
  final String value;
  final bool isBold;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 2,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        Expanded(
          flex: 3,
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 12,
              fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
              color: AppColors.navy,
            ),
          ),
        ),
      ],
    ),
  );
}
