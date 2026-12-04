import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/core/constants/app_constants.dart';
import 'package:frontend/data/society_provider.dart';
import 'package:frontend/data/society_repository.dart';
import 'package:frontend/features/auth/screens/role_selection_screen.dart';
import 'package:frontend/features/resident/screens/offline_payment_screen.dart';
import 'package:frontend/features/resident/screens/receipt_details_screen.dart';
import 'package:frontend/features/resident/screens/resident_shell.dart';
import 'package:frontend/features/secretary/screens/secretary_shell.dart';
import 'package:frontend/features/treasurer/screens/treasurer_shell.dart';

void main() {
  group('Society Repository & Data State Tests', () {
    late SocietyRepository repo;

    setUp(() {
      repo = SocietyRepository();
    });

    test('initializes with 140 flats across Wings A, B, C, D', () {
      expect(repo.flats.length, equals(140));
      expect(repo.flats.where((f) => f.wing == 'A').length, equals(35));
      expect(repo.flats.where((f) => f.wing == 'B').length, equals(35));
      expect(repo.flats.where((f) => f.wing == 'C').length, equals(35));
      expect(repo.flats.where((f) => f.wing == 'D').length, equals(35));
    });

    test('offline payment submission creates pending verification without receipt',
        () {
      final initialReceiptCount = repo.receipts.length;
      final unpaidBill =
          repo.residentBills.firstWhere((b) => b.status == 'unpaid');

      repo.submitOfflinePayment(
        billId: unpaidBill.id,
        paymentMethod: 'NEFT / RTGS',
        referenceNumber: 'TEST-NEFT-99999',
        paymentDate: DateTime.now(),
        amount: unpaidBill.totalAmount,
      );

      // Bill status updated to pending_verification
      final updatedBill =
          repo.bills.firstWhere((b) => b.id == unpaidBill.id);
      expect(updatedBill.status, equals('pending_verification'));

      // Submission added to offlineSubmissions as pending_verification
      final sub = repo.offlineSubmissions.firstWhere(
        (s) => s.referenceNumber == 'TEST-NEFT-99999',
      );
      expect(sub.status, equals('pending_verification'));

      // Crucial requirement: No confirmed receipt generated for pending payments
      expect(repo.receipts.length, equals(initialReceiptCount));
      expect(sub.receiptId, isNull);
    });

    test('treasurer approval updates bill to paid, generates receipt and clears dues',
        () {
      // Find one of the seed pending submissions (e.g. sub_a203)
      final pendingSub = repo.offlineSubmissions.firstWhere(
        (s) => s.status == 'pending_verification',
      );
      final initialReceiptCount = repo.receipts.length;

      repo.approveOfflinePayment(pendingSub.id, notes: 'Verified in bank');

      // Status updated to approved
      final updatedSub = repo.offlineSubmissions.firstWhere(
        (s) => s.id == pendingSub.id,
      );
      expect(updatedSub.status, equals('approved'));
      expect(updatedSub.receiptId, isNotNull);

      // Confirmed receipt generated
      expect(repo.receipts.length, equals(initialReceiptCount + 1));
      final receipt =
          repo.receipts.firstWhere((r) => r.id == updatedSub.receiptId);
      expect(receipt.amount, equals(pendingSub.amount));
      expect(receipt.flatNumber, equals(pendingSub.flatNumber));

      // Corresponding bill updated to paid
      final bill = repo.bills.firstWhere((b) => b.id == pendingSub.billId);
      expect(bill.status, equals('paid'));
      expect(bill.receiptId, equals(receipt.id));

      // Flat status updated
      final flat =
          repo.flats.firstWhere((f) => f.flatNumber == pendingSub.flatNumber);
      expect(flat.paymentStatus, equals('paid'));
      expect(flat.currentDue, equals(0.0));
    });

    test('treasurer rejection captures reason and leaves bill unpaid', () {
      final pendingSub = repo.offlineSubmissions.firstWhere(
        (s) => s.status == 'pending_verification',
      );

      repo.rejectOfflinePayment(
        pendingSub.id,
        reason: 'UTR reference not found in bank statement',
      );

      final updatedSub = repo.offlineSubmissions.firstWhere(
        (s) => s.id == pendingSub.id,
      );
      expect(updatedSub.status, equals('rejected'));
      expect(
        updatedSub.rejectionReason,
        equals('UTR reference not found in bank statement'),
      );
      expect(updatedSub.receiptId, isNull);

      // Bill remains unpaid
      final bill = repo.bills.firstWhere((b) => b.id == pendingSub.billId);
      expect(bill.status, equals('unpaid'));
    });

    test('generate monthly bills creates bills for all 140 flats', () {
      final initialBillCount = repo.bills.length;
      final dueDate = DateTime(2027, 1, 15);

      repo.generateMonthlyBills(
        month: 'January 2027',
        dueDate: dueDate,
        baseRate2BHK: 4200,
        baseRate3BHK: 5400,
        baseRate1BHK: 2900,
        sinkingFund: 500,
        repairFund: 300,
        parkingFee: 500,
      );

      expect(repo.bills.length, equals(initialBillCount + 140));
      final janBills =
          repo.bills.where((b) => b.month == 'January 2027').toList();
      expect(janBills.length, equals(140));
      expect(janBills.every((b) => b.status == 'unpaid'), isTrue);
    });
  });

  group('Widget & Navigation Integration Tests', () {
    Widget buildTestApp({required Widget child, SocietyRepository? repository}) {
      final repo = repository ?? SocietyRepository();
      return SocietyProvider(
        repository: repo,
        child: MaterialApp(
          home: child,
        ),
      );
    }

    testWidgets('RoleSelectionScreen shows all 3 roles with prototype notice',
        (tester) async {
      await tester.pumpWidget(
        buildTestApp(child: const RoleSelectionScreen()),
      );

      expect(find.text('Select Role (Prototype)'), findsOneWidget);
      expect(find.text('PROTOTYPE ROLE SELECTOR', skipOffstage: false), findsNothing);
      expect(find.text('Prototype Role Switching'), findsOneWidget);
      expect(find.text('Resident'), findsOneWidget);
      expect(find.text('Treasurer'), findsOneWidget);
      expect(find.text('Secretary'), findsOneWidget);
      expect(find.text('Back to Login'), findsOneWidget);
    });

    testWidgets('ResidentShell loads with prototype banner and bottom navigation',
        (tester) async {
      final repo = SocietyRepository();
      repo.setRole(UserRole.resident);

      await tester.pumpWidget(
        buildTestApp(child: const ResidentShell(), repository: repo),
      );
      await tester.pumpAndSettle();

      expect(find.text('PROTOTYPE MODE'), findsOneWidget);
      expect(find.text('Active Role: Resident'), findsOneWidget);
      expect(find.text('TOTAL OUTSTANDING DUES'), findsOneWidget);
      expect(find.text('Quick Actions'), findsOneWidget);

      // Verify bottom navigation items
      expect(find.text('Dashboard'), findsOneWidget);
      expect(find.text('Bills'), findsOneWidget);
      expect(find.text('Payments'), findsOneWidget);
      expect(find.text('Receipts'), findsWidgets);
      expect(find.text('Profile'), findsOneWidget);
    });

    testWidgets('TreasurerShell shows financial metrics and verification badge',
        (tester) async {
      final repo = SocietyRepository();
      repo.setRole(UserRole.treasurer);

      await tester.pumpWidget(
        buildTestApp(child: const TreasurerShell(), repository: repo),
      );
      await tester.pumpAndSettle();

      expect(find.text('PROTOTYPE MODE'), findsOneWidget);
      expect(find.text('Active Role: Treasurer'), findsOneWidget);
      expect(find.text('Treasurer Dashboard'), findsOneWidget);
      expect(find.text('Total Collected'), findsOneWidget);
      expect(find.text('Total Pending Dues'), findsOneWidget);
      expect(find.text('Pending Verifications'), findsWidgets);
    });

    testWidgets('SecretaryShell enforces read-only access with no modification buttons',
        (tester) async {
      final repo = SocietyRepository();
      repo.setRole(UserRole.secretary);

      await tester.pumpWidget(
        buildTestApp(child: const SecretaryShell(), repository: repo),
      );
      await tester.pumpAndSettle();

      expect(find.text('PROTOTYPE MODE'), findsOneWidget);
      expect(find.text('Active Role: Secretary'), findsOneWidget);
      expect(find.text('Secretary Portal'), findsOneWidget);
      expect(find.text('Executive Read-Only Access'), findsOneWidget);

      // Ensure no Treasurer actions exist on Secretary Dashboard
      expect(find.text('Generate Monthly Bills'), findsNothing);
      expect(find.text('Approve Offline Payment'), findsNothing);
      expect(find.text('Reject with Reason'), findsNothing);
    });

    testWidgets('Offline payment submission modal displays pending verification notice',
        (tester) async {
      final repo = SocietyRepository();
      final unpaidBill =
          repo.residentBills.firstWhere((b) => b.status == 'unpaid');

      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        buildTestApp(
          child: OfflinePaymentScreen(bill: unpaidBill),
          repository: repo,
        ),
      );

      expect(find.text('Offline Payment Form'), findsOneWidget);
      expect(find.text('Payment Details'), findsOneWidget);

      // Enter UTR reference
      await tester.enterText(
        find.byType(TextFormField).at(0),
        'NEFT-DEMO-REF-12345',
      );
      await tester.ensureVisible(find.text('Submit for Verification'));
      await tester.tap(find.text('Submit for Verification'));
      await tester.pumpAndSettle();

      expect(find.text('Submission Received'), findsOneWidget);
      expect(find.textContaining('Pending Verification'), findsWidgets);
      expect(
        find.textContaining('A confirmed receipt is NOT issued yet'),
        findsOneWidget,
      );
    });

    testWidgets('ReceiptDetailsScreen shows formal society receipt and signatory seal',
        (tester) async {
      final repo = SocietyRepository();
      final receipt = repo.receipts.first;

      await tester.pumpWidget(
        buildTestApp(
          child: ReceiptDetailsScreen(receipt: receipt),
          repository: repo,
        ),
      );

      expect(find.text('Official Society Receipt'), findsOneWidget);
      expect(find.text('MAINTENANCE RECEIPT'), findsOneWidget);
      expect(find.text(receipt.receiptNumber), findsOneWidget);
      expect(find.text('DIGITALLY VERIFIED'), findsOneWidget);
      expect(find.text('Authorized Signatory (Treasurer)'), findsOneWidget);
    });

    testWidgets('RoleSelectionScreen allows selecting each role and navigating to its shell',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = SocietyRepository();

      await tester.pumpWidget(
        buildTestApp(
          child: const RoleSelectionScreen(),
          repository: repo,
        ),
      );

      // Tap on Treasurer
      await tester.ensureVisible(find.text('Open Treasurer'));
      await tester.tap(find.text('Open Treasurer'));
      await tester.pumpAndSettle();

      expect(find.text('Treasurer Dashboard'), findsOneWidget);
      expect(find.text('Active Role: Treasurer'), findsOneWidget);

      // Switch Role via banner
      await tester.tap(find.text('Switch Role'));
      await tester.pumpAndSettle();

      expect(find.text('Select Role (Prototype)'), findsOneWidget);

      // Tap on Secretary
      await tester.ensureVisible(find.text('Open Secretary'));
      await tester.tap(find.text('Open Secretary'));
      await tester.pumpAndSettle();

      expect(find.text('Secretary Portal'), findsOneWidget);
      expect(find.text('Active Role: Secretary'), findsOneWidget);

      // Switch Role to Resident
      await tester.tap(find.text('Switch Role'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Open Resident'));
      await tester.tap(find.text('Open Resident'));
      await tester.pumpAndSettle();

      expect(find.text('TOTAL OUTSTANDING DUES'), findsOneWidget);
      expect(find.text('Active Role: Resident'), findsOneWidget);
    });

    testWidgets('Offline payment lifecycle: Resident submits -> Treasurer approves -> Resident sees paid bill and receipt',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = SocietyRepository();
      // Initially, resident A-402 has an unpaid bill for November
      final unpaidBill =
          repo.residentBills.firstWhere((b) => b.status == 'unpaid');
      expect(unpaidBill.status, equals('unpaid'));

      // 1. Resident submits offline payment
      repo.submitOfflinePayment(
        billId: unpaidBill.id,
        paymentMethod: 'UPI Transfer',
        referenceNumber: 'DEMO-UTR-778899',
        paymentDate: DateTime.now(),
        amount: unpaidBill.totalAmount,
      );

      // Verify bill is now pending verification and no receipt yet
      expect(
        repo.residentBills.firstWhere((b) => b.id == unpaidBill.id).status,
        equals('pending_verification'),
      );
      expect(repo.residentReceipts.any((r) => r.billId == unpaidBill.id), isFalse);

      // 2. Treasurer approves the payment
      final submission = repo.offlineSubmissions.firstWhere(
        (s) => s.referenceNumber == 'DEMO-UTR-778899',
      );
      repo.approveOfflinePayment(submission.id, notes: 'Bank verified');

      // 3. Resident now sees bill as paid and receipt is immediately available
      final billAfterApproval =
          repo.residentBills.firstWhere((b) => b.id == unpaidBill.id);
      expect(billAfterApproval.status, equals('paid'));
      expect(billAfterApproval.receiptId, isNotNull);

      final residentReceipt = repo.residentReceipts.firstWhere(
        (r) => r.billId == unpaidBill.id,
      );
      expect(residentReceipt.amount, equals(unpaidBill.totalAmount));
      expect(residentReceipt.referenceNumber, equals('DEMO-UTR-778899'));
    });
  });
}
