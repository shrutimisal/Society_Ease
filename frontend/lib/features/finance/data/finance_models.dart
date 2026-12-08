class FinanceFlat {
  const FinanceFlat({
    required this.id,
    required this.societyId,
    required this.wing,
    required this.flatNumber,
    this.floor,
    this.areaSqFt,
    this.flatType,
    this.parkingNumber,
    this.maintenanceRateOverride,
    this.parkingChargeOverride,
  });

  final String id;
  final String societyId;
  final String wing;
  final String flatNumber;
  final int? floor;
  final double? areaSqFt;
  final String? flatType;
  final String? parkingNumber;
  final double? maintenanceRateOverride;
  final double? parkingChargeOverride;

  bool get hasParking => parkingNumber != null && parkingNumber!.isNotEmpty;

  factory FinanceFlat.fromJson(Map<String, dynamic> json) => FinanceFlat(
    id: _string(json, 'id'),
    societyId: _string(json, 'societyId'),
    wing: _string(json, 'wing'),
    flatNumber: _string(json, 'flatNumber'),
    floor: _optionalInt(json['floor']),
    areaSqFt: _optionalNumber(json['areaSqFt']),
    flatType: _optionalString(json['flatType']),
    parkingNumber: _optionalString(json['parkingNumber']),
    maintenanceRateOverride: _optionalNumber(json['maintenanceRateOverride']),
    parkingChargeOverride: _optionalNumber(json['parkingChargeOverride']),
  );
}

class FinanceBill {
  const FinanceBill({
    required this.id,
    required this.societyId,
    required this.flatId,
    required this.billNumber,
    required this.billingMonth,
    required this.billingYear,
    required this.charges,
    required this.totalAmount,
    required this.dueDate,
    required this.status,
    this.areaSqFt,
    this.billingCalculationSnapshot,
    this.appliedRates = const {},
    this.flatNumber,
  });

  final String id;
  final String societyId;
  final String flatId;
  final String? flatNumber;
  final String billNumber;
  final int billingMonth;
  final int billingYear;
  final Map<String, double> charges;
  final double totalAmount;
  final DateTime dueDate;
  final String status;
  final double? areaSqFt;
  final FinanceBillingCalculationSnapshot? billingCalculationSnapshot;
  final Map<String, double> appliedRates;

  double get parkingAmount => charges['parking'] ?? 0;
  double get maintenanceAmount => totalAmount - parkingAmount;
  String get billingPeriod => '${_monthName(billingMonth)} $billingYear';

  factory FinanceBill.fromJson(Map<String, dynamic> json) {
    final flatValue = json['flat'];
    final flat = flatValue == null ? null : _object(flatValue, 'flat');
    final breakdown = _object(json['chargeBreakdown'], 'chargeBreakdown');
    final snapshot = json['billingCalculationSnapshot'] == null
        ? const <String, dynamic>{}
        : _object(
            json['billingCalculationSnapshot'],
            'billingCalculationSnapshot',
          );
    final rateValues = snapshot['rates'] == null
        ? const <String, dynamic>{}
        : _object(snapshot['rates'], 'billingCalculationSnapshot.rates');
    final calculationSnapshot = json['billingCalculationSnapshot'] == null
        ? null
        : FinanceBillingCalculationSnapshot.fromJson(snapshot);
    const nullableRateFields = {
      'maintenancePerSqFt',
      'fixedMonthlyAmount',
      'waterPerSqFt',
      'sinkingFundPerSqFt',
      'repairFundPerSqFt',
      'parkingPerSlot',
      'otherPerFlat',
    };
    return FinanceBill(
      id: _string(json, 'id'),
      societyId: _string(json, 'societyId'),
      flatId: _string(json, 'flatId'),
      flatNumber: flat == null ? null : _optionalString(flat['flatNumber']),
      billNumber: _string(json, 'billNumber'),
      billingMonth: _int(json['billingMonth'], 'billingMonth'),
      billingYear: _int(json['billingYear'], 'billingYear'),
      charges: {
        for (final entry in breakdown.entries)
          entry.key: _number(entry.value, 'chargeBreakdown.${entry.key}'),
      },
      totalAmount: _number(json['totalAmount'], 'totalAmount'),
      dueDate: _date(json['dueDate'], 'dueDate'),
      status: _string(json, 'status'),
      areaSqFt: _optionalNumber(snapshot['areaSqFt']),
      billingCalculationSnapshot: calculationSnapshot,
      appliedRates: {
        for (final entry in rateValues.entries)
          if (entry.key != 'maintenanceMethod' &&
              entry.key != 'bhkRates' &&
              !(entry.value == null && nullableRateFields.contains(entry.key)))
            entry.key: _number(
              entry.value,
              'billingCalculationSnapshot.rates.${entry.key}',
            ),
      },
    );
  }
}

class FinanceBillingCalculationSnapshot {
  const FinanceBillingCalculationSnapshot({
    this.areaSqFt,
    this.rates,
    this.flatMaintenanceOverrideApplied,
    this.flatParkingOverrideApplied,
  });

  final double? areaSqFt;
  final FinanceBillingSnapshotRates? rates;
  final bool? flatMaintenanceOverrideApplied;
  final bool? flatParkingOverrideApplied;

  factory FinanceBillingCalculationSnapshot.fromJson(
    Map<String, dynamic> json,
  ) {
    final ratesValue = json['rates'];
    final maintenanceOverride = json['flatMaintenanceOverrideApplied'];
    final parkingOverride = json['flatParkingOverrideApplied'];
    return FinanceBillingCalculationSnapshot(
      areaSqFt: _optionalNumber(json['areaSqFt']),
      rates: ratesValue == null
          ? null
          : FinanceBillingSnapshotRates.fromJson(
              _object(ratesValue, 'billingCalculationSnapshot.rates'),
            ),
      flatMaintenanceOverrideApplied: _optionalBool(
        maintenanceOverride,
        'billingCalculationSnapshot.flatMaintenanceOverrideApplied',
      ),
      flatParkingOverrideApplied: _optionalBool(
        parkingOverride,
        'billingCalculationSnapshot.flatParkingOverrideApplied',
      ),
    );
  }
}

class FinanceBillingSnapshotRates {
  const FinanceBillingSnapshotRates({
    this.maintenanceMethod,
    this.maintenancePerSqFt,
    this.fixedMonthlyAmount,
    this.bhkRates = const [],
    this.waterPerSqFt,
    this.sinkingFundPerSqFt,
    this.repairFundPerSqFt,
    this.parkingPerSlot,
    this.otherPerFlat,
  });

  final String? maintenanceMethod;
  final double? maintenancePerSqFt;
  final double? fixedMonthlyAmount;
  final List<BhkRate> bhkRates;
  final double? waterPerSqFt;
  final double? sinkingFundPerSqFt;
  final double? repairFundPerSqFt;
  final double? parkingPerSlot;
  final double? otherPerFlat;

  factory FinanceBillingSnapshotRates.fromJson(Map<String, dynamic> json) {
    final method = _optionalString(json['maintenanceMethod']);
    if (json['maintenanceMethod'] != null && method == null) {
      throw const FormatException(
        'Server response has an invalid billingCalculationSnapshot.rates.maintenanceMethod.',
      );
    }
    const supportedMethods = {'fixed_per_flat', 'by_bhk', 'legacy_per_sq_ft'};
    if (method != null && !supportedMethods.contains(method)) {
      throw FormatException(
        'Server response has an unsupported billingCalculationSnapshot.rates.maintenanceMethod: $method.',
      );
    }
    return FinanceBillingSnapshotRates(
      maintenanceMethod: method,
      maintenancePerSqFt: _nullableNumber(
        json['maintenancePerSqFt'],
        'billingCalculationSnapshot.rates.maintenancePerSqFt',
      ),
      fixedMonthlyAmount: _nullableNumber(
        json['fixedMonthlyAmount'],
        'billingCalculationSnapshot.rates.fixedMonthlyAmount',
      ),
      bhkRates: _array(
        json['bhkRates'],
      ).map(BhkRate.fromJson).toList(growable: false),
      waterPerSqFt: _nullableNumber(
        json['waterPerSqFt'],
        'billingCalculationSnapshot.rates.waterPerSqFt',
      ),
      sinkingFundPerSqFt: _nullableNumber(
        json['sinkingFundPerSqFt'],
        'billingCalculationSnapshot.rates.sinkingFundPerSqFt',
      ),
      repairFundPerSqFt: _nullableNumber(
        json['repairFundPerSqFt'],
        'billingCalculationSnapshot.rates.repairFundPerSqFt',
      ),
      parkingPerSlot: _nullableNumber(
        json['parkingPerSlot'],
        'billingCalculationSnapshot.rates.parkingPerSlot',
      ),
      otherPerFlat: _nullableNumber(
        json['otherPerFlat'],
        'billingCalculationSnapshot.rates.otherPerFlat',
      ),
    );
  }
}

class FinancePayment {
  const FinancePayment({
    required this.id,
    required this.societyId,
    required this.flatId,
    required this.billId,
    required this.paymentMethod,
    required this.amount,
    required this.status,
    required this.createdAt,
    this.flatNumber,
    this.wing,
    this.billNumber,
    this.billingMonth,
    this.billingYear,
    this.offlineMode,
    this.transactionReference,
    this.verificationDate,
    this.rejectionReason,
  });

  final String id;
  final String societyId;
  final String flatId;
  final String billId;
  final String? flatNumber;
  final String? wing;
  final String? billNumber;
  final int? billingMonth;
  final int? billingYear;
  final String paymentMethod;
  final String? offlineMode;
  final double amount;
  final String? transactionReference;
  final String status;
  final DateTime createdAt;
  final DateTime? verificationDate;
  final String? rejectionReason;

  factory FinancePayment.fromJson(Map<String, dynamic> json) {
    final verification = _object(json['verification'], 'verification');
    return FinancePayment(
      id: _string(json, 'id'),
      societyId: _string(json, 'societyId'),
      flatId: _string(json, 'flatId'),
      billId: _string(json, 'billId'),
      flatNumber: _optionalString(json['flatNumber']),
      wing: _optionalString(json['wing']),
      billNumber: _optionalString(json['billNumber']),
      billingMonth: _optionalInt(json['billingMonth']),
      billingYear: _optionalInt(json['billingYear']),
      paymentMethod: _string(json, 'paymentMethod'),
      offlineMode: _optionalString(json['offlineMode']),
      amount: _number(json['amount'], 'amount'),
      transactionReference: _optionalString(json['transactionReference']),
      status: _string(json, 'status'),
      createdAt: _date(json['createdAt'], 'createdAt'),
      verificationDate: _optionalDate(verification['verificationDate']),
      rejectionReason: _optionalString(verification['rejectionReason']),
    );
  }
}

class RazorpayOrder {
  const RazorpayOrder({
    required this.paymentId,
    required this.orderId,
    required this.amount,
    required this.currency,
    required this.keyId,
    required this.status,
    required this.reused,
  });

  final String paymentId;
  final String orderId;
  final int amount;
  final String currency;
  final String keyId;
  final String status;
  final bool reused;

  factory RazorpayOrder.fromJson(Map<String, dynamic> json) => RazorpayOrder(
    paymentId: _string(json, 'paymentId'),
    orderId: _string(json, 'orderId'),
    amount: _int(json['amount'], 'amount'),
    currency: _string(json, 'currency'),
    keyId: _string(json, 'keyId'),
    status: _string(json, 'status'),
    reused: json['reused'] == true,
  );
}

class FinanceReceipt {
  const FinanceReceipt({
    required this.id,
    required this.societyId,
    required this.flatId,
    required this.billId,
    required this.paymentId,
    required this.chargeType,
    required this.receiptNumber,
    required this.amountReceived,
    required this.issuedAt,
    this.paymentDate,
  });

  final String id;
  final String societyId;
  final String flatId;
  final String billId;
  final String paymentId;
  final String chargeType;
  final String receiptNumber;
  final double amountReceived;
  final DateTime issuedAt;
  final DateTime? paymentDate;

  factory FinanceReceipt.fromJson(Map<String, dynamic> json) => FinanceReceipt(
    id: _string(json, 'id'),
    societyId: _string(json, 'societyId'),
    flatId: _string(json, 'flatId'),
    billId: _string(json, 'billId'),
    paymentId: _string(json, 'paymentId'),
    chargeType: _string(json, 'chargeType'),
    receiptNumber: _string(json, 'receiptNumber'),
    amountReceived: _number(json['amountReceived'], 'amountReceived'),
    paymentDate: _optionalDate(json['paymentDate']),
    issuedAt: _date(json['issuedAt'], 'issuedAt'),
  );
}

class MaintenanceConfig {
  const MaintenanceConfig({
    this.maintenanceMethod,
    this.fixedMonthlyAmount,
    this.bhkRates = const [],
    this.paymentCycle,
    this.interestRate,
    this.gracePeriodDays,
    required this.dueDay,
    required this.parkingPerSlot,
    required this.maintenancePerSqFt,
    required this.waterPerSqFt,
    required this.sinkingFundPerSqFt,
    required this.repairFundPerSqFt,
    required this.otherPerFlat,
  });

  final String? maintenanceMethod;
  final double? fixedMonthlyAmount;
  final List<BhkRate> bhkRates;
  final String? paymentCycle;
  final double? interestRate;
  final int? gracePeriodDays;
  final int dueDay;
  final double parkingPerSlot;

  // Retained for societies that still use the legacy per-area method.
  final double maintenancePerSqFt;
  final double waterPerSqFt;
  final double sinkingFundPerSqFt;
  final double repairFundPerSqFt;
  final double otherPerFlat;

  factory MaintenanceConfig.fromJson(Map<String, dynamic> json) =>
      MaintenanceConfig(
        maintenanceMethod: _optionalString(json['maintenanceMethod']),
        fixedMonthlyAmount: _optionalNumber(json['fixedMonthlyAmount']),
        bhkRates: _array(
          json['bhkRates'],
        ).map(BhkRate.fromJson).toList(growable: false),
        paymentCycle: _optionalString(json['paymentCycle']),
        interestRate: _optionalNumber(json['interestRate']),
        gracePeriodDays: _optionalInt(json['gracePeriodDays']),
        dueDay: _intOrZero(json['dueDay']),
        parkingPerSlot: _numberOrZero(json['parkingPerSlot']),
        maintenancePerSqFt: _numberOrZero(json['maintenancePerSqFt']),
        waterPerSqFt: _numberOrZero(json['waterPerSqFt']),
        sinkingFundPerSqFt: _numberOrZero(json['sinkingFundPerSqFt']),
        repairFundPerSqFt: _numberOrZero(json['repairFundPerSqFt']),
        otherPerFlat: _numberOrZero(json['otherPerFlat']),
      );
}

class BhkRate {
  const BhkRate({required this.bhkType, required this.amount});

  final String bhkType;
  final double amount;

  factory BhkRate.fromJson(Map<String, dynamic> json) => BhkRate(
    bhkType: _string(json, 'bhkType'),
    amount: _number(json['amount'], 'bhkRates.amount'),
  );
}

double? maintenanceAmountForFlat(FinanceFlat flat, MaintenanceConfig config) {
  final method = config.maintenanceMethod?.trim().toLowerCase();
  if (method == 'fixed_per_flat') return config.fixedMonthlyAmount;
  if (method == 'by_bhk') {
    final flatType = flat.flatType?.trim().toUpperCase();
    if (flatType == null || flatType.isEmpty) return null;
    for (final rate in config.bhkRates) {
      if (rate.bhkType.trim().toUpperCase() == flatType) return rate.amount;
    }
    return null;
  }
  if (method == null || method.isEmpty) {
    final area = flat.areaSqFt;
    if (area == null) return null;
    return area * (flat.maintenanceRateOverride ?? config.maintenancePerSqFt);
  }
  return null;
}

class FinanceDashboard {
  const FinanceDashboard({
    required this.role,
    required this.flatCount,
    required this.billCount,
    required this.billedAmount,
    required this.outstandingAmount,
    required this.overdueCount,
    required this.overdueAmount,
    this.nextDueDate,
    required this.collectedAmount,
    required this.pendingVerificationCount,
    required this.pendingVerificationAmount,
    this.flatId,
    this.flatCompliance,
    this.recentBills = const [],
    this.recentPayments = const [],
  });

  final String role;
  final String? flatId;
  final FinanceFlatCompliance? flatCompliance;
  final int flatCount;
  final int billCount;
  final double billedAmount;
  final double outstandingAmount;
  final int overdueCount;
  final double overdueAmount;
  final DateTime? nextDueDate;
  final double collectedAmount;
  final int pendingVerificationCount;
  final double pendingVerificationAmount;
  final List<FinanceBill> recentBills;
  final List<FinancePayment> recentPayments;

  factory FinanceDashboard.fromJson(Map<String, dynamic> json) {
    final flats = _optionalObject(json['flats']);
    final bills = _optionalObject(json['bills']);
    final collections = _optionalObject(json['collections']);
    final pending = json['pendingPaymentVerifications'];
    final pendingObject = pending is Map
        ? _object(pending, 'pendingPaymentVerifications')
        : const <String, dynamic>{};
    final billStats = _optionalObject(bills);
    final collectionStats = _optionalObject(collections);
    final flatCompliance = json['flatCompliance'];
    return FinanceDashboard(
      role: _string(json, 'role'),
      flatId: _optionalString(json['flatId']),
      flatCount: _intOrZero(flats['total']),
      billCount: _intOrZero(billStats['count']),
      billedAmount: _numberOrZero(billStats['billedAmount']),
      outstandingAmount: _numberOrZero(billStats['outstandingAmount']),
      overdueCount: _intOrZero(billStats['overdueCount']),
      overdueAmount: _numberOrZero(billStats['overdueAmount']),
      nextDueDate: _optionalDate(billStats['nextDueDate']),
      collectedAmount: _numberOrZero(collectionStats['completedAmount']),
      pendingVerificationCount: pending is num
          ? pending.toInt()
          : _intOrZero(pendingObject['count']),
      pendingVerificationAmount: _numberOrZero(pendingObject['amount']),
      flatCompliance: flatCompliance == null
          ? null
          : FinanceFlatCompliance.fromJson(
              _object(flatCompliance, 'flatCompliance'),
            ),
      recentBills: _array(
        json['recentBills'],
      ).map(FinanceBill.fromJson).toList(growable: false),
      recentPayments: _array(
        json['recentPayments'],
      ).map(FinancePayment.fromJson).toList(growable: false),
    );
  }
}

class FinanceFlatCompliance {
  const FinanceFlatCompliance({
    required this.billedFlats,
    required this.fullyPaidFlats,
    required this.flatsWithOutstanding,
    required this.overdueFlats,
  });

  final int billedFlats;
  final int fullyPaidFlats;
  final int flatsWithOutstanding;
  final int overdueFlats;

  factory FinanceFlatCompliance.fromJson(Map<String, dynamic> json) =>
      FinanceFlatCompliance(
        billedFlats: _intOrZero(json['billedFlats']),
        fullyPaidFlats: _intOrZero(json['fullyPaidFlats']),
        flatsWithOutstanding: _intOrZero(json['flatsWithOutstanding']),
        overdueFlats: _intOrZero(json['overdueFlats']),
      );
}

class FinancePage<T> {
  const FinancePage({required this.items, required this.total});

  final List<T> items;
  final int total;
}

String _monthName(int month) {
  const names = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  if (month < 1 || month > 12) {
    throw FormatException('Invalid billingMonth: $month');
  }
  return names[month - 1];
}

String _string(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is String && value.isNotEmpty) return value;
  throw FormatException('Server response is missing $key.');
}

String? _optionalString(Object? value) =>
    value is String && value.isNotEmpty ? value : null;

double _number(Object? value, String field) {
  if (value is num && value.isFinite) return value.toDouble();
  throw FormatException('Server response has an invalid $field.');
}

double _numberOrZero(Object? value) =>
    value is num && value.isFinite ? value.toDouble() : 0;

double? _nullableNumber(Object? value, String field) {
  if (value == null) return null;
  return _number(value, field);
}

double? _optionalNumber(Object? value) =>
    value is num && value.isFinite ? value.toDouble() : null;

int _int(Object? value, String field) {
  if (value is num && value.isFinite && value == value.toInt()) {
    return value.toInt();
  }
  throw FormatException('Server response has an invalid $field.');
}

int _intOrZero(Object? value) => value is num ? value.toInt() : 0;

int? _optionalInt(Object? value) => value is num ? value.toInt() : null;

bool? _optionalBool(Object? value, String field) {
  if (value == null) return null;
  if (value is bool) return value;
  throw FormatException('Server response has an invalid $field.');
}

DateTime _date(Object? value, String field) {
  final parsed = _optionalDate(value);
  if (parsed != null) return parsed;
  throw FormatException('Server response has an invalid $field.');
}

DateTime? _optionalDate(Object? value) {
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  return null;
}

Map<String, dynamic> _object(Object? value, String field) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  throw FormatException('Server response has an invalid $field.');
}

Map<String, dynamic> _optionalObject(Object? value) =>
    value == null ? const {} : _object(value, 'summary');

List<Map<String, dynamic>> _array(Object? value) {
  if (value == null) return const [];
  if (value is! List) throw const FormatException('Expected a server list.');
  return value.map((item) => _object(item, 'list item')).toList();
}
