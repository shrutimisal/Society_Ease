import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../data/society_provider.dart';

class FinancialReportsScreen extends StatelessWidget {
  const FinancialReportsScreen({super.key});

  void _simulateExport(BuildContext context, String format) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Secretary Action: Exporting Financial Report as $format (Simulated).',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = SocietyProvider.of(context);
    final soc = repo.society;
    final fiscalYear = DateTime.now().year;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: const Text(
          'Financial Reports',
          style: TextStyle(
            color: AppColors.navy,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Export PDF Statement',
            icon: const Icon(
              Icons.picture_as_pdf_outlined,
              color: AppColors.navy,
            ),
            onPressed: () => _simulateExport(context, 'PDF'),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header Info Box
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    soc.name,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Illustrative demo overview · FY $fiscalYear-${fiscalYear + 1} · Reg: ${soc.registrationNumber}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Demo data only. Charges and example expenses are not actual society statements.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.navy,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Income Statement Card
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Live collection overview',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  SizedBox(height: 14),
                  _ReportRow(
                    head: 'Billed to date',
                    amount: AppFormatters.formatCurrency(
                      repo.totalBilledAmount,
                    ),
                  ),
                  _ReportRow(
                    head: 'Confirmed receipts',
                    amount: AppFormatters.formatCurrency(
                      repo.totalCollectedAmount,
                    ),
                  ),
                  _ReportRow(
                    head: 'Outstanding dues',
                    amount: AppFormatters.formatCurrency(
                      repo.totalPendingAmount,
                    ),
                  ),
                  _ReportRow(
                    head: 'Flats with paid status',
                    amount: '${repo.paidFlatsCount} / ${repo.totalFlatsCount}',
                  ),
                  Divider(height: 20, color: AppColors.border),
                  _ReportRow(
                    head: 'Total confirmed collections',
                    amount: AppFormatters.formatCurrency(
                      repo.totalCollectedAmount,
                    ),
                    isTotal: true,
                    totalColor: AppColors.success,
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Expenditure Statement Card
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Illustrative expense examples',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  SizedBox(height: 14),
                  _ReportRow(
                    head: '24/7 Security Agency Contract',
                    amount: '₹1,40,000',
                  ),
                  _ReportRow(
                    head: 'Common Area Electricity (MSEDCL)',
                    amount: '₹84,200',
                  ),
                  _ReportRow(
                    head: 'Municipal & Water Tanker Charges',
                    amount: '₹62,000',
                  ),
                  _ReportRow(
                    head: 'Lift AMC & Safety Inspection',
                    amount: '₹35,000',
                  ),
                  _ReportRow(
                    head: 'Housekeeping & Garbage Collection',
                    amount: '₹55,000',
                  ),
                  _ReportRow(
                    head: 'Society Manager & Accountant Stipend',
                    amount: '₹48,000',
                  ),
                  _ReportRow(
                    head: 'Garden & Common Area Maintenance',
                    amount: '₹22,000',
                  ),
                  Divider(height: 20, color: AppColors.border),
                  _ReportRow(
                    head: 'Total Operating Expenses',
                    amount: '₹4,46,200',
                    isTotal: true,
                    totalColor: AppColors.error,
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Net Surplus & Reserves Card
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.blueSoft,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: AppColors.blue.withValues(alpha: 0.3),
                ),
              ),
              child: const Column(
                children: [
                  _ReportRow(
                    head: 'Net Monthly Operating Surplus',
                    amount: '₹2,61,120',
                    isTotal: true,
                    totalColor: AppColors.navy,
                  ),
                  SizedBox(height: 6),
                  _ReportRow(
                    head: 'Accumulated Sinking Fund Reserve (FD)',
                    amount: '₹42,80,000',
                    isTotal: true,
                    totalColor: AppColors.success,
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            ElevatedButton.icon(
              onPressed: () =>
                  _simulateExport(context, 'Audited Balance Sheet PDF'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.blue,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.download, size: 18),
              label: const Text(
                'Download Full Audit Pack (PDF)',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReportRow extends StatelessWidget {
  final String head;
  final String amount;
  final bool isTotal;
  final Color? totalColor;

  const _ReportRow({
    required this.head,
    required this.amount,
    this.isTotal = false,
    this.totalColor,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              head,
              style: TextStyle(
                fontSize: isTotal ? 13 : 12,
                fontWeight: isTotal ? FontWeight.w700 : FontWeight.w500,
                color: isTotal ? AppColors.navy : AppColors.textPrimary,
              ),
            ),
          ),
          Text(
            amount,
            style: TextStyle(
              fontSize: isTotal ? 15 : 13,
              fontWeight: isTotal ? FontWeight.w700 : FontWeight.w600,
              color:
                  totalColor ??
                  (isTotal ? AppColors.navy : AppColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}
