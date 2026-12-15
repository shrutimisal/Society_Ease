import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/core/constants/app_constants.dart';
import 'package:frontend/core/utils/currency_formatter.dart';
import 'package:frontend/data/society_provider.dart';
import 'package:frontend/data/society_repository.dart';
import 'package:frontend/features/auth/screens/role_selection_screen.dart';
import 'package:frontend/features/prototype/resident/screens/demo_offline_payment_screen.dart';
import 'package:frontend/features/prototype/resident/screens/demo_receipt_details_screen.dart';
import 'package:frontend/features/prototype/resident/screens/demo_resident_shell.dart';
import 'package:frontend/features/shared/widgets/prototype_banner.dart';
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

    test('seed bills, receipts, payments and dues reconcile', () {
      expect(repo.flats.map((flat) => flat.flatNumber).toSet().length, 140);
      expect(repo.flats.map((flat) => flat.type).toSet(), {'1BHK', '2BHK'});
      expect(
        repo.flats.map((flat) => flat.carpetAreaSqFt).toSet().length,
        greaterThan(2),
      );
      expect(repo.flats.any((flat) => flat.hasParking), isTrue);
      expect(repo.flats.any((flat) => !flat.hasParking), isTrue);

      for (final flat in repo.flats) {
        expect(flat.flatNumber, matches(RegExp(r'^[A-D]-[1-7]0[1-5]$')));
        if (flat.hasParking) {
          expect(flat.parkingSlot, matches(RegExp(r'^P-[A-D]-[1-7]0[1-5]$')));
        } else {
          expect(repo.parkingAmountForFlat(flat), 0);
        }
      }

      for (final bill in repo.bills) {
        expect(
          bill.totalAmount,
          closeTo(
            bill.maintenanceCharges +
                bill.waterCharges +
                bill.sinkingFund +
                bill.repairFund +
                bill.parkingCharges +
                bill.lateFee,
            0.01,
          ),
        );
        final flat = repo.flats.firstWhere((item) => item.id == bill.flatId);
        if (!flat.hasParking) expect(bill.parkingCharges, 0);
        if (bill.status == 'overdue') {
          expect(bill.dueDate.isBefore(DateTime.now()), isTrue);
          expect(bill.lateFee, greaterThan(0));
        }
      }

      for (final payment in repo.payments) {
        final bill = repo.bills.firstWhere((item) => item.id == payment.billId);
        expect(payment.amount, bill.totalAmount);
        if (payment.status == 'completed') {
          final paymentReceipts = repo.receipts
              .where((receipt) => receipt.paymentId == payment.id)
              .toList();
          expect(
            paymentReceipts.fold<double>(
              0,
              (sum, receipt) => sum + receipt.amount,
            ),
            closeTo(payment.amount, 0.01),
          );
        }
      }

      final collectedFromPayments = repo.payments
          .where((payment) => payment.status == 'completed')
          .fold<double>(0, (sum, payment) => sum + payment.amount);
      final outstandingBills = repo.bills
          .where(
            (bill) =>
                bill.status == 'unpaid' ||
                bill.status == 'overdue' ||
                bill.status == 'pending_verification',
          )
          .fold<double>(0, (sum, bill) => sum + bill.totalAmount);
      expect(repo.totalCollectedAmount, closeTo(collectedFromPayments, 0.01));
      expect(repo.totalPendingAmount, closeTo(outstandingBills, 0.01));
      expect(
        repo.totalBilledAmount,
        closeTo(repo.totalCollectedAmount + repo.totalPendingAmount, 0.01),
      );
      expect(repo.overdueBillCount, greaterThan(0));
      expect(repo.pendingVerificationCount, 3);
    });

    test(
      'offline payment submission creates pending verification without receipt',
      () {
        final initialReceiptCount = repo.receipts.length;
        final unpaidBill = repo.residentBills.firstWhere(
          (b) => b.status == 'unpaid',
        );

        repo.submitOfflinePayment(
          billId: unpaidBill.id,
          paymentMethod: 'NEFT / RTGS',
          referenceNumber: 'TEST-NEFT-99999',
          paymentDate: DateTime.now(),
          amount: unpaidBill.totalAmount,
        );

        // Bill status updated to pending_verification
        final updatedBill = repo.bills.firstWhere((b) => b.id == unpaidBill.id);
        expect(updatedBill.status, equals('pending_verification'));

        // Submission added to offlineSubmissions as pending_verification
        final sub = repo.offlineSubmissions.firstWhere(
          (s) => s.referenceNumber == 'TEST-NEFT-99999',
        );
        expect(sub.status, equals('pending_verification'));

        // Crucial requirement: No confirmed receipt generated for pending payments
        expect(repo.receipts.length, equals(initialReceiptCount));
        expect(sub.receiptId, isNull);
      },
    );

    test(
      'treasurer approval updates bill to paid, generates receipt and clears dues',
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
        final receipt = repo.receipts.firstWhere(
          (r) => r.id == updatedSub.receiptId,
        );
        expect(receipt.amount, equals(pendingSub.amount));
        expect(receipt.flatNumber, equals(pendingSub.flatNumber));

        // Corresponding bill updated to paid
        final bill = repo.bills.firstWhere((b) => b.id == pendingSub.billId);
        expect(bill.status, equals('paid'));
        expect(bill.receiptId, equals(receipt.id));

        // Flat status updated
        final flat = repo.flats.firstWhere(
          (f) => f.flatNumber == pendingSub.flatNumber,
        );
        expect(flat.paymentStatus, equals('paid'));
        expect(flat.currentDue, equals(0.0));
      },
    );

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
      final dueDate = DateTime(
        DateTime.now().year,
        DateTime.now().month + 1,
        15,
      );
      final month = AppFormatters.formatDate(dueDate).substring(3);

      repo.generateMonthlyBills(
        month: month,
        dueDate: dueDate,
        baseRate2BHK: 4200,
        baseRate1BHK: 2900,
        sinkingFund: 500,
        repairFund: 300,
        parkingFee: 500,
      );

      expect(repo.bills.length, equals(initialBillCount + 140));
      final janBills = repo.bills.where((b) => b.month == month).toList();
      expect(janBills.length, equals(140));
      expect(janBills.every((b) => b.status == 'unpaid'), isTrue);
    });

    test(
      'area slabs and flat overrides take priority over flat type rates',
      () {
        final flat = repo.flats.firstWhere((f) => f.flatNumber == 'A-402');
        final smallFlat = repo.flats.firstWhere((f) => f.type == '1BHK');

        repo.saveMaintenanceConfiguration(
          ratesByType: {'1BHK': 2200, '2BHK': 3200},
          defaultRate: 3000,
          areaRates: const [
            AreaMaintenanceRate(
              minimumAreaSqFt: 0,
              maximumAreaSqFt: 700,
              amount: 1900,
            ),
          ],
          parkingRate: 600,
          flatNumber: flat.flatNumber,
          flatMaintenanceOverride: 7777,
          flatParkingOverride: 725,
        );

        expect(repo.maintenanceAmountForFlat(flat), 7777);
        expect(repo.maintenanceAmountForFlat(smallFlat), 1900);
        expect(repo.parkingAmountForFlat(flat), 725);
        expect(
          repo.maintenanceAmountForFlat(
            repo.flats
                .firstWhere((f) => f.flatNumber == 'B-101')
                .copyWith(
                  flatNumber: 'X-001',
                  type: 'Custom',
                  carpetAreaSqFt: 1200,
                ),
          ),
          3000,
        );

        final dueDate = DateTime(
          DateTime.now().year,
          DateTime.now().month + 2,
          15,
        );
        final month = AppFormatters.formatDate(dueDate).substring(3);
        repo.generateMonthlyBills(
          month: month,
          dueDate: dueDate,
          baseRate2BHK: 3200,
          baseRate1BHK: 2200,
          sinkingFund: 500,
          repairFund: 300,
          parkingFee: 600,
        );
        final bill = repo.bills.firstWhere(
          (item) => item.flatNumber == flat.flatNumber && item.month == month,
        );
        expect(bill.maintenanceCharges, 7777);
        expect(bill.parkingCharges, 725);

        repo.saveMaintenanceConfiguration(
          ratesByType: {'1BHK': 2300, '2BHK': 3300},
          defaultRate: 3100,
          areaRates: const [],
          parkingRate: 700,
          flatNumber: flat.flatNumber,
          flatMaintenanceOverride: 8888,
          flatParkingOverride: 800,
        );
        expect(bill.maintenanceCharges, 7777);
        expect(bill.parkingCharges, 725);
      },
    );

    test('flats without parking are never billed for parking', () {
      final flatWithoutParking = repo.flats.firstWhere((f) => !f.hasParking);
      final dueDate = DateTime(
        DateTime.now().year,
        DateTime.now().month + 3,
        15,
      );
      final month = AppFormatters.formatDate(dueDate).substring(3);

      expect(repo.parkingAmountForFlat(flatWithoutParking), 0);

      repo.generateMonthlyBills(
        month: month,
        dueDate: dueDate,
        baseRate2BHK: 3000,
        baseRate1BHK: 2100,
        sinkingFund: 500,
        repairFund: 300,
        parkingFee: 900,
      );

      final bill = repo.bills.firstWhere(
        (b) => b.flatNumber == flatWithoutParking.flatNumber,
      );
      expect(bill.parkingCharges, 0);
      expect(
        bill.totalAmount,
        bill.maintenanceCharges +
            bill.waterCharges +
            bill.sinkingFund +
            bill.repairFund,
      );
    });

    test(
      'combined payment creates separate receipts and updates all totals',
      () {
        final bill = repo.residentBills.firstWhere((b) => b.status == 'unpaid');
        expect(bill.parkingCharges, greaterThan(0));
        final initialCollected = repo.totalCollectedAmount;
        final initialPending = repo.totalPendingAmount;
        final initialReceipts = repo.receipts.length;

        repo.payBillOnline(
          billId: bill.id,
          method: 'UPI Demo',
          transactionRef: 'SIM-COMBINED-01',
        );

        final updatedBill = repo.bills.firstWhere((b) => b.id == bill.id);
        final billReceipts = repo.receipts.where((r) => r.billId == bill.id);
        final maintenanceReceipt = billReceipts.firstWhere(
          (r) => r.receiptType == 'maintenance',
        );
        final parkingReceipt = billReceipts.firstWhere(
          (r) => r.receiptType == 'parking',
        );
        expect(repo.receipts.length, initialReceipts + 2);
        expect(updatedBill.status, 'paid');
        expect(updatedBill.receiptId, maintenanceReceipt.id);
        expect(updatedBill.parkingReceiptId, parkingReceipt.id);
        expect(
          maintenanceReceipt.amount + parkingReceipt.amount,
          bill.totalAmount,
        );
        expect(parkingReceipt.parkingNumber, isNotEmpty);
        expect(repo.totalCollectedAmount, initialCollected + bill.totalAmount);
        expect(repo.totalPendingAmount, initialPending - bill.totalAmount);
        expect(
          repo.payments.firstWhere((p) => p.billId == bill.id).amount,
          bill.totalAmount,
        );
        expect(
          () => repo.payBillOnline(
            billId: bill.id,
            method: 'UPI Demo',
            transactionRef: 'SIM-COMBINED-DUPLICATE',
          ),
          throwsStateError,
        );
      },
    );

    test('payment without parking creates only a maintenance receipt', () {
      final flat = repo.flats.firstWhere((f) => !f.hasParking);
      final dueDate = DateTime(
        DateTime.now().year,
        DateTime.now().month + 4,
        15,
      );
      final month = AppFormatters.formatDate(dueDate).substring(3);
      repo.generateMonthlyBills(
        month: month,
        dueDate: dueDate,
        baseRate2BHK: 3000,
        baseRate1BHK: 2100,
        sinkingFund: 500,
        repairFund: 300,
        parkingFee: 500,
      );
      final bill = repo.bills.firstWhere(
        (b) => b.flatNumber == flat.flatNumber && b.month == month,
      );
      final initialReceiptCount = repo.receipts.length;

      repo.payBillOnline(
        billId: bill.id,
        method: 'UPI Demo',
        transactionRef: 'SIM-NO-PARKING-01',
      );

      final billReceipts = repo.receipts
          .where((receipt) => receipt.billId == bill.id)
          .toList();
      expect(bill.parkingCharges, 0);
      expect(repo.receipts.length, initialReceiptCount + 1);
      expect(billReceipts.single.receiptType, 'maintenance');
      expect(
        repo.bills.firstWhere((item) => item.id == bill.id).parkingReceiptId,
        isNull,
      );
    });
  });

  group('Widget & Navigation Integration Tests', () {
    Widget buildTestApp({
      required Widget child,
      SocietyRepository? repository,
      double? textScale,
    }) {
      final repo = repository ?? SocietyRepository();
      return SocietyProvider(
        repository: repo,
        child: MaterialApp(
          home: child,
          builder: textScale == null
              ? null
              : (context, appChild) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(textScale)),
                  child: appChild!,
                ),
        ),
      );
    }

    testWidgets('all role tabs fit compact, standard and large phone layouts', (
      tester,
    ) async {
      const sizes = [Size(320, 568), Size(360, 800), Size(430, 932)];
      addTearDown(() => tester.binding.setSurfaceSize(null));

      for (final size in sizes) {
        await tester.binding.setSurfaceSize(size);
        final roles = [
          (shell: const DemoResidentShell(), tabs: 5),
          (shell: const TreasurerShell(), tabs: 6),
          (shell: const SecretaryShell(), tabs: 5),
        ];
        for (final role in roles) {
          await tester.pumpWidget(buildTestApp(child: role.shell));
          await tester.pumpAndSettle();
          final initialLayoutError = tester.takeException();
          expect(
            initialLayoutError,
            isNull,
            reason: '$size ${role.shell}: $initialLayoutError',
          );

          for (var index = 0; index < role.tabs; index++) {
            final navigationBar = tester.widget<BottomNavigationBar>(
              find.byType(BottomNavigationBar),
            );
            expect(navigationBar.items.length, role.tabs);
            navigationBar.onTap!(index);
            await tester.pumpAndSettle();
            final tabLayoutError = tester.takeException();
            expect(
              tabLayoutError,
              isNull,
              reason: '$size ${role.shell} tab $index: $tabLayoutError',
            );
          }
        }
      }
    });

    testWidgets('role navigation tolerates enlarged system text', (
      tester,
    ) async {
      const screenSize = Size(360, 800);
      await tester.binding.setSurfaceSize(screenSize);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final roles = [
        (shell: const DemoResidentShell(), tabs: 5),
        (shell: const TreasurerShell(), tabs: 6),
        (shell: const SecretaryShell(), tabs: 5),
      ];
      for (final role in roles) {
        await tester.pumpWidget(
          buildTestApp(child: role.shell, textScale: 1.3),
        );
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: '${role.shell} dashboard should support larger text',
        );

        for (var index = 0; index < role.tabs; index++) {
          tester
              .widget<BottomNavigationBar>(find.byType(BottomNavigationBar))
              .onTap!(index);
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: '${role.shell} tab $index should support larger text',
          );
        }
      }
    });

    testWidgets('role shells respect Android system insets', (tester) async {
      const screenSize = Size(360, 800);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      addTearDown(tester.view.resetViewPadding);
      await tester.binding.setSurfaceSize(screenSize);
      tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);

      final repository = SocietyRepository();
      addTearDown(repository.dispose);
      final shells = [
        const DemoResidentShell(),
        const TreasurerShell(),
        const SecretaryShell(),
      ];

      for (final shell in shells) {
        await tester.pumpWidget(
          SocietyProvider(
            repository: repository,
            child: MaterialApp(
              home: shell,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  padding: const EdgeInsets.only(top: 24, bottom: 24),
                  viewPadding: const EdgeInsets.only(top: 24, bottom: 24),
                ),
                child: child!,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester.getTopLeft(find.byType(PrototypeBanner)).dy,
          24,
          reason: '$shell should start below the Android status bar',
        );
        expect(
          tester.getBottomRight(find.text('Profile')).dy,
          lessThanOrEqualTo(screenSize.height - 24),
          reason: '$shell bottom navigation should clear the system bar',
        );
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('RoleSelectionScreen shows all 3 roles with prototype notice', (
      tester,
    ) async {
      await tester.pumpWidget(buildTestApp(child: const RoleSelectionScreen()));

      expect(find.text('Select Role (Prototype)'), findsOneWidget);
      expect(
        find.text('PROTOTYPE ROLE SELECTOR', skipOffstage: false),
        findsNothing,
      );
      expect(find.text('Prototype Role Switching'), findsOneWidget);
      expect(find.text('Resident'), findsOneWidget);
      expect(find.text('Treasurer'), findsOneWidget);
      expect(find.text('Secretary'), findsOneWidget);
      expect(find.text('Back to Login'), findsOneWidget);
    });

    testWidgets(
      'DemoResidentShell loads with prototype banner and bottom navigation',
      (tester) async {
        final repo = SocietyRepository();
        repo.setRole(UserRole.resident);

        await tester.pumpWidget(
          buildTestApp(child: const DemoResidentShell(), repository: repo),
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
      },
    );

    testWidgets(
      'TreasurerShell shows financial metrics and verification badge',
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
      },
    );

    testWidgets(
      'SecretaryShell allows rate configuration without payment approval',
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
        expect(find.text('Secretary Governance Access'), findsOneWidget);
        expect(
          find.text('Maintenance & Parking Configuration'),
          findsOneWidget,
        );

        // Ensure no Treasurer actions exist on Secretary Dashboard
        expect(find.text('Generate Monthly Bills'), findsNothing);
        expect(find.text('Approve Offline Payment'), findsNothing);
        expect(find.text('Reject with Reason'), findsNothing);
      },
    );

    testWidgets('successful payment refreshes Treasurer and Secretary totals', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = SocietyRepository();
      final bill = repo.residentBills.firstWhere((b) => b.status == 'unpaid');
      repo.setRole(UserRole.treasurer);
      await tester.pumpWidget(
        buildTestApp(child: const TreasurerShell(), repository: repo),
      );
      await tester.pumpAndSettle();

      repo.payBillOnline(
        billId: bill.id,
        method: 'UPI Demo',
        transactionRef: 'SIM-DASHBOARD-SYNC-01',
      );
      await tester.pumpAndSettle();
      expect(
        find.text(AppFormatters.formatCurrency(repo.totalCollectedAmount)),
        findsOneWidget,
      );

      repo.setRole(UserRole.secretary);
      await tester.pumpWidget(
        buildTestApp(child: const SecretaryShell(), repository: repo),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(AppFormatters.formatCurrency(repo.totalCollectedAmount)),
        findsOneWidget,
      );
      expect(
        find.text(AppFormatters.formatCurrency(repo.totalPendingAmount)),
        findsOneWidget,
      );
    });

    testWidgets(
      'Offline payment submission modal displays pending verification notice',
      (tester) async {
        final repo = SocietyRepository();
        final unpaidBill = repo.residentBills.firstWhere(
          (b) => b.status == 'unpaid',
        );

        await tester.binding.setSurfaceSize(const Size(320, 568));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildTestApp(
            child: DemoOfflinePaymentScreen(bill: unpaidBill),
            repository: repo,
          ),
        );

        expect(find.text('Offline Payment Form'), findsOneWidget);
        expect(find.text('Payment Details'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Enter UTR reference
        await tester.enterText(
          find.byType(TextFormField).at(0),
          'NEFT-DEMO-REF-12345',
        );
        await tester.ensureVisible(find.text('Submit for Verification'));
        await tester.tap(find.text('Submit for Verification'));
        await tester.pumpAndSettle();

        expect(find.text('Submission Received'), findsOneWidget);
        expect(tester.takeException(), isNull);
        expect(find.textContaining('Pending Verification'), findsWidgets);
        expect(
          find.textContaining('A confirmed receipt is NOT issued yet'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'DemoReceiptDetailsScreen shows formal society receipt and signatory seal',
      (tester) async {
        final repo = SocietyRepository();
        final receipt = repo.receipts.first;
        await tester.binding.setSurfaceSize(const Size(320, 568));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildTestApp(
            child: DemoReceiptDetailsScreen(receipt: receipt),
            repository: repo,
          ),
        );

        expect(find.text('Official Society Receipt'), findsOneWidget);
        expect(find.text('MAINTENANCE RECEIPT'), findsOneWidget);
        expect(find.text(receipt.receiptNumber), findsOneWidget);
        expect(find.text('DIGITALLY VERIFIED'), findsOneWidget);
        expect(find.text('Authorized Signatory (Treasurer)'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'RoleSelectionScreen allows selecting each role and navigating to its shell',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = SocietyRepository();

        await tester.pumpWidget(
          buildTestApp(child: const RoleSelectionScreen(), repository: repo),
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
      },
    );

    testWidgets(
      'Offline payment lifecycle: Resident submits -> Treasurer approves -> Resident sees paid bill and receipt',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = SocietyRepository();
        // Initially, resident A-402 has an unpaid bill for November
        final unpaidBill = repo.residentBills.firstWhere(
          (b) => b.status == 'unpaid',
        );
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
        expect(
          repo.residentReceipts.any((r) => r.billId == unpaidBill.id),
          isFalse,
        );

        // 2. Treasurer approves the payment
        final submission = repo.offlineSubmissions.firstWhere(
          (s) => s.referenceNumber == 'DEMO-UTR-778899',
        );
        repo.approveOfflinePayment(submission.id, notes: 'Bank verified');

        // 3. Resident now sees bill as paid and receipt is immediately available
        final billAfterApproval = repo.residentBills.firstWhere(
          (b) => b.id == unpaidBill.id,
        );
        expect(billAfterApproval.status, equals('paid'));
        expect(billAfterApproval.receiptId, isNotNull);

        final residentReceipt = repo.residentReceipts.firstWhere(
          (r) => r.billId == unpaidBill.id,
        );
        expect(residentReceipt.amount, equals(unpaidBill.totalAmount));
        expect(residentReceipt.referenceNumber, equals('DEMO-UTR-778899'));
      },
    );
  });
}
