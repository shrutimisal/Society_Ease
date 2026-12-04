class BillModel {
  final String id;
  final String billNumber;
  final String flatId;
  final String flatNumber;
  final String residentName;
  final String month; // e.g. "November 2026"
  final String billingPeriod;
  final DateTime issueDate;
  final DateTime dueDate;
  final double maintenanceCharges;
  final double waterCharges;
  final double sinkingFund;
  final double repairFund;
  final double parkingCharges;
  final double lateFee;
  final double totalAmount;
  String status; // 'unpaid', 'paid', 'pending_verification', 'overdue'
  DateTime? paidDate;
  String? paymentRef;
  String? receiptId;
  String? parkingReceiptId;

  BillModel({
    required this.id,
    required this.billNumber,
    required this.flatId,
    required this.flatNumber,
    required this.residentName,
    required this.month,
    required this.billingPeriod,
    required this.issueDate,
    required this.dueDate,
    required this.maintenanceCharges,
    required this.waterCharges,
    required this.sinkingFund,
    required this.repairFund,
    required this.parkingCharges,
    this.lateFee = 0.0,
    required this.totalAmount,
    required this.status,
    this.paidDate,
    this.paymentRef,
    this.receiptId,
    this.parkingReceiptId,
  });

  BillModel copyWith({
    String? id,
    String? billNumber,
    String? flatId,
    String? flatNumber,
    String? residentName,
    String? month,
    String? billingPeriod,
    DateTime? issueDate,
    DateTime? dueDate,
    double? maintenanceCharges,
    double? waterCharges,
    double? sinkingFund,
    double? repairFund,
    double? parkingCharges,
    double? lateFee,
    double? totalAmount,
    String? status,
    DateTime? paidDate,
    String? paymentRef,
    String? receiptId,
    String? parkingReceiptId,
  }) {
    return BillModel(
      id: id ?? this.id,
      billNumber: billNumber ?? this.billNumber,
      flatId: flatId ?? this.flatId,
      flatNumber: flatNumber ?? this.flatNumber,
      residentName: residentName ?? this.residentName,
      month: month ?? this.month,
      billingPeriod: billingPeriod ?? this.billingPeriod,
      issueDate: issueDate ?? this.issueDate,
      dueDate: dueDate ?? this.dueDate,
      maintenanceCharges: maintenanceCharges ?? this.maintenanceCharges,
      waterCharges: waterCharges ?? this.waterCharges,
      sinkingFund: sinkingFund ?? this.sinkingFund,
      repairFund: repairFund ?? this.repairFund,
      parkingCharges: parkingCharges ?? this.parkingCharges,
      lateFee: lateFee ?? this.lateFee,
      totalAmount: totalAmount ?? this.totalAmount,
      status: status ?? this.status,
      paidDate: paidDate ?? this.paidDate,
      paymentRef: paymentRef ?? this.paymentRef,
      receiptId: receiptId ?? this.receiptId,
      parkingReceiptId: parkingReceiptId ?? this.parkingReceiptId,
    );
  }
}
