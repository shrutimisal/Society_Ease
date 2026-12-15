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
        title: const Text('Payment Receipts'),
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
                        return Card(
                          margin: const EdgeInsets.only(bottom: 12),
                          child: ListTile(
                            leading: Icon(
                              receipt.isShopReceipt
                                  ? Icons.storefront_outlined
                                  : Icons.receipt_long_outlined,
                              color: AppColors.success,
                            ),
                            title: Text(receipt.receiptNumber),
                            subtitle: Text(
                              '${receipt.chargeType.replaceAll('_', ' ')} · $unitSubtitle\n${AppFormatters.formatDate(receipt.issuedAt)} · Bill ${billNumber ?? receipt.billId}',
                            ),
                            isThreeLine: true,
                            trailing: Text(
                              AppFormatters.formatCurrency(
                                receipt.amountReceived,
                              ),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => withResidentFinance(
                                  context,
                                  ReceiptDetailsScreen(receipt: receipt),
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
