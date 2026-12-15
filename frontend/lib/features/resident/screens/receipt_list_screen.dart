import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../finance/screens/finance_widgets.dart';
import '../../shared/widgets/empty_state.dart';
import '../data/resident_finance_state.dart';
import '../data/resident_finance_route.dart';
import 'receipt_details_screen.dart';

class ReceiptListScreen extends StatelessWidget {
  const ReceiptListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = ResidentFinanceProvider.of(context);
    final receipts = state.data!.receipts;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: const Text(
          'Payment Receipts',
          style: TextStyle(
            color: AppColors.navy,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: state.receiptsError != null
          ? FinanceErrorState(
              error: state.receiptsError!,
              onRetry: state.retryReceipts,
            )
          : RefreshIndicator(
              onRefresh: state.refresh,
              child: receipts.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: const [
                        SizedBox(height: 120),
                        EmptyStateView(
                          icon: Icons.check_circle_outline,
                          title: 'No Confirmed Receipts',
                          message:
                              'Official receipts appear after a payment is completed and verified.',
                        ),
                      ],
                    )
                  : ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(16),
                      itemCount: receipts.length,
                      itemBuilder: (context, index) {
                        final receipt = receipts[index];
                        final billNumber =
                            receipt.billNumber ??
                            state.data!.bills
                                .where((bill) => bill.id == receipt.billId)
                                .map((bill) => bill.billNumber)
                                .firstOrNull;
                        final unitSubtitle = receipt.isShopReceipt
                            ? '${receipt.unitDisplayLabel} · Commercial'
                            : receipt.unitDisplayLabel;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => withResidentFinance(
                                    context,
                                    ReceiptDetailsScreen(receipt: receipt),
                                  ),
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(
                                          receipt.isShopReceipt
                                              ? Icons.storefront_outlined
                                              : Icons.receipt_long_outlined,
                                          color: AppColors.success,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            receipt.receiptNumber,
                                            style: const TextStyle(
                                              color: AppColors.navy,
                                              fontSize: 16,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          AppFormatters.formatCurrency(
                                            receipt.amountReceived,
                                          ),
                                          style: const TextStyle(
                                            color: AppColors.navy,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const Divider(height: 20),
                                    Text(
                                      '${receipt.chargeType.replaceAll('_', ' ')} · $unitSubtitle',
                                      style: const TextStyle(
                                        color: AppColors.textPrimary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${AppFormatters.formatDate(receipt.issuedAt)} · Bill ${billNumber ?? receipt.billId}',
                                      style: const TextStyle(
                                        color: AppColors.textSecondary,
                                        fontSize: 12,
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
    );
  }
}
