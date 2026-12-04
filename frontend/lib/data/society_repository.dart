import 'package:flutter/material.dart';

import '../core/constants/app_constants.dart';
import '../core/utils/currency_formatter.dart';
import 'models/bill_model.dart';
import 'models/flat_model.dart';
import 'models/notification_model.dart';
import 'models/payment_model.dart';
import 'models/receipt_model.dart';
import 'models/society_model.dart';

class AreaMaintenanceRate {
  const AreaMaintenanceRate({
    required this.minimumAreaSqFt,
    this.maximumAreaSqFt,
    required this.amount,
  });

  final int minimumAreaSqFt;
  final int? maximumAreaSqFt;
  final double amount;

  bool appliesTo(int area) =>
      area >= minimumAreaSqFt &&
      (maximumAreaSqFt == null || area <= maximumAreaSqFt!);
}

class SocietyRepository extends ChangeNotifier {
  SocietyRepository() {
    _initializeData();
  }

  // Active Role and Current Demo Resident Flat
  UserRole _currentRole = UserRole.resident;
  String _currentResidentFlatNumber = 'A-402';

  UserRole get currentRole => _currentRole;
  String get currentResidentFlatNumber => _currentResidentFlatNumber;

  void setRole(UserRole role) {
    _currentRole = role;
    notifyListeners();
  }

  void setResidentFlat(String flatNumber) {
    _currentResidentFlatNumber = flatNumber;
    notifyListeners();
  }

  // Society Info
  late final SocietyModel society;

  // Master Lists
  final List<FlatModel> _flats = [];
  final List<BillModel> _bills = [];
  final List<PaymentModel> _payments = [];
  final List<OfflineSubmissionModel> _offlineSubmissions = [];
  final List<ReceiptModel> _receipts = [];
  final List<SocietyNotificationModel> _notifications = [];
  final Map<String, double> _maintenanceRates = {'1BHK': 2000, '2BHK': 2800};
  final Map<String, double> _flatMaintenanceOverrides = {};
  final Map<String, double> _parkingOverrides = {};
  List<AreaMaintenanceRate> _areaMaintenanceRates = [];
  double _defaultMaintenanceRate = 3000;
  double _parkingMaintenanceRate = 500;

  List<FlatModel> get flats => List.unmodifiable(_flats);
  List<BillModel> get bills => List.unmodifiable(_bills);
  List<PaymentModel> get payments => List.unmodifiable(_payments);
  List<OfflineSubmissionModel> get offlineSubmissions =>
      List.unmodifiable(_offlineSubmissions);
  List<ReceiptModel> get receipts => List.unmodifiable(_receipts);
  List<SocietyNotificationModel> get notifications =>
      List.unmodifiable(_notifications);
  Map<String, double> get maintenanceRates =>
      Map.unmodifiable(_maintenanceRates);
  Map<String, double> get flatMaintenanceOverrides =>
      Map.unmodifiable(_flatMaintenanceOverrides);
  Map<String, double> get parkingOverrides =>
      Map.unmodifiable(_parkingOverrides);
  List<AreaMaintenanceRate> get areaMaintenanceRates =>
      List.unmodifiable(_areaMaintenanceRates);
  double get defaultMaintenanceRate => _defaultMaintenanceRate;
  double get parkingMaintenanceRate => _parkingMaintenanceRate;

  double maintenanceAmountForFlat(
    FlatModel flat, {
    Map<String, double>? rateOverrides,
  }) {
    final flatOverride =
        _flatMaintenanceOverrides[flat.flatNumber] ?? flat.maintenanceOverride;
    if (flatOverride != null) return flatOverride;

    for (final slab in _areaMaintenanceRates) {
      if (slab.appliesTo(flat.carpetAreaSqFt)) return slab.amount;
    }

    return rateOverrides?[flat.type] ??
        _maintenanceRates[flat.type] ??
        _defaultMaintenanceRate;
  }

  double parkingAmountForFlat(FlatModel flat, {double? rateOverride}) {
    if (!flat.hasParking) return 0;
    return _parkingOverrides[flat.flatNumber] ??
        flat.parkingMaintenanceOverride ??
        rateOverride ??
        _parkingMaintenanceRate;
  }

  void saveMaintenanceConfiguration({
    required Map<String, double> ratesByType,
    required double defaultRate,
    required List<AreaMaintenanceRate> areaRates,
    required double parkingRate,
    required String flatNumber,
    required double? flatMaintenanceOverride,
    required double? flatParkingOverride,
  }) {
    final flat = _flats.firstWhere(
      (item) => item.flatNumber == flatNumber,
      orElse: () => throw ArgumentError.value(flatNumber, 'flatNumber'),
    );
    if (!defaultRate.isFinite ||
        !parkingRate.isFinite ||
        defaultRate < 0 ||
        parkingRate < 0 ||
        ratesByType.values.any((rate) => !rate.isFinite || rate < 0) ||
        areaRates.any(
          (slab) =>
              slab.minimumAreaSqFt < 0 ||
              (slab.maximumAreaSqFt != null &&
                  slab.maximumAreaSqFt! < slab.minimumAreaSqFt) ||
              !slab.amount.isFinite ||
              slab.amount < 0,
        ) ||
        (flatMaintenanceOverride != null &&
            (!flatMaintenanceOverride.isFinite ||
                flatMaintenanceOverride < 0)) ||
        (flatParkingOverride != null &&
            (!flatParkingOverride.isFinite || flatParkingOverride < 0))) {
      throw ArgumentError('Maintenance amounts and area ranges must be valid.');
    }
    final sortedAreaRates = List.of(areaRates)
      ..sort((a, b) => a.minimumAreaSqFt.compareTo(b.minimumAreaSqFt));
    for (var index = 1; index < sortedAreaRates.length; index++) {
      final previous = sortedAreaRates[index - 1];
      final current = sortedAreaRates[index];
      if (previous.maximumAreaSqFt == null ||
          current.minimumAreaSqFt <= previous.maximumAreaSqFt!) {
        throw ArgumentError('Area maintenance ranges cannot overlap.');
      }
    }

    _maintenanceRates
      ..clear()
      ..addAll(ratesByType);
    _defaultMaintenanceRate = defaultRate;
    _areaMaintenanceRates = sortedAreaRates;
    _parkingMaintenanceRate = parkingRate;

    if (flatMaintenanceOverride == null) {
      _flatMaintenanceOverrides.remove(flatNumber);
    } else {
      _flatMaintenanceOverrides[flatNumber] = flatMaintenanceOverride;
    }
    if (flatParkingOverride == null) {
      _parkingOverrides.remove(flatNumber);
    } else {
      _parkingOverrides[flatNumber] = flatParkingOverride;
    }
    flat.maintenanceOverride = flatMaintenanceOverride;
    flat.parkingMaintenanceOverride = flatParkingOverride;
    notifyListeners();
  }

  // -------------------------------------------------------------
  // INITIALIZATION WITH REALISTIC DUMMY DATA (~140 FLATS)
  // -------------------------------------------------------------
  void _initializeData() {
    society = const SocietyModel(
      name: 'Greenfield Heights Co-operative Housing Society Ltd.',
      registrationNumber: 'MAH/MUM/HSG/2018/14290',
      address: 'Plot 12-14, Sector 19, Palm Beach Road, Navi Mumbai - 400705',
      bankName: 'HDFC Bank Ltd.',
      bankAccountNumber: '50200084920194',
      ifscCode: 'HDFC0001248',
      upiId: 'greenfield.society@hdfcbank',
      treasurerName: 'Vikram Mehta (Flat B-101)',
      secretaryName: 'Anita Desai (Flat C-303)',
      totalFlats: 140,
    );

    _generateFlats();
    _generateSeedBillsAndPayments();
    _generateSeedNotifications();
  }

  void _generateFlats() {
    final firstNames = [
      'Rahul',
      'Vikram',
      'Anita',
      'Sunita',
      'Rajesh',
      'Priya',
      'Amit',
      'Rohan',
      'Deepa',
      'Arvind',
      'Kavita',
      'Suresh',
      'Manish',
      'Neha',
      'Pooja',
      'Sanjay',
      'Alok',
      'Sneha',
      'Meera',
      'Ramesh',
      'Swati',
      'Gaurav',
      'Divya',
      'Anand',
      'Shweta',
      'Nikhil',
      'Tanvi',
      'Abhishek',
      'Kiran',
      'Preeti',
      'Kunal',
      'Jyoti',
      'Tarun',
      'Ananya',
      'Varun',
    ];

    final lastNames = [
      'Sharma',
      'Mehta',
      'Desai',
      'Patel',
      'Gupta',
      'Iyer',
      'Joshi',
      'Verma',
      'Nair',
      'Rao',
      'Shah',
      'Menon',
      'Kulkarni',
      'Bhat',
      'Reddy',
      'Agarwal',
      'Chopra',
      'Malhotra',
      'Bose',
      'Pandey',
      'Shinde',
      'Jadhav',
      'Pawar',
      'Mishra',
      'Trivedi',
    ];

    final wings = ['A', 'B', 'C', 'D'];
    int nameIndex = 0;

    for (final wing in wings) {
      for (int floor = 1; floor <= 7; floor++) {
        for (int flatSeq = 1; flatSeq <= 5; flatSeq++) {
          final flatNumber = '$wing-${floor}0$flatSeq';
          final id = 'flat_${wing.toLowerCase()}_${floor}0$flatSeq';

          // Fixed designations for demo users
          String residentName;
          if (flatNumber == 'A-402') {
            residentName = 'Rahul Sharma';
          } else if (flatNumber == 'B-101') {
            residentName = 'Vikram Mehta';
          } else if (flatNumber == 'C-303') {
            residentName = 'Anita Desai';
          } else {
            residentName =
                '${firstNames[nameIndex % firstNames.length]} ${lastNames[(nameIndex * 3) % lastNames.length]}';
            nameIndex++;
          }

          final is1BHK = flatSeq == 5;
          final type = is1BHK ? '1BHK' : '2BHK';
          final carpetArea = is1BHK
              ? 570 + floor * 15
              : 780 + floor * 20 + flatSeq * 5;
          final hasParking = is1BHK ? floor.isEven : (floor + flatSeq) % 4 != 0;
          final parkingSlot = hasParking ? 'P-$wing-${floor}0$flatSeq' : '';

          _flats.add(
            FlatModel(
              id: id,
              flatNumber: flatNumber,
              wing: wing,
              floor: floor,
              type: type,
              carpetAreaSqFt: carpetArea,
              residentName: residentName,
              contactPhone: '+91 98${(20000000 + nameIndex * 137) % 99999999}',
              contactEmail:
                  '${residentName.toLowerCase().replaceAll(' ', '.')}@example.com',
              occupancyStatus: (floor == 3 && flatSeq == 2)
                  ? 'Tenant'
                  : 'Owner Occupied',
              parkingSlot: parkingSlot,
              currentDue: 0.0,
              paymentStatus: 'paid',
            ),
          );
        }
      }
    }
  }

  void _generateSeedBillsAndPayments() {
    final now = DateTime.now();
    final issueDate = DateTime(now.year, now.month, 1);
    final dueDate = DateTime(now.year, now.month, 15);
    final currentMonth = AppFormatters.formatDate(issueDate).substring(3);
    final lastDay = DateTime(now.year, now.month + 1, 0).day;
    final billingPeriod = '01 $currentMonth - $lastDay $currentMonth';
    final isPastDue = dueDate.isBefore(DateTime(now.year, now.month, now.day));

    for (int i = 0; i < _flats.length; i++) {
      final flat = _flats[i];
      final maint = maintenanceAmountForFlat(flat);
      final water = 400.0;
      final sinking = 500.0;
      final repair = 300.0;
      final parking = parkingAmountForFlat(flat);
      final total = maint + water + sinking + repair + parking;

      final billId = 'bill_current_${flat.id}';
      final billNo =
          'SE-${now.year}-${now.month.toString().padLeft(2, '0')}-${(i + 1).toString().padLeft(3, '0')}';

      String status;
      DateTime? paidDate;
      String? paymentRef;
      String? receiptId;
      String? parkingReceiptId;

      if (flat.flatNumber == 'A-402') {
        status = isPastDue ? 'overdue' : 'unpaid';
        flat.currentDue = total;
        flat.paymentStatus = status;
      } else if (flat.flatNumber == 'A-203' ||
          flat.flatNumber == 'B-304' ||
          flat.flatNumber == 'C-102') {
        status = 'pending_verification';
        flat.currentDue = total;
        flat.paymentStatus = 'pending_verification';
      } else if (i % 5 == 0) {
        status = isPastDue ? 'overdue' : 'unpaid';
        flat.currentDue = total;
        flat.paymentStatus = status;
      } else {
        status = 'paid';
        paidDate = DateTime(now.year, now.month, 1 + (i % now.day));
        paymentRef =
            'UPI/${now.year}${now.month.toString().padLeft(2, '0')}${paidDate.day.toString().padLeft(2, '0')}/${100000 + i * 47}';
        receiptId = 'rec_current_${flat.id}';
        parkingReceiptId = flat.hasParking
            ? 'rec_current_parking_${flat.id}'
            : null;
        flat.currentDue = 0.0;
        flat.paymentStatus = 'paid';

        // Add receipt for paid flat
        _receipts.add(
          ReceiptModel(
            id: receiptId,
            receiptNumber:
                'REC-${now.year}-${now.month.toString().padLeft(2, '0')}-${(i + 1).toString().padLeft(3, '0')}',
            billId: billId,
            billNumber: billNo,
            paymentId: 'pay_current_${flat.id}',
            flatNumber: flat.flatNumber,
            residentName: flat.residentName,
            amount: total - parking,
            amountInWords: AppFormatters.numberToWords(total - parking),
            date: paidDate,
            paymentMode: 'UPI AutoPay',
            referenceNumber: paymentRef,
            billingPeriod: billingPeriod,
            chargesBreakdown: {
              'Society Maintenance': maint,
              'Water Charges': water,
              'Sinking Fund': sinking,
              'Repair & Maintenance': repair,
            },
          ),
        );
        if (parkingReceiptId != null) {
          _receipts.add(
            ReceiptModel(
              id: parkingReceiptId,
              receiptNumber:
                  'REC-${now.year}-${now.month.toString().padLeft(2, '0')}-P${(i + 1).toString().padLeft(3, '0')}',
              billId: billId,
              billNumber: billNo,
              paymentId: 'pay_current_${flat.id}',
              flatNumber: flat.flatNumber,
              residentName: flat.residentName,
              amount: parking,
              amountInWords: AppFormatters.numberToWords(parking),
              date: paidDate,
              paymentMode: 'UPI AutoPay',
              referenceNumber: paymentRef,
              billingPeriod: billingPeriod,
              chargesBreakdown: {'Parking Maintenance': parking},
              receiptType: 'parking',
              parkingNumber: flat.parkingSlot,
            ),
          );
        }

        _payments.add(
          PaymentModel(
            id: 'pay_current_${flat.id}',
            billId: billId,
            flatNumber: flat.flatNumber,
            residentName: flat.residentName,
            amount: total,
            date: paidDate,
            method: 'UPI',
            referenceNumber: paymentRef,
            status: 'completed',
            isOffline: false,
            receiptId: receiptId,
          ),
        );
      }

      _bills.add(
        BillModel(
          id: billId,
          billNumber: billNo,
          flatId: flat.id,
          flatNumber: flat.flatNumber,
          residentName: flat.residentName,
          month: currentMonth,
          billingPeriod: billingPeriod,
          issueDate: issueDate,
          dueDate: dueDate,
          maintenanceCharges: maint,
          waterCharges: water,
          sinkingFund: sinking,
          repairFund: repair,
          parkingCharges: parking,
          lateFee: status == 'overdue' ? 200 : 0,
          totalAmount: total + (status == 'overdue' ? 200 : 0),
          status: status,
          paidDate: paidDate,
          paymentRef: paymentRef,
          receiptId: receiptId,
          parkingReceiptId: parkingReceiptId,
        ),
      );
      _refreshFlatFinancialStatus(flat.flatNumber);
    }

    FlatModel flatFor(String flatNumber) =>
        _flats.firstWhere((flat) => flat.flatNumber == flatNumber);
    BillModel billFor(String flatNumber) =>
        _bills.firstWhere((bill) => bill.flatNumber == flatNumber);
    final pendingPaymentDate = DateTime(
      now.year,
      now.month,
      now.day > 1 ? now.day - 1 : 1,
    );

    _offlineSubmissions.addAll([
      OfflineSubmissionModel(
        id: 'sub_a203',
        billId: 'bill_current_flat_a_203',
        flatNumber: 'A-203',
        residentName: flatFor('A-203').residentName,
        amount: billFor('A-203').totalAmount,
        paymentMethod: 'NEFT / RTGS',
        referenceNumber: 'NEFT9201847192',
        paymentDate: pendingPaymentDate,
        submissionDate: now.subtract(const Duration(minutes: 30)),
        status: 'pending_verification',
        notes: 'Transferred via HDFC NetBanking. Please verify and approve.',
      ),
      OfflineSubmissionModel(
        id: 'sub_b304',
        billId: 'bill_current_flat_b_304',
        flatNumber: 'B-304',
        residentName: flatFor('B-304').residentName,
        amount: billFor('B-304').totalAmount,
        paymentMethod: 'Cheque',
        referenceNumber: 'CHQ-882019',
        paymentDate: pendingPaymentDate,
        submissionDate: now.subtract(const Duration(minutes: 20)),
        status: 'pending_verification',
        notes: 'Dropped cheque at society manager desk on 9th.',
      ),
      OfflineSubmissionModel(
        id: 'sub_c102',
        billId: 'bill_current_flat_c_102',
        flatNumber: 'C-102',
        residentName: flatFor('C-102').residentName,
        amount: billFor('C-102').totalAmount,
        paymentMethod: 'UPI Transfer',
        referenceNumber:
            'UPI/DEMO/${AppFormatters.formatDate(pendingPaymentDate)}',
        paymentDate: pendingPaymentDate,
        submissionDate: now.subtract(const Duration(minutes: 10)),
        status: 'pending_verification',
        notes: 'Paid via Google Pay directly to society QR.',
      ),
    ]);

    // Also add payments corresponding to these pending submissions
    for (final sub in _offlineSubmissions) {
      _payments.add(
        PaymentModel(
          id: 'pay_${sub.id}',
          billId: sub.billId,
          flatNumber: sub.flatNumber,
          residentName: sub.residentName,
          amount: sub.amount,
          date: sub.paymentDate,
          method: sub.paymentMethod,
          referenceNumber: sub.referenceNumber,
          status: 'pending_verification',
          isOffline: true,
          notes: sub.notes,
        ),
      );
    }

    final overdueFlatNumbers = [
      'A-105',
      'B-204',
      'C-305',
      'D-104',
      'A-601',
      'C-205',
      'D-102',
    ];
    final overdueMonth = DateTime(now.year, now.month - 1, 1);
    final overdueMonthLabel = AppFormatters.formatDate(
      overdueMonth,
    ).substring(3);
    final overdueLastDay = DateTime(
      overdueMonth.year,
      overdueMonth.month + 1,
      0,
    ).day;
    final overduePeriod =
        '01 $overdueMonthLabel - $overdueLastDay $overdueMonthLabel';
    for (var index = 0; index < overdueFlatNumbers.length; index++) {
      final flat = flatFor(overdueFlatNumbers[index]);
      final maintenance = maintenanceAmountForFlat(flat);
      final parking = parkingAmountForFlat(flat);
      const lateFee = 200.0;
      final total = maintenance + 400 + 500 + 300 + parking + lateFee;
      _bills.add(
        BillModel(
          id: 'bill_overdue_${flat.id}',
          billNumber:
              'SE-${overdueMonth.year}-${overdueMonth.month.toString().padLeft(2, '0')}-O${(index + 1).toString().padLeft(2, '0')}',
          flatId: flat.id,
          flatNumber: flat.flatNumber,
          residentName: flat.residentName,
          month: overdueMonthLabel,
          billingPeriod: overduePeriod,
          issueDate: overdueMonth,
          dueDate: DateTime(overdueMonth.year, overdueMonth.month, 15),
          maintenanceCharges: maintenance,
          waterCharges: 400,
          sinkingFund: 500,
          repairFund: 300,
          parkingCharges: parking,
          lateFee: lateFee,
          totalAmount: total,
          status: 'overdue',
        ),
      );
      _refreshFlatFinancialStatus(flat.flatNumber);
    }

    final residentFlat = flatFor('A-402');
    final maintenance = maintenanceAmountForFlat(residentFlat);
    final parking = parkingAmountForFlat(residentFlat);
    final historicalAmount = maintenance + 400 + 500 + 300 + parking;
    final paymentDetails = [
      ('UPI', 'UPI/DEMO/948201'),
      ('Net Banking', 'DEMO-NET-9920145'),
      ('Cheque', 'DEMO-CHQ-448201'),
    ];

    for (var offset = 1; offset <= paymentDetails.length; offset++) {
      final pastMonth = DateTime(now.year, now.month - offset, 1);
      final monthLabel = AppFormatters.formatDate(pastMonth).substring(3);
      final lastDay = DateTime(pastMonth.year, pastMonth.month + 1, 0).day;
      final period = '01 $monthLabel - $lastDay $monthLabel';
      final paidDate = DateTime(pastMonth.year, pastMonth.month, 8);
      final (method, reference) = paymentDetails[offset - 1];
      final monthKey =
          '${pastMonth.year}_${pastMonth.month.toString().padLeft(2, '0')}';
      final billId = 'bill_past_${monthKey}_a402';
      final receiptId = 'rec_past_${monthKey}_a402';
      final parkingReceiptId = '${receiptId}_parking';
      final billNo =
          'SE-${pastMonth.year}-${pastMonth.month.toString().padLeft(2, '0')}-042';
      final receiptNo =
          'REC-${pastMonth.year}-${pastMonth.month.toString().padLeft(2, '0')}-042';

      _bills.add(
        BillModel(
          id: billId,
          billNumber: billNo,
          flatId: residentFlat.id,
          flatNumber: residentFlat.flatNumber,
          residentName: residentFlat.residentName,
          month: monthLabel,
          billingPeriod: period,
          issueDate: pastMonth,
          dueDate: DateTime(pastMonth.year, pastMonth.month, 15),
          maintenanceCharges: maintenance,
          waterCharges: 400,
          sinkingFund: 500,
          repairFund: 300,
          parkingCharges: parking,
          totalAmount: historicalAmount,
          status: 'paid',
          paidDate: paidDate,
          paymentRef: reference,
          receiptId: receiptId,
          parkingReceiptId: parkingReceiptId,
        ),
      );
      _payments.add(
        PaymentModel(
          id: 'pay_past_${monthKey}_a402',
          billId: billId,
          flatNumber: residentFlat.flatNumber,
          residentName: residentFlat.residentName,
          amount: historicalAmount,
          date: paidDate,
          method: method,
          referenceNumber: reference,
          status: 'completed',
          isOffline: method == 'Cheque',
          receiptId: receiptId,
        ),
      );
      _receipts.add(
        ReceiptModel(
          id: receiptId,
          receiptNumber: receiptNo,
          billId: billId,
          billNumber: billNo,
          paymentId: 'pay_past_${monthKey}_a402',
          flatNumber: residentFlat.flatNumber,
          residentName: residentFlat.residentName,
          amount: historicalAmount - parking,
          amountInWords: AppFormatters.numberToWords(
            historicalAmount - parking,
          ),
          date: paidDate,
          paymentMode: method,
          referenceNumber: reference,
          billingPeriod: period,
          chargesBreakdown: {
            'Society Maintenance': maintenance,
            'Water Charges': 400,
            'Sinking Fund': 500,
            'Repair & Maintenance': 300,
          },
        ),
      );
      _receipts.add(
        ReceiptModel(
          id: parkingReceiptId,
          receiptNumber: '$receiptNo-P',
          billId: billId,
          billNumber: billNo,
          paymentId: 'pay_past_${monthKey}_a402',
          flatNumber: residentFlat.flatNumber,
          residentName: residentFlat.residentName,
          amount: parking,
          amountInWords: AppFormatters.numberToWords(parking),
          date: paidDate,
          paymentMode: method,
          referenceNumber: reference,
          billingPeriod: period,
          chargesBreakdown: {'Parking Maintenance': parking},
          receiptType: 'parking',
          parkingNumber: residentFlat.parkingSlot,
        ),
      );
    }
  }

  void _generateSeedNotifications() {
    final now = DateTime.now();
    final residentBill = _bills.firstWhere(
      (bill) => bill.flatNumber == 'A-402',
    );
    final previousResidentBill = _bills.firstWhere(
      (bill) => bill.id.startsWith('bill_past_'),
    );
    final previousResidentReceipt = _receipts.firstWhere(
      (receipt) => receipt.id == previousResidentBill.receiptId,
    );
    final meetingDate = DateTime(now.year, now.month + 1, 15);
    _notifications.addAll([
      SocietyNotificationModel(
        id: 'notif_1',
        title: 'Maintenance Bill Generated',
        message:
            'Maintenance bill for ${residentBill.month} of ${AppFormatters.formatCurrency(residentBill.totalAmount)} is due on ${AppFormatters.formatDate(residentBill.dueDate)}.',
        timestamp: now.subtract(const Duration(hours: 1)),
        category: 'billing',
        targetRole: 'resident',
      ),
      SocietyNotificationModel(
        id: 'notif_2',
        title: '3 Offline Payments Pending Verification',
        message:
            'A-203, B-304, and C-102 have submitted offline payments requiring review.',
        timestamp: now.subtract(const Duration(minutes: 30)),
        category: 'verification',
        targetRole: 'treasurer',
      ),
      SocietyNotificationModel(
        id: 'notif_3',
        title: 'Annual General Meeting (AGM) Notice',
        message:
            'The next society meeting is scheduled for ${AppFormatters.formatDate(meetingDate)} at 10:30 AM in the Society Clubhouse.',
        timestamp: now.subtract(const Duration(minutes: 20)),
        category: 'general',
        targetRole: 'all',
      ),
      SocietyNotificationModel(
        id: 'notif_4',
        title: 'Scheduled Water Tank Cleaning',
        message:
            'Overhead water tank cleaning is scheduled for ${AppFormatters.formatDate(meetingDate)} between 10 AM and 2 PM.',
        timestamp: now.subtract(const Duration(minutes: 10)),
        category: 'general',
        targetRole: 'all',
      ),
      SocietyNotificationModel(
        id: 'notif_5',
        title: '${previousResidentBill.month} Payment Acknowledged',
        message:
            'Your payment of ${AppFormatters.formatCurrency(previousResidentBill.totalAmount)} for ${previousResidentBill.month} has been cleared. Receipt ${previousResidentReceipt.receiptNumber} is available.',
        timestamp: previousResidentBill.paidDate ?? now,
        category: 'payment',
        isRead: true,
        targetRole: 'resident',
      ),
    ]);
  }

  // -------------------------------------------------------------
  // RESIDENT WORKFLOW ACTIONS
  // -------------------------------------------------------------

  /// Submits an offline payment (NEFT, Cheque, Cash, UPI Transfer).
  /// Updates submission to pending_verification and bill status to pending_verification.
  /// Does NOT create any confirmed receipt.
  void submitOfflinePayment({
    required String billId,
    required String paymentMethod,
    required String referenceNumber,
    required DateTime paymentDate,
    required double amount,
    String? notes,
  }) {
    final billIndex = _bills.indexWhere((b) => b.id == billId);
    if (billIndex == -1) {
      throw StateError('Bill $billId was not found.');
    }

    final bill = _bills[billIndex];
    if (bill.status != 'unpaid' && bill.status != 'overdue') {
      throw StateError('This bill is not payable in its current state.');
    }
    if (!amount.isFinite || (amount - bill.totalAmount).abs() > 0.01) {
      throw ArgumentError('Offline payment amount must match the bill total.');
    }
    if (paymentDate.isAfter(DateTime.now())) {
      throw ArgumentError('Payment date cannot be in the future.');
    }
    final subId = 'sub_${DateTime.now().millisecondsSinceEpoch}';

    final submission = OfflineSubmissionModel(
      id: subId,
      billId: bill.id,
      flatNumber: bill.flatNumber,
      residentName: bill.residentName,
      amount: amount,
      paymentMethod: paymentMethod,
      referenceNumber: referenceNumber,
      paymentDate: paymentDate,
      submissionDate: DateTime.now(),
      status: 'pending_verification',
      notes: notes,
    );

    _offlineSubmissions.insert(0, submission);

    // Update bill
    _bills[billIndex] = bill.copyWith(status: 'pending_verification');

    _refreshFlatFinancialStatus(bill.flatNumber);

    // Add payment record
    _payments.insert(
      0,
      PaymentModel(
        id: 'pay_$subId',
        billId: bill.id,
        flatNumber: bill.flatNumber,
        residentName: bill.residentName,
        amount: amount,
        date: paymentDate,
        method: paymentMethod,
        referenceNumber: referenceNumber,
        status: 'pending_verification',
        isOffline: true,
        notes: notes,
      ),
    );

    // Add notifications
    _notifications.insert(
      0,
      SocietyNotificationModel(
        id: 'notif_${DateTime.now().millisecondsSinceEpoch}',
        title: 'Offline Payment Submitted',
        message:
            'Your payment of ${AppFormatters.formatCurrency(amount)} via $paymentMethod (Ref: $referenceNumber) is pending treasurer verification.',
        timestamp: DateTime.now(),
        category: 'payment',
        targetRole: 'resident',
      ),
    );

    _notifications.insert(
      0,
      SocietyNotificationModel(
        id: 'notif_tr_${DateTime.now().millisecondsSinceEpoch}',
        title: 'New Offline Payment for Verification',
        message:
            'Flat ${bill.flatNumber} (${bill.residentName}) submitted ${AppFormatters.formatCurrency(amount)} via $paymentMethod.',
        timestamp: DateTime.now(),
        category: 'verification',
        targetRole: 'treasurer',
      ),
    );

    notifyListeners();
  }

  /// Prototype simulation for instant Online Payment (UPI, Card, NetBanking).
  /// Generates confirmed receipt immediately.
  void payBillOnline({
    required String billId,
    required String method,
    required String transactionRef,
  }) {
    final billIndex = _bills.indexWhere((b) => b.id == billId);
    if (billIndex == -1) {
      throw StateError('Bill $billId was not found.');
    }

    final bill = _bills[billIndex];
    if (bill.status != 'unpaid' && bill.status != 'overdue') {
      throw StateError('This bill is not payable in its current state.');
    }

    final now = DateTime.now();
    final payId = 'pay_online_${now.millisecondsSinceEpoch}';
    final maintenanceReceiptId =
        'rec_maintenance_${now.millisecondsSinceEpoch}';
    final parkingReceiptId = bill.parkingCharges > 0
        ? 'rec_parking_${now.millisecondsSinceEpoch}'
        : null;
    final maintenanceReceiptNumber =
        'REC-${now.year}-${now.month.toString().padLeft(2, '0')}-${(_receipts.length + 1).toString().padLeft(3, '0')}';
    final parkingReceiptNumber = parkingReceiptId == null
        ? null
        : 'REC-${now.year}-${now.month.toString().padLeft(2, '0')}-${(_receipts.length + 2).toString().padLeft(3, '0')}';
    final maintenanceAmount = bill.totalAmount - bill.parkingCharges;

    final maintenanceReceipt = ReceiptModel(
      id: maintenanceReceiptId,
      receiptNumber: maintenanceReceiptNumber,
      billId: bill.id,
      billNumber: bill.billNumber,
      paymentId: payId,
      flatNumber: bill.flatNumber,
      residentName: bill.residentName,
      amount: maintenanceAmount,
      amountInWords: AppFormatters.numberToWords(maintenanceAmount),
      date: now,
      paymentMode: method,
      referenceNumber: transactionRef,
      billingPeriod: bill.billingPeriod,
      chargesBreakdown: {
        'Society Maintenance': bill.maintenanceCharges,
        'Water Charges': bill.waterCharges,
        'Sinking Fund': bill.sinkingFund,
        'Repair & Maintenance': bill.repairFund,
        if (bill.lateFee > 0) 'Late Payment Fee': bill.lateFee,
      },
    );
    _receipts.insert(0, maintenanceReceipt);

    if (parkingReceiptId != null && parkingReceiptNumber != null) {
      final flat = _flats.firstWhere(
        (item) => item.flatNumber == bill.flatNumber,
      );
      _receipts.insert(
        0,
        ReceiptModel(
          id: parkingReceiptId,
          receiptNumber: parkingReceiptNumber,
          billId: bill.id,
          billNumber: bill.billNumber,
          paymentId: payId,
          flatNumber: bill.flatNumber,
          residentName: bill.residentName,
          amount: bill.parkingCharges,
          amountInWords: AppFormatters.numberToWords(bill.parkingCharges),
          date: now,
          paymentMode: method,
          referenceNumber: transactionRef,
          billingPeriod: bill.billingPeriod,
          chargesBreakdown: {'Parking Maintenance': bill.parkingCharges},
          receiptType: 'parking',
          parkingNumber: flat.parkingSlot,
        ),
      );
    }

    // Update bill
    _bills[billIndex] = bill.copyWith(
      status: 'paid',
      paidDate: now,
      paymentRef: transactionRef,
      receiptId: maintenanceReceiptId,
      parkingReceiptId: parkingReceiptId,
    );

    _refreshFlatFinancialStatus(bill.flatNumber);

    // Add payment record
    _payments.insert(
      0,
      PaymentModel(
        id: payId,
        billId: bill.id,
        flatNumber: bill.flatNumber,
        residentName: bill.residentName,
        amount: bill.totalAmount,
        date: now,
        method: method,
        referenceNumber: transactionRef,
        status: 'completed',
        isOffline: false,
        receiptId: maintenanceReceiptId,
      ),
    );

    // Add notification
    _notifications.insert(
      0,
      SocietyNotificationModel(
        id: 'notif_on_${now.millisecondsSinceEpoch}',
        title: 'Payment Successful',
        message:
            'Payment of ${AppFormatters.formatCurrency(bill.totalAmount)} for ${bill.month} received. Separate maintenance and parking receipts generated.',
        timestamp: now,
        category: 'payment',
        targetRole: 'resident',
      ),
    );

    notifyListeners();
  }

  void _refreshFlatFinancialStatus(String flatNumber) {
    final flatIndex = _flats.indexWhere((f) => f.flatNumber == flatNumber);
    if (flatIndex == -1) return;

    final outstandingBills = _bills.where(
      (bill) =>
          bill.flatNumber == flatNumber &&
          (bill.status == 'unpaid' ||
              bill.status == 'overdue' ||
              bill.status == 'pending_verification'),
    );
    final flat = _flats[flatIndex];
    flat.currentDue = outstandingBills.fold(
      0.0,
      (total, bill) => total + bill.totalAmount,
    );
    if (outstandingBills.any((bill) => bill.status == 'pending_verification')) {
      flat.paymentStatus = 'pending_verification';
    } else if (outstandingBills.any((bill) => bill.status == 'overdue')) {
      flat.paymentStatus = 'overdue';
    } else if (outstandingBills.isNotEmpty) {
      flat.paymentStatus = 'unpaid';
    } else {
      flat.paymentStatus = 'paid';
    }
  }

  // -------------------------------------------------------------
  // TREASURER WORKFLOW ACTIONS
  // -------------------------------------------------------------

  /// Approves an offline payment.
  /// Updates local status, marks bill as paid, generates official confirmed receipt.
  void approveOfflinePayment(String submissionId, {String? notes}) {
    final subIndex = _offlineSubmissions.indexWhere(
      (s) => s.id == submissionId,
    );
    if (subIndex == -1) return;

    final submission = _offlineSubmissions[subIndex];
    final now = DateTime.now();

    final billIndex = _bills.indexWhere((b) => b.id == submission.billId);
    final bill = billIndex != -1 ? _bills[billIndex] : null;

    final recId = 'rec_${now.millisecondsSinceEpoch}';
    final recNumber =
        'REC-${now.year}-${now.month.toString().padLeft(2, '0')}-${(_receipts.length + 1).toString().padLeft(3, '0')}';

    // Update submission
    _offlineSubmissions[subIndex] = submission.copyWith(
      status: 'approved',
      reviewedAt: now,
      receiptId: recId,
      notes: notes ?? submission.notes,
    );

    // Create receipt
    if (bill != null) {
      final receipt = ReceiptModel(
        id: recId,
        receiptNumber: recNumber,
        billId: bill.id,
        billNumber: bill.billNumber,
        paymentId: 'pay_${submission.id}',
        flatNumber: submission.flatNumber,
        residentName: submission.residentName,
        amount: submission.amount,
        amountInWords: AppFormatters.numberToWords(submission.amount),
        date: submission.paymentDate,
        paymentMode: submission.paymentMethod,
        referenceNumber: submission.referenceNumber,
        billingPeriod: bill.billingPeriod,
        chargesBreakdown: {
          'Society Maintenance': bill.maintenanceCharges,
          'Water Charges': bill.waterCharges,
          'Sinking Fund': bill.sinkingFund,
          'Repair & Maintenance': bill.repairFund,
          'Parking Charges': bill.parkingCharges,
        },
      );
      _receipts.insert(0, receipt);

      // Update bill
      _bills[billIndex] = bill.copyWith(
        status: 'paid',
        paidDate: submission.paymentDate,
        paymentRef: submission.referenceNumber,
        receiptId: recId,
      );
    }

    // Update payment record
    final payIndex = _payments.indexWhere(
      (p) => p.referenceNumber == submission.referenceNumber,
    );
    if (payIndex != -1) {
      _payments[payIndex] = _payments[payIndex].copyWith(
        status: 'completed',
        receiptId: recId,
      );
    }

    _refreshFlatFinancialStatus(submission.flatNumber);

    // Add notification to resident
    _notifications.insert(
      0,
      SocietyNotificationModel(
        id: 'notif_app_${now.millisecondsSinceEpoch}',
        title: 'Offline Payment Approved!',
        message:
            'Your payment of ${AppFormatters.formatCurrency(submission.amount)} for Flat ${submission.flatNumber} has been verified by the Treasurer. Official Receipt $recNumber is now ready.',
        timestamp: now,
        category: 'payment',
        targetRole: 'resident',
      ),
    );

    notifyListeners();
  }

  /// Rejects an offline payment.
  /// Captures mandatory rejection reason. Bill remains unpaid.
  void rejectOfflinePayment(String submissionId, {required String reason}) {
    final subIndex = _offlineSubmissions.indexWhere(
      (s) => s.id == submissionId,
    );
    if (subIndex == -1) return;

    final submission = _offlineSubmissions[subIndex];
    final now = DateTime.now();

    // Update submission
    _offlineSubmissions[subIndex] = submission.copyWith(
      status: 'rejected',
      rejectionReason: reason,
      reviewedAt: now,
    );

    // Update bill back to unpaid
    final billIndex = _bills.indexWhere((b) => b.id == submission.billId);
    if (billIndex != -1) {
      _bills[billIndex] = _bills[billIndex].copyWith(status: 'unpaid');
    }

    _refreshFlatFinancialStatus(submission.flatNumber);

    // Update payment record
    final payIndex = _payments.indexWhere(
      (p) => p.referenceNumber == submission.referenceNumber,
    );
    if (payIndex != -1) {
      _payments[payIndex] = _payments[payIndex].copyWith(
        status: 'rejected',
        rejectionReason: reason,
      );
    }

    // Notify resident
    _notifications.insert(
      0,
      SocietyNotificationModel(
        id: 'notif_rej_${now.millisecondsSinceEpoch}',
        title: 'Offline Payment Rejected',
        message:
            'Payment of ${AppFormatters.formatCurrency(submission.amount)} for Flat ${submission.flatNumber} could not be verified. Reason: $reason. Please re-submit or contact the committee.',
        timestamp: now,
        category: 'verification',
        targetRole: 'resident',
      ),
    );

    notifyListeners();
  }

  /// Generates new monthly bills for all 140 flats.
  void generateMonthlyBills({
    required String month,
    required DateTime dueDate,
    required double baseRate2BHK,
    required double baseRate1BHK,
    required double sinkingFund,
    required double repairFund,
    required double parkingFee,
  }) {
    if (_bills.any((bill) => bill.month == month)) {
      throw StateError('Bills for $month have already been generated.');
    }
    final inputRates = [
      baseRate1BHK,
      baseRate2BHK,
      sinkingFund,
      repairFund,
      parkingFee,
    ];
    if (inputRates.any((rate) => !rate.isFinite || rate < 0)) {
      throw ArgumentError('Bill rates and charges must be non-negative.');
    }

    final rateOverrides = {'1BHK': baseRate1BHK, '2BHK': baseRate2BHK};
    final now = DateTime.now();
    final issueDate = DateTime(dueDate.year, dueDate.month, 1);
    final expectedMonth = AppFormatters.formatDate(issueDate).substring(3);
    if (month != expectedMonth) {
      throw ArgumentError.value(
        month,
        'month',
        'Must match the due date month.',
      );
    }
    if (dueDate.isBefore(DateTime(now.year, now.month, now.day))) {
      throw ArgumentError('Due date cannot be in the past.');
    }
    final lastDay = DateTime(issueDate.year, issueDate.month + 1, 0).day;
    final period =
        '01 ${AppFormatters.formatDate(issueDate).substring(3)} - $lastDay ${AppFormatters.formatDate(issueDate).substring(3)}';

    for (int i = 0; i < _flats.length; i++) {
      final flat = _flats[i];
      final maint = maintenanceAmountForFlat(
        flat,
        rateOverrides: rateOverrides,
      );
      final water = 400.0;
      final parking = parkingAmountForFlat(flat, rateOverride: parkingFee);
      final total = maint + water + sinkingFund + repairFund + parking;

      final billId =
          'bill_${month.replaceAll(" ", "_").toLowerCase()}_${flat.id}';
      final billNo =
          'SE-${dueDate.year}-${dueDate.month.toString().padLeft(2, '0')}-${(i + 1).toString().padLeft(3, '0')}';

      _bills.insert(
        0,
        BillModel(
          id: billId,
          billNumber: billNo,
          flatId: flat.id,
          flatNumber: flat.flatNumber,
          residentName: flat.residentName,
          month: month,
          billingPeriod: period,
          issueDate: issueDate,
          dueDate: dueDate,
          maintenanceCharges: maint,
          waterCharges: water,
          sinkingFund: sinkingFund,
          repairFund: repairFund,
          parkingCharges: parking,
          totalAmount: total,
          status: 'unpaid',
        ),
      );

      _refreshFlatFinancialStatus(flat.flatNumber);
    }

    _notifications.insert(
      0,
      SocietyNotificationModel(
        id: 'notif_gen_${now.millisecondsSinceEpoch}',
        title: 'Monthly Bills Generated for $month',
        message:
            'Generated bills for all ${_flats.length} flats with category, area, flat and parking rates applied.',
        timestamp: now,
        category: 'billing',
        targetRole: 'all',
      ),
    );

    notifyListeners();
  }

  void markNotificationRead(String id) {
    final index = _notifications.indexWhere((n) => n.id == id);
    if (index != -1) {
      _notifications[index].isRead = true;
      notifyListeners();
    }
  }

  void markAllNotificationsRead() {
    for (final n in _notifications) {
      n.isRead = true;
    }
    notifyListeners();
  }

  // -------------------------------------------------------------
  // GETTERS & ANALYTICS
  // -------------------------------------------------------------

  // Resident Specific
  FlatModel? get currentResidentFlat {
    return _flats.firstWhere(
      (f) => f.flatNumber == _currentResidentFlatNumber,
      orElse: () => _flats.first,
    );
  }

  List<BillModel> get residentBills {
    return _bills
        .where((b) => b.flatNumber == _currentResidentFlatNumber)
        .toList();
  }

  List<PaymentModel> get residentPayments {
    return _payments
        .where((p) => p.flatNumber == _currentResidentFlatNumber)
        .toList();
  }

  List<ReceiptModel> get residentReceipts {
    return _receipts
        .where((r) => r.flatNumber == _currentResidentFlatNumber)
        .toList();
  }

  double get residentOutstandingDues {
    final unpaidBills = residentBills.where(
      (b) =>
          b.status == 'unpaid' ||
          b.status == 'overdue' ||
          b.status == 'pending_verification',
    );
    return unpaidBills.fold(0.0, (sum, b) => sum + b.totalAmount);
  }

  DateTime? get residentNextDueDate {
    final unpaidBills = residentBills.where(
      (b) =>
          b.status == 'unpaid' ||
          b.status == 'overdue' ||
          b.status == 'pending_verification',
    );
    if (unpaidBills.isEmpty) return null;
    return unpaidBills.first.dueDate;
  }

  // Society-wide Analytics (Treasurer & Secretary)
  int get totalFlatsCount => _flats.length;

  int get paidFlatsCount {
    return _flats.where((f) => f.paymentStatus == 'paid').length;
  }

  int get unpaidFlatsCount {
    return _flats
        .where(
          (f) => f.paymentStatus == 'unpaid' || f.paymentStatus == 'overdue',
        )
        .length;
  }

  int get overdueBillCount =>
      _bills.where((bill) => bill.status == 'overdue').length;

  int get pendingVerificationCount {
    return _offlineSubmissions
        .where((s) => s.status == 'pending_verification')
        .length;
  }

  double get totalBilledAmount {
    return _bills.fold(0.0, (sum, b) => sum + b.totalAmount);
  }

  double get totalCollectedAmount {
    return _receipts.fold(0.0, (sum, r) => sum + r.amount);
  }

  double get totalPendingAmount {
    return _flats.fold(0.0, (sum, f) => sum + f.currentDue);
  }

  double get collectionPercentage {
    if (totalBilledAmount == 0) return 0;
    return (totalCollectedAmount / totalBilledAmount * 100).clamp(0, 100);
  }

  Map<String, Map<String, dynamic>> get wingAnalytics {
    final Map<String, Map<String, dynamic>> stats = {};
    for (final wing in ['A', 'B', 'C', 'D']) {
      final wingFlats = _flats.where((f) => f.wing == wing).toList();
      final paid = wingFlats.where((f) => f.paymentStatus == 'paid').length;
      final dues = wingFlats.fold(0.0, (sum, f) => sum + f.currentDue);
      final rate = wingFlats.isEmpty ? 0.0 : (paid / wingFlats.length) * 100;

      stats[wing] = {
        'totalFlats': wingFlats.length,
        'paidCount': paid,
        'unpaidCount': wingFlats.length - paid,
        'totalDues': dues,
        'collectionRate': rate,
      };
    }
    return stats;
  }
}
