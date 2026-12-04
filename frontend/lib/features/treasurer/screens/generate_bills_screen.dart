import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../data/society_provider.dart';

class GenerateBillsScreen extends StatefulWidget {
  const GenerateBillsScreen({super.key});

  @override
  State<GenerateBillsScreen> createState() => _GenerateBillsScreenState();
}

class _GenerateBillsScreenState extends State<GenerateBillsScreen> {
  final _formKey = GlobalKey<FormState>();

  final DateTime _today = DateTime.now();
  late DateTime _selectedBillingDate = DateTime(_today.year, _today.month, 1);
  late DateTime _dueDate = DateTime(
    _today.year,
    _today.month,
    _today.day < 15 ? 15 : _today.day,
  );
  late final List<DateTime> _billingDates = List.generate(
    4,
    (index) => DateTime(_today.year, _today.month + index, 1),
  );

  String get _selectedMonth =>
      AppFormatters.formatDate(_selectedBillingDate).substring(3);

  final _rate2BHKController = TextEditingController(text: '2800');
  final _rate1BHKController = TextEditingController(text: '2000');
  final _sinkingFundController = TextEditingController(text: '500');
  final _repairFundController = TextEditingController(text: '300');
  final _parkingFeeController = TextEditingController(text: '500');

  bool _ratesInitialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ratesInitialized) return;
    final repo = SocietyProvider.read(context);
    final rates = repo.maintenanceRates;
    _rate1BHKController.text = '${rates['1BHK'] ?? 2000}';
    _rate2BHKController.text = '${rates['2BHK'] ?? 2800}';
    _parkingFeeController.text = '${repo.parkingMaintenanceRate}';
    _ratesInitialized = true;
  }

  @override
  void dispose() {
    _rate2BHKController.dispose();
    _rate1BHKController.dispose();
    _sinkingFundController.dispose();
    _repairFundController.dispose();
    _parkingFeeController.dispose();
    super.dispose();
  }

  Future<void> _selectDueDate() async {
    final monthStart = DateTime(
      _selectedBillingDate.year,
      _selectedBillingDate.month,
    );
    final today = DateTime.now();
    final firstSelectableDate =
        monthStart.isBefore(DateTime(today.year, today.month, today.day))
        ? DateTime(today.year, today.month, today.day)
        : monthStart;
    final picked = await showDatePicker(
      context: context,
      initialDate: _dueDate,
      firstDate: firstSelectableDate,
      lastDate: DateTime(
        _selectedBillingDate.year,
        _selectedBillingDate.month + 1,
        0,
      ),
    );
    if (picked != null) {
      setState(() => _dueDate = picked);
    }
  }

  Future<void> _generateBills() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Generate monthly bills?'),
        content: Text(
          'Create bills for all 140 flats for $_selectedMonth? Existing bills and their saved amounts will not be changed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Generate Bills'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final base2BHK = double.parse(_rate2BHKController.text.trim());
    final base1BHK = double.parse(_rate1BHKController.text.trim());
    final sinking = double.parse(_sinkingFundController.text.trim());
    final repair = double.parse(_repairFundController.text.trim());
    final parking = double.parse(_parkingFeeController.text.trim());

    final repo = SocietyProvider.read(context);

    // Call generate on repo
    try {
      repo.generateMonthlyBills(
        month: _selectedMonth,
        dueDate: _dueDate,
        baseRate2BHK: base2BHK,
        baseRate1BHK: base1BHK,
        sinkingFund: sinking,
        repairFund: repair,
        parkingFee: parking,
      );
    } on StateError catch (error) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
      return;
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.check_circle, color: AppColors.success, size: 28),
            SizedBox(width: 10),
            Text('Bills Generated!'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Successfully generated monthly maintenance bills for all 140 flats for $_selectedMonth.',
              style: const TextStyle(fontSize: 14, height: 1.4),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.fieldFill,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Total Bills: 140 Flats',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  Text(
                    'Due Date: ${AppFormatters.formatDate(_dueDate)}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  const Text(
                    'Status: Generated as Unpaid',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Residents can now see their new bill on their resident dashboards and make payments.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () {
              Navigator.of(dialogCtx).pop();
              Navigator.of(context).pop(); // Back to bill management
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.blue,
              foregroundColor: Colors.white,
            ),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = SocietyProvider.of(context);
    final base2BHK = double.tryParse(_rate2BHKController.text) ?? 2800;
    final base1BHK = double.tryParse(_rate1BHKController.text) ?? 2000;
    final rateOverrides = {'1BHK': base1BHK, '2BHK': base2BHK};
    final sinking = double.tryParse(_sinkingFundController.text) ?? 500;
    final repair = double.tryParse(_repairFundController.text) ?? 300;
    final parking = double.tryParse(_parkingFeeController.text) ?? 500;
    final estimatedTotal = repo.flats.fold<double>(
      0,
      (total, flat) =>
          total +
          repo.maintenanceAmountForFlat(flat, rateOverrides: rateOverrides) +
          400 +
          sinking +
          repair +
          repo.parkingAmountForFlat(flat, rateOverride: parking),
    );

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: const Text(
          'Generate Monthly Bills',
          style: TextStyle(
            color: AppColors.navy,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Notice
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.blueSoft,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppColors.blue.withValues(alpha: 0.3),
                  ),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.info_outline, color: AppColors.navy, size: 20),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Illustrative demo rates only. This creates a bill for each flat using its type, area, parking allocation and saved overrides.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.navy,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // Billing Cycle & Due Date Card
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
                    const Text(
                      'Billing Cycle & Timeline',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 14),

                    const Text(
                      'Billing Month *',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<DateTime>(
                      initialValue: _selectedBillingDate,
                      decoration: const InputDecoration(),
                      items: _billingDates.map((date) {
                        final label = AppFormatters.formatDate(
                          date,
                        ).substring(3);
                        return DropdownMenuItem(
                          value: date,
                          child: Text(label),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val == null) return;
                        setState(() {
                          _selectedBillingDate = val;
                          final fifteenth = DateTime(val.year, val.month, 15);
                          final today = DateTime.now();
                          _dueDate =
                              fifteenth.isBefore(
                                DateTime(today.year, today.month, today.day),
                              )
                              ? DateTime(today.year, today.month, today.day)
                              : fifteenth;
                        });
                      },
                    ),

                    const SizedBox(height: 14),

                    const Text(
                      'Payment Due Date *',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    InkWell(
                      onTap: _selectDueDate,
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.fieldFill,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              AppFormatters.formatDate(_dueDate),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const Icon(
                              Icons.calendar_month,
                              color: AppColors.navy,
                              size: 20,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // Tariff Structure Card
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
                    const Text(
                      'Rate Structure per Flat Type (₹)',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 14),
                    _RateInputField(
                      controller: _rate2BHKController,
                      label: '2BHK Base Maintenance',
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 10),
                    _RateInputField(
                      controller: _rate1BHKController,
                      label: '1BHK Base Maintenance',
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Standard Common Heads (₹)',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _RateInputField(
                      controller: _sinkingFundController,
                      label: 'Sinking Fund per Flat',
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 10),
                    _RateInputField(
                      controller: _repairFundController,
                      label: 'Repair & Major Maintenance Fund',
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 10),
                    _RateInputField(
                      controller: _parkingFeeController,
                      label: 'Parking Charges per Slot',
                      onChanged: (_) => setState(() {}),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // Summary Preview Box
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.fieldFill,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Generation Summary Preview',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Total Invoices to Generate:'),
                        const Text(
                          '140 Flats',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Expected Society Revenue:'),
                        Text(
                          AppFormatters.formatCurrency(estimatedTotal),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.success,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),

              ElevatedButton.icon(
                onPressed: _generateBills,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.blue,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.bolt, size: 20),
                label: Text(
                  'Generate Bills for All 140 Flats ($_selectedMonth)',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RateInputField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final ValueChanged<String>? onChanged;

  const _RateInputField({
    required this.controller,
    required this.label,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 4),
        TextFormField(
          controller: controller,
          keyboardType: TextInputType.number,
          onChanged: onChanged,
          decoration: const InputDecoration(
            prefixText: '₹ ',
            contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          ),
          validator: (val) {
            if (val == null || val.trim().isEmpty) return 'Field is required';
            final amount = double.tryParse(val.trim());
            if (amount == null || !amount.isFinite || amount < 0) {
              return 'Enter a non-negative amount';
            }
            return null;
          },
        ),
      ],
    );
  }
}
