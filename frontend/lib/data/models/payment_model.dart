class PaymentModel {
  final String id;
  final String billId;
  final String flatNumber;
  final String residentName;
  final double amount;
  final DateTime date;
  final String method; // 'UPI', 'Net Banking', 'Card', 'NEFT / RTGS', 'Cheque', 'Cash'
  final String referenceNumber; // UTR or Ref or Cheque No
  String status; // 'completed', 'pending_verification', 'rejected'
  final bool isOffline;
  String? receiptId;
  String? rejectionReason;
  String? notes;

  PaymentModel({
    required this.id,
    required this.billId,
    required this.flatNumber,
    required this.residentName,
    required this.amount,
    required this.date,
    required this.method,
    required this.referenceNumber,
    required this.status,
    required this.isOffline,
    this.receiptId,
    this.rejectionReason,
    this.notes,
  });

  PaymentModel copyWith({
    String? id,
    String? billId,
    String? flatNumber,
    String? residentName,
    double? amount,
    DateTime? date,
    String? method,
    String? referenceNumber,
    String? status,
    bool? isOffline,
    String? receiptId,
    String? rejectionReason,
    String? notes,
  }) {
    return PaymentModel(
      id: id ?? this.id,
      billId: billId ?? this.billId,
      flatNumber: flatNumber ?? this.flatNumber,
      residentName: residentName ?? this.residentName,
      amount: amount ?? this.amount,
      date: date ?? this.date,
      method: method ?? this.method,
      referenceNumber: referenceNumber ?? this.referenceNumber,
      status: status ?? this.status,
      isOffline: isOffline ?? this.isOffline,
      receiptId: receiptId ?? this.receiptId,
      rejectionReason: rejectionReason ?? this.rejectionReason,
      notes: notes ?? this.notes,
    );
  }
}

class OfflineSubmissionModel {
  final String id;
  final String billId;
  final String flatNumber;
  final String residentName;
  final double amount;
  final String paymentMethod; // 'NEFT / RTGS', 'Cheque', 'UPI Transfer', 'Cash'
  final String referenceNumber;
  final DateTime paymentDate;
  final DateTime submissionDate;
  String status; // 'pending_verification', 'approved', 'rejected'
  final String? notes;
  String? rejectionReason;
  DateTime? reviewedAt;
  String? receiptId;

  OfflineSubmissionModel({
    required this.id,
    required this.billId,
    required this.flatNumber,
    required this.residentName,
    required this.amount,
    required this.paymentMethod,
    required this.referenceNumber,
    required this.paymentDate,
    required this.submissionDate,
    required this.status,
    this.notes,
    this.rejectionReason,
    this.reviewedAt,
    this.receiptId,
  });

  OfflineSubmissionModel copyWith({
    String? id,
    String? billId,
    String? flatNumber,
    String? residentName,
    double? amount,
    String? paymentMethod,
    String? referenceNumber,
    DateTime? paymentDate,
    DateTime? submissionDate,
    String? status,
    String? notes,
    String? rejectionReason,
    DateTime? reviewedAt,
    String? receiptId,
  }) {
    return OfflineSubmissionModel(
      id: id ?? this.id,
      billId: billId ?? this.billId,
      flatNumber: flatNumber ?? this.flatNumber,
      residentName: residentName ?? this.residentName,
      amount: amount ?? this.amount,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      referenceNumber: referenceNumber ?? this.referenceNumber,
      paymentDate: paymentDate ?? this.paymentDate,
      submissionDate: submissionDate ?? this.submissionDate,
      status: status ?? this.status,
      notes: notes ?? this.notes,
      rejectionReason: rejectionReason ?? this.rejectionReason,
      reviewedAt: reviewedAt ?? this.reviewedAt,
      receiptId: receiptId ?? this.receiptId,
    );
  }
}
