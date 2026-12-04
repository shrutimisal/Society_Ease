import 'package:flutter/material.dart';

import '../core/constants/app_constants.dart';
import '../core/utils/currency_formatter.dart';
import 'models/bill_model.dart';
import 'models/flat_model.dart';
import 'models/notification_model.dart';
import 'models/payment_model.dart';
import 'models/receipt_model.dart';
import 'models/society_model.dart';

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

  List<FlatModel> get flats => List.unmodifiable(_flats);
  List<BillModel> get bills => List.unmodifiable(_bills);
  List<PaymentModel> get payments => List.unmodifiable(_payments);
  List<OfflineSubmissionModel> get offlineSubmissions =>
      List.unmodifiable(_offlineSubmissions);
  List<ReceiptModel> get receipts => List.unmodifiable(_receipts);
  List<SocietyNotificationModel> get notifications =>
      List.unmodifiable(_notifications);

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
      'Rahul', 'Vikram', 'Anita', 'Sunita', 'Rajesh', 'Priya', 'Amit',
      'Rohan', 'Deepa', 'Arvind', 'Kavita', 'Suresh', 'Manish', 'Neha',
      'Pooja', 'Sanjay', 'Alok', 'Sneha', 'Meera', 'Ramesh', 'Swati',
      'Gaurav', 'Divya', 'Anand', 'Shweta', 'Nikhil', 'Tanvi', 'Abhishek',
      'Kiran', 'Preeti', 'Kunal', 'Jyoti', 'Tarun', 'Ananya', 'Varun',
    ];

    final lastNames = [
      'Sharma', 'Mehta', 'Desai', 'Patel', 'Gupta', 'Iyer', 'Joshi',
      'Verma', 'Nair', 'Rao', 'Shah', 'Menon', 'Kulkarni', 'Bhat',
      'Reddy', 'Agarwal', 'Chopra', 'Malhotra', 'Bose', 'Pandey',
      'Shinde', 'Jadhav', 'Pawar', 'Mishra', 'Trivedi',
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

          final is3BHK = flatSeq == 3 || flatSeq == 4;
          final is1BHK = flatSeq == 5;
          final type = is3BHK ? '3BHK' : (is1BHK ? '1BHK' : '2BHK');
          final carpetArea = is3BHK ? 1150 : (is1BHK ? 600 : 850);
          final parkingSlot = 'P-$wing${floor * 10 + flatSeq}';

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
              occupancyStatus:
                  (floor == 3 && flatSeq == 2) ? 'Tenant' : 'Owner Occupied',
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
    final issueNov = DateTime(now.year, now.month, 1);
    final dueNov = DateTime(now.year, now.month, 15);

    // Bill cycles for current month
    for (int i = 0; i < _flats.length; i++) {
      final flat = _flats[i];
      final is3BHK = flat.type == '3BHK';
      final is1BHK = flat.type == '1BHK';

      final maint = is3BHK ? 3500.0 : (is1BHK ? 2000.0 : 2800.0);
      final water = 400.0;
      final sinking = 500.0;
      final repair = 300.0;
      final parking = 500.0;
      final total = maint + water + sinking + repair + parking;

      final billId = 'bill_nov_${flat.id}';
      final billNo =
          'SE-${now.year}-${now.month.toString().padLeft(2, '0')}-${(i + 1).toString().padLeft(3, '0')}';

      // Status distribution:
      // A-402: Unpaid (Our demo resident)
      // A-203, B-304, C-102: Pending Offline Verification
      // Next ~30 flats: Unpaid or overdue
      // The rest: Paid
      String status;
      DateTime? paidDate;
      String? paymentRef;
      String? receiptId;

      if (flat.flatNumber == 'A-402') {
        status = 'unpaid';
        flat.currentDue = total;
        flat.paymentStatus = 'unpaid';
      } else if (flat.flatNumber == 'A-203' ||
          flat.flatNumber == 'B-304' ||
          flat.flatNumber == 'C-102') {
        status = 'pending_verification';
        flat.currentDue = total;
        flat.paymentStatus = 'pending_verification';
      } else if (i % 5 == 0) {
        status = 'unpaid';
        flat.currentDue = total;
        flat.paymentStatus = 'unpaid';
      } else if (i % 17 == 0) {
        status = 'overdue';
        flat.currentDue = total + 200; // includes late fee
        flat.paymentStatus = 'overdue';
      } else {
        status = 'paid';
        paidDate = DateTime(now.year, now.month, 7 + (i % 5));
        paymentRef = 'UPI/${now.year}${now.month}08/${100000 + i * 47}';
        receiptId = 'rec_nov_${flat.id}';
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
            paymentId: 'pay_nov_${flat.id}',
            flatNumber: flat.flatNumber,
            residentName: flat.residentName,
            amount: total,
            amountInWords: AppFormatters.numberToWords(total),
            date: paidDate,
            paymentMode: 'UPI AutoPay',
            referenceNumber: paymentRef,
            billingPeriod:
                '01 ${AppFormatters.formatDate(issueNov).substring(3)} - 30 ${AppFormatters.formatDate(issueNov).substring(3)}',
            chargesBreakdown: {
              'Society Maintenance': maint,
              'Water Charges': water,
              'Sinking Fund': sinking,
              'Repair & Maintenance': repair,
              'Parking Charges': parking,
            },
          ),
        );

        _payments.add(
          PaymentModel(
            id: 'pay_nov_${flat.id}',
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
          month: 'November ${now.year}',
          billingPeriod:
              '01 ${AppFormatters.formatDate(issueNov).substring(3)} - 30 ${AppFormatters.formatDate(issueNov).substring(3)}',
          issueDate: issueNov,
          dueDate: dueNov,
          maintenanceCharges: maint,
          waterCharges: water,
          sinkingFund: sinking,
          repairFund: repair,
          parkingCharges: parking,
          lateFee: status == 'overdue' ? 200.0 : 0.0,
          totalAmount: status == 'overdue' ? total + 200.0 : total,
          status: status,
          paidDate: paidDate,
          paymentRef: paymentRef,
          receiptId: receiptId,
        ),
      );
    }

    // Add 3 Pending Offline Submissions for Treasurer Verification testing
    _offlineSubmissions.addAll([
      OfflineSubmissionModel(
        id: 'sub_a203',
        billId: 'bill_nov_flat_a_203',
        flatNumber: 'A-203',
        residentName: 'Rajesh Gupta',
        amount: 4500.0,
        paymentMethod: 'NEFT / RTGS',
        referenceNumber: 'NEFT9201847192',
        paymentDate: DateTime(now.year, now.month, 10),
        submissionDate: DateTime(now.year, now.month, 11, 14, 30),
        status: 'pending_verification',
        notes: 'Transferred via HDFC NetBanking. Please verify and approve.',
      ),
      OfflineSubmissionModel(
        id: 'sub_b304',
        billId: 'bill_nov_flat_b_304',
        flatNumber: 'B-304',
        residentName: 'Priya Iyer',
        amount: 5200.0,
        paymentMethod: 'Cheque',
        referenceNumber: 'CHQ-882019',
        paymentDate: DateTime(now.year, now.month, 9),
        submissionDate: DateTime(now.year, now.month, 10, 11, 15),
        status: 'pending_verification',
        notes: 'Dropped cheque at society manager desk on 9th.',
      ),
      OfflineSubmissionModel(
        id: 'sub_c102',
        billId: 'bill_nov_flat_c_102',
        flatNumber: 'C-102',
        residentName: 'Suresh Menon',
        amount: 4500.0,
        paymentMethod: 'UPI Transfer',
        referenceNumber: 'UPI/20261110/11829',
        paymentDate: DateTime(now.year, now.month, 12),
        submissionDate: DateTime(now.year, now.month, 12, 18, 45),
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

    // Historical Bills and Receipts for demo resident A-402 (Rahul Sharma)
    final pastMonths = [
      {'name': 'October ${now.year}', 'month': 10, 'day': 8, 'ref': 'UPI/20261008/948201', 'method': 'UPI'},
      {'name': 'September ${now.year}', 'month': 9, 'day': 5, 'ref': 'HDFC/NET/9920145', 'method': 'Net Banking'},
      {'name': 'August ${now.year}', 'month': 8, 'day': 10, 'ref': 'CHQ-448201', 'method': 'Cheque'},
    ];

    for (final pm in pastMonths) {
      final m = pm['month'] as int;
      final d = pm['day'] as int;
      final pDate = DateTime(now.year, m, d);
      final bId = 'bill_past_${m}_a402';
      final rId = 'rec_past_${m}_a402';
      final bNo = 'SE-${now.year}-${m.toString().padLeft(2, '0')}-042';
      final rNo = 'REC-${now.year}-${m.toString().padLeft(2, '0')}-042';
      const amt = 5200.0;

      _bills.add(
        BillModel(
          id: bId,
          billNumber: bNo,
          flatId: 'flat_a_402',
          flatNumber: 'A-402',
          residentName: 'Rahul Sharma',
          month: pm['name'] as String,
          billingPeriod: '01 0$m ${now.year} - 30 0$m ${now.year}',
          issueDate: DateTime(now.year, m, 1),
          dueDate: DateTime(now.year, m, 15),
          maintenanceCharges: 3500,
          waterCharges: 400,
          sinkingFund: 500,
          repairFund: 300,
          parkingCharges: 500,
          totalAmount: amt,
          status: 'paid',
          paidDate: pDate,
          paymentRef: pm['ref'] as String,
          receiptId: rId,
        ),
      );

      _payments.add(
        PaymentModel(
          id: 'pay_past_${m}_a402',
          billId: bId,
          flatNumber: 'A-402',
          residentName: 'Rahul Sharma',
          amount: amt,
          date: pDate,
          method: pm['method'] as String,
          referenceNumber: pm['ref'] as String,
          status: 'completed',
          isOffline: pm['method'] == 'Cheque',
          receiptId: rId,
        ),
      );

      _receipts.add(
        ReceiptModel(
          id: rId,
          receiptNumber: rNo,
          billId: bId,
          billNumber: bNo,
          paymentId: 'pay_past_${m}_a402',
          flatNumber: 'A-402',
          residentName: 'Rahul Sharma',
          amount: amt,
          amountInWords: AppFormatters.numberToWords(amt),
          date: pDate,
          paymentMode: pm['method'] as String,
          referenceNumber: pm['ref'] as String,
          billingPeriod: '01 0$m ${now.year} - 30 0$m ${now.year}',
          chargesBreakdown: const {
            'Society Maintenance': 3500,
            'Water Charges': 400,
            'Sinking Fund': 500,
            'Repair & Maintenance': 300,
            'Parking Charges': 500,
          },
        ),
      );
    }
  }

  void _generateSeedNotifications() {
    final now = DateTime.now();
    _notifications.addAll([
      SocietyNotificationModel(
        id: 'notif_1',
        title: 'Maintenance Bill Generated',
        message:
            'Maintenance bill for November 2026 of ₹5,200 is due on 15 Nov 2026.',
        timestamp: DateTime(now.year, now.month, 1, 9, 0),
        category: 'billing',
        targetRole: 'resident',
      ),
      SocietyNotificationModel(
        id: 'notif_2',
        title: '3 Offline Payments Pending Verification',
        message:
            'A-203, B-304, and C-102 have submitted offline payments requiring review.',
        timestamp: DateTime(now.year, now.month, 12, 19, 0),
        category: 'verification',
        targetRole: 'treasurer',
      ),
      SocietyNotificationModel(
        id: 'notif_3',
        title: 'Annual General Meeting (AGM) Notice',
        message:
            'The 7th AGM is scheduled for Sunday, 29 Nov 2026 at 10:30 AM in the Society Clubhouse.',
        timestamp: DateTime(now.year, now.month, 5, 11, 30),
        category: 'general',
        targetRole: 'all',
      ),
      SocietyNotificationModel(
        id: 'notif_4',
        title: 'Scheduled Water Tank Cleaning',
        message:
            'Overhead water tank cleaning will take place on Thursday between 10 AM and 2 PM.',
        timestamp: DateTime(now.year, now.month, 8, 16, 0),
        category: 'general',
        targetRole: 'all',
      ),
      SocietyNotificationModel(
        id: 'notif_5',
        title: 'October Payment Acknowledged',
        message:
            'Your payment of ₹5,200 for October 2026 has been cleared. Receipt REC-2026-10-042 is available.',
        timestamp: DateTime(now.year, 10, 8, 14, 0),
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
    if (billIndex == -1) return;

    final bill = _bills[billIndex];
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

    // Update flat status
    final flatIndex = _flats.indexWhere((f) => f.flatNumber == bill.flatNumber);
    if (flatIndex != -1) {
      _flats[flatIndex].paymentStatus = 'pending_verification';
    }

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
    if (billIndex == -1) return;

    final bill = _bills[billIndex];
    final now = DateTime.now();
    final payId = 'pay_online_${now.millisecondsSinceEpoch}';
    final recId = 'rec_${now.millisecondsSinceEpoch}';
    final recNumber =
        'REC-${now.year}-${now.month.toString().padLeft(2, '0')}-${(_receipts.length + 1).toString().padLeft(3, '0')}';

    // Create receipt
    final receipt = ReceiptModel(
      id: recId,
      receiptNumber: recNumber,
      billId: bill.id,
      billNumber: bill.billNumber,
      paymentId: payId,
      flatNumber: bill.flatNumber,
      residentName: bill.residentName,
      amount: bill.totalAmount,
      amountInWords: AppFormatters.numberToWords(bill.totalAmount),
      date: now,
      paymentMode: method,
      referenceNumber: transactionRef,
      billingPeriod: bill.billingPeriod,
      chargesBreakdown: {
        'Society Maintenance': bill.maintenanceCharges,
        'Water Charges': bill.waterCharges,
        'Sinking Fund': bill.sinkingFund,
        'Repair & Maintenance': bill.repairFund,
        'Parking Charges': bill.parkingCharges,
        if (bill.lateFee > 0) 'Late Payment Fee': bill.lateFee,
      },
    );
    _receipts.insert(0, receipt);

    // Update bill
    _bills[billIndex] = bill.copyWith(
      status: 'paid',
      paidDate: now,
      paymentRef: transactionRef,
      receiptId: recId,
    );

    // Update flat
    final flatIndex = _flats.indexWhere((f) => f.flatNumber == bill.flatNumber);
    if (flatIndex != -1) {
      _flats[flatIndex].currentDue = 0.0;
      _flats[flatIndex].paymentStatus = 'paid';
    }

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
        receiptId: recId,
      ),
    );

    // Add notification
    _notifications.insert(
      0,
      SocietyNotificationModel(
        id: 'notif_on_${now.millisecondsSinceEpoch}',
        title: 'Payment Successful',
        message:
            'Payment of ${AppFormatters.formatCurrency(bill.totalAmount)} for ${bill.month} received. Receipt $recNumber generated.',
        timestamp: now,
        category: 'payment',
        targetRole: 'resident',
      ),
    );

    notifyListeners();
  }

  // -------------------------------------------------------------
  // TREASURER WORKFLOW ACTIONS
  // -------------------------------------------------------------

  /// Approves an offline payment.
  /// Updates local status, marks bill as paid, generates official confirmed receipt.
  void approveOfflinePayment(String submissionId, {String? notes}) {
    final subIndex = _offlineSubmissions.indexWhere((s) => s.id == submissionId);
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
    final payIndex =
        _payments.indexWhere((p) => p.referenceNumber == submission.referenceNumber);
    if (payIndex != -1) {
      _payments[payIndex] = _payments[payIndex].copyWith(
        status: 'completed',
        receiptId: recId,
      );
    }

    // Update flat dues
    final flatIndex =
        _flats.indexWhere((f) => f.flatNumber == submission.flatNumber);
    if (flatIndex != -1) {
      _flats[flatIndex].currentDue = 0.0;
      _flats[flatIndex].paymentStatus = 'paid';
    }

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
    final subIndex = _offlineSubmissions.indexWhere((s) => s.id == submissionId);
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

    // Update flat
    final flatIndex =
        _flats.indexWhere((f) => f.flatNumber == submission.flatNumber);
    if (flatIndex != -1) {
      _flats[flatIndex].paymentStatus = 'unpaid';
    }

    // Update payment record
    final payIndex =
        _payments.indexWhere((p) => p.referenceNumber == submission.referenceNumber);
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
    required double baseRate3BHK,
    required double baseRate1BHK,
    required double sinkingFund,
    required double repairFund,
    required double parkingFee,
  }) {
    final now = DateTime.now();
    final issueDate = DateTime(dueDate.year, dueDate.month, 1);
    final period = '01 ${AppFormatters.formatDate(issueDate).substring(3)} - 30 ${AppFormatters.formatDate(issueDate).substring(3)}';

    for (int i = 0; i < _flats.length; i++) {
      final flat = _flats[i];
      final is3BHK = flat.type == '3BHK';
      final is1BHK = flat.type == '1BHK';

      final maint = is3BHK ? baseRate3BHK : (is1BHK ? baseRate1BHK : baseRate2BHK);
      final water = 400.0;
      final total = maint + water + sinkingFund + repairFund + parkingFee;

      final billId = 'bill_${month.replaceAll(" ", "_").toLowerCase()}_${flat.id}';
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
          parkingCharges: parkingFee,
          totalAmount: total,
          status: 'unpaid',
        ),
      );

      // Add to flat's current due
      flat.currentDue += total;
      flat.paymentStatus = 'unpaid';
    }

    _notifications.insert(
      0,
      SocietyNotificationModel(
        id: 'notif_gen_${now.millisecondsSinceEpoch}',
        title: 'Monthly Bills Generated for $month',
        message:
            'Generated bills for all 140 flats. Total billed amount: ${AppFormatters.formatCurrency(baseRate2BHK * 70 + baseRate3BHK * 56 + baseRate1BHK * 14 + (400 + sinkingFund + repairFund + parkingFee) * 140)}.',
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
      (b) => b.status == 'unpaid' || b.status == 'overdue',
    );
    return unpaidBills.fold(0.0, (sum, b) => sum + b.totalAmount);
  }

  DateTime? get residentNextDueDate {
    final unpaidBills = residentBills.where(
      (b) => b.status == 'unpaid' || b.status == 'overdue',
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
        .where((f) => f.paymentStatus == 'unpaid' || f.paymentStatus == 'overdue')
        .length;
  }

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
