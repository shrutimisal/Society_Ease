class ReceiptModel {
  final String id;
  final String receiptNumber; // e.g. REC-2026-11-042
  final String billId;
  final String billNumber;
  final String paymentId;
  final String flatNumber;
  final String residentName;
  final double amount;
  final String amountInWords;
  final DateTime date;
  final String paymentMode;
  final String referenceNumber;
  final String billingPeriod;
  final Map<String, double> chargesBreakdown;
  final String issuedBy;
  final String receiptType;
  final String? parkingNumber;

  ReceiptModel({
    required this.id,
    required this.receiptNumber,
    required this.billId,
    required this.billNumber,
    required this.paymentId,
    required this.flatNumber,
    required this.residentName,
    required this.amount,
    required this.amountInWords,
    required this.date,
    required this.paymentMode,
    required this.referenceNumber,
    required this.billingPeriod,
    required this.chargesBreakdown,
    this.issuedBy = 'Society Treasurer',
    this.receiptType = 'maintenance',
    this.parkingNumber,
  });
}
