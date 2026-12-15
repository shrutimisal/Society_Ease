import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../data/models/bill_model.dart';
import '../../../../data/society_provider.dart';

class DemoOfflinePaymentScreen extends StatefulWidget {
  final BillModel bill;

  const DemoOfflinePaymentScreen({super.key, required this.bill});

  @override
  State<DemoOfflinePaymentScreen> createState() => _DemoOfflinePaymentScreenState();
}

class _DemoOfflinePaymentScreenState extends State<DemoOfflinePaymentScreen> {
  final _formKey = GlobalKey<FormState>();

  String _paymentMethod = 'NEFT / RTGS';
  late final TextEditingController _amountController;
  late final TextEditingController _referenceController;
  late final TextEditingController _notesController;
  DateTime _paymentDate = DateTime.now();

  final List<String> _methods = [
    'NEFT / RTGS',
    'UPI Transfer',
    'Cheque',
    'Cash',
  ];

  @override
  void initState() {
    super.initState();
    _amountController = TextEditingController(
      text: widget.bill.totalAmount.round().toString(),
    );
    _referenceController = TextEditingController();
    _notesController = TextEditingController();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _referenceController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _selectDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _paymentDate,
      firstDate: DateTime(2025, 1, 1),
      lastDate: DateTime.now(),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: AppColors.navy,
              onPrimary: Colors.white,
              surface: AppColors.surface,
              onSurface: AppColors.textPrimary,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() => _paymentDate = picked);
    }
  }

  void _submitOfflinePayment() {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final amount = double.parse(_amountController.text.trim());
    final ref = _referenceController.text.trim();
    final notes = _notesController.text.trim();

    final repo = SocietyProvider.read(context);

    // Call repo to record offline submission
    repo.submitOfflinePayment(
      billId: widget.bill.id,
      paymentMethod: _paymentMethod,
      referenceNumber: ref,
      paymentDate: _paymentDate,
      amount: amount,
      notes: notes.isNotEmpty ? notes : null,
    );

    // Show confirmation modal
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.hourglass_top, color: Color(0xFF1565C0), size: 28),
            SizedBox(width: 10),
            Expanded(child: Text('Submission Received')),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Your offline payment has been submitted for Treasurer verification.',
                style: TextStyle(fontSize: 14, height: 1.4),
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
                    Text(
                      'Bill: ${widget.bill.month}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      'Amount: ${AppFormatters.formatCurrency(amount)}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      'Method: $_paymentMethod',
                      style: const TextStyle(fontSize: 12),
                    ),
                    Text(
                      'Ref / UTR: $ref',
                      style: const TextStyle(fontSize: 12),
                    ),
                    const Text(
                      'Status: Pending Verification',
                      style: TextStyle(
                        fontSize: 12,
                        color: Color(0xFF1565C0),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Important: A confirmed receipt is NOT issued yet. Once the Treasurer verifies this against society bank records, your bill will be marked as paid and the official receipt will be generated.',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        actions: [
          ElevatedButton(
            onPressed: () {
              Navigator.of(dialogCtx).pop();
              Navigator.of(context).pop(); // Back to bill details or bills
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.blue,
              foregroundColor: Colors.white,
            ),
            child: const Text('Understood'),
          ),
        ],
      ),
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
          'Offline Payment Form',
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
              // Notice banner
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
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline, color: AppColors.navy, size: 20),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Fill this form after transferring funds via NEFT/RTGS, depositing a cheque, or making a direct QR transfer to the society account.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.navy,
                          height: 1.4,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // Form Card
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
                      'Payment Details',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Payment Method Dropdown
                    const Text(
                      'Payment Method *',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<String>(
                      initialValue: _paymentMethod,
                      decoration: const InputDecoration(),
                      items: _methods.map((m) {
                        return DropdownMenuItem(value: m, child: Text(m));
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) setState(() => _paymentMethod = val);
                      },
                    ),

                    const SizedBox(height: 16),

                    // Transaction Reference / UTR
                    const Text(
                      'Transaction Reference / UTR / Cheque No *',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: _referenceController,
                      decoration: InputDecoration(
                        hintText: _paymentMethod == 'Cheque'
                            ? 'e.g. 882019'
                            : 'e.g. NEFT1928472910 or UPI Ref ID',
                      ),
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) {
                          return 'Reference or UTR number is required';
                        }
                        if (val.trim().length < 4) {
                          return 'Please enter a valid reference';
                        }
                        return null;
                      },
                    ),

                    const SizedBox(height: 16),

                    // Payment Date Picker
                    const Text(
                      'Payment Date *',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    InkWell(
                      onTap: _selectDate,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 16,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.fieldFill,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              AppFormatters.formatDate(_paymentDate),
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

                    const SizedBox(height: 16),

                    // Amount Paid
                    const Text(
                      'Amount Paid (₹) *',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: _amountController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        prefixText: '₹ ',
                        hintText: 'Enter amount',
                      ),
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) {
                          return 'Amount is required';
                        }
                        final numVal = double.tryParse(val.trim());
                        if (numVal == null || !numVal.isFinite || numVal <= 0) {
                          return 'Enter a valid amount';
                        }
                        if ((numVal - widget.bill.totalAmount).abs() > 0.01) {
                          return 'Enter the exact bill total';
                        }
                        return null;
                      },
                    ),

                    const SizedBox(height: 16),

                    // Notes / Remarks
                    const Text(
                      'Additional Notes / Bank Name (Optional)',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: _notesController,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        hintText:
                            'e.g. Transferred from HDFC A/C ending in 4920',
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),

              ElevatedButton.icon(
                onPressed: _submitOfflinePayment,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.blue,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.send_outlined, size: 18),
                label: const Text(
                  'Submit for Verification',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
