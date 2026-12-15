import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/core/network/api_client.dart';
import 'package:frontend/core/storage/session_storage.dart';
import 'package:frontend/core/theme/app_theme.dart';
import 'package:frontend/features/auth/data/auth_controller.dart';
import 'package:frontend/features/auth/data/auth_provider.dart';
import 'package:frontend/features/auth/data/auth_repository.dart';
import 'package:frontend/features/auth/screens/auth_router.dart';
import 'package:frontend/features/finance/data/finance_provider.dart';
import 'package:frontend/features/finance/data/finance_repository.dart';
import 'package:frontend/features/finance/screens/finance_role_shell.dart';
import 'package:frontend/features/finance/screens/treasurer_authenticated_dashboard.dart';
import 'package:frontend/features/finance/screens/treasurer_authenticated_shell.dart';
import 'package:frontend/features/finance/screens/treasurer_bill_management_screen.dart';
import 'package:frontend/features/finance/screens/treasurer_common.dart';
import 'package:frontend/features/finance/screens/treasurer_profile_and_ledger_screens.dart';
import 'package:frontend/features/finance/screens/treasurer_reports_screen.dart';
import 'package:frontend/features/finance/screens/treasurer_units_directory_screen.dart';
import 'package:frontend/features/finance/screens/treasurer_verification_screens.dart';
import 'package:frontend/features/resident/screens/resident_shell.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _MemorySessionStorage implements SessionStorage {
  String? token = 'treasurer-token';
  String? membershipId = 'membership-treasurer';
  String? dashboardSelection = 'membership-treasurer:treasurer';

  @override
  Future<void> deleteDashboardSelection() async => dashboardSelection = null;
  @override
  Future<void> deleteMembershipId() async => membershipId = null;
  @override
  Future<void> deleteToken() async => token = null;
  @override
  Future<String?> readDashboardSelection() async => dashboardSelection;
  @override
  Future<String?> readMembershipId() async => membershipId;
  @override
  Future<String?> readToken() async => token;
  @override
  Future<void> writeDashboardSelection(String selection) async =>
      dashboardSelection = selection;
  @override
  Future<void> writeMembershipId(String value) async => membershipId = value;
  @override
  Future<void> writeToken(String value) async => token = value;
}

void main() {
  testWidgets(
    'authenticated treasurer sees original dashboard layout, 6-tab bottom bar, and live metrics',
    (tester) async {
      final setup = await _createTreasurerApp();
      addTearDown(setup.controller.dispose);
      addTearDown(setup.client.close);

      await tester.pumpWidget(setup.app);
      await tester.pumpAndSettle();

      expect(find.byType(FinanceRoleShell), findsOneWidget);
      expect(find.byType(TreasurerAuthenticatedShell), findsOneWidget);
      expect(find.byType(TreasurerAuthenticatedDashboard), findsOneWidget);
      expect(find.text('Treasurer Dashboard'), findsOneWidget);
      expect(
        find.text('Meera Deshmukh · Flat B-101 · Sunrise Heights CHS'),
        findsOneWidget,
      );
      expect(
        find.text('1 Offline Payment Pending Verification'),
        findsOneWidget,
      );
      expect(find.text('Total Collected'), findsOneWidget);
      expect(find.text('₹4,500'), findsWidgets);
      expect(find.text('Total Pending Dues'), findsOneWidget);
      expect(find.text('Pending Verifications'), findsOneWidget);
      expect(find.text('Flats Cleared'), findsOneWidget);
      expect(find.text('1 / 2'), findsOneWidget);
      expect(find.text('Maintenance & Parking Rates'), findsOneWidget);
      expect(find.text('Treasurer Actions'), findsOneWidget);
      expect(find.text('Pending Verification Requests'), findsOneWidget);
      expect(find.text('Recent Transactions'), findsOneWidget);

      // Verify zero prototype data or leaked fake names.
      expect(find.textContaining('prototype sample data'), findsNothing);
      expect(find.textContaining('Vikram Mehta'), findsNothing);
      expect(find.textContaining('Greenfield Heights'), findsNothing);
      expect(find.textContaining('140 Flats'), findsNothing);

      final bottomNav = tester.widget<BottomNavigationBar>(
        find.byType(BottomNavigationBar),
      );
      expect(bottomNav.items.length, 6);
      expect(
        bottomNav.items.map((item) => item.label),
        ['Dashboard', 'All Flats', 'Bills', 'Verify', 'Reports', 'Profile'],
      );
      expect(setup.requestedRoles, everyElement('treasurer'));
    },
  );

  testWidgets(
    'treasurer manages flats & commercial shops, inspects flat details, and adds a shop',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final setup = await _createTreasurerApp();
      addTearDown(setup.controller.dispose);
      addTearDown(setup.client.close);

      await tester.pumpWidget(setup.app);
      await tester.pumpAndSettle();

      await tester.tap(find.text('All Flats'));
      await tester.pumpAndSettle();

      expect(find.byType(TreasurerUnitsDirectoryScreen), findsOneWidget);
      expect(find.text('All Flats Directory'), findsOneWidget);
      expect(find.text('Flat A-101'), findsOneWidget);
      expect(find.text('Flat B-101'), findsOneWidget);
      expect(find.text('Wing A (1)'), findsOneWidget);
      expect(find.text('Wing B (1)'), findsOneWidget);

      await tester.tap(find.text('Flat A-101'));
      await tester.pumpAndSettle();
      expect(find.byType(TreasurerFlatDetailsScreen), findsOneWidget);
      expect(find.text('Flat A-101 Details'), findsOneWidget);
      expect(find.text('BILL-202612-A101'), findsNothing); // Date shown instead
      expect(find.text('December 2026'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Shops'));
      await tester.pumpAndSettle();
      expect(find.text('S-01 • Lotus Bakery'), findsOneWidget);
      expect(find.text('Add commercial shop'), findsOneWidget);

      await tester.tap(find.text('Add commercial shop'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).at(0), 's-02');
      await tester.enterText(find.byType(TextFormField).at(1), 'City Books');
      await tester.tap(find.text('Add shop'));
      await tester.pumpAndSettle();

      expect(setup.createdShops.length, 1);
      expect(setup.createdShops.first['shopNumber'], 'S-02');
      expect(setup.createdShops.first['shopName'], 'City Books');
      expect(find.text('S-02 • City Books'), findsOneWidget);
    },
  );

  testWidgets(
    'treasurer filters bills, views breakdown, and generates monthly residential and shop bills',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final setup = await _createTreasurerApp();
      addTearDown(setup.controller.dispose);
      addTearDown(setup.client.close);

      await tester.pumpWidget(setup.app);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Bills'));
      await tester.pumpAndSettle();
      expect(find.byType(TreasurerBillManagementScreen), findsOneWidget);
      expect(find.text('Maintenance Bills Management'), findsOneWidget);
      expect(find.textContaining('BILL-202612-A101'), findsOneWidget);
      expect(find.textContaining('SBILL-202612-S01'), findsOneWidget);

      await tester.ensureVisible(find.text('Commercial shops'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Commercial shops'));
      await tester.pumpAndSettle();
      expect(find.textContaining('SBILL-202612-S01'), findsOneWidget);
      expect(find.textContaining('BILL-202612-A101'), findsNothing);

      await tester.tap(find.textContaining('SBILL-202612-S01'));
      await tester.pumpAndSettle();
      expect(find.byType(TreasurerBillBreakdownScreen), findsOneWidget);
      expect(find.text('Bill Breakdown'), findsOneWidget);
      expect(find.text('Total Payable Amount'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Generate New Bills'));
      await tester.pumpAndSettle();
      expect(find.byType(TreasurerGenerateBillsScreen), findsOneWidget);
      expect(find.text('1. Select Billing Cycle'), findsOneWidget);
      expect(find.text('2. Configured Rate Rules'), findsOneWidget);

      final generateBtn = find.byKey(
        const ValueKey('treasurer-generate-bills-submit'),
      );
      await tester.ensureVisible(generateBtn);
      await tester.pumpAndSettle();
      await tester.tap(generateBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Generate Bills'));
      await tester.pumpAndSettle();
      expect(find.text('Bills Generated!'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(setup.billGenerations.contains('flat'), isTrue);

      await tester.tap(find.text('Generate New Bills'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Commercial Shops'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('treasurer-generate-bills-submit')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('treasurer-generate-bills-submit')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Generate Shop Bills'));
      await tester.pumpAndSettle();
      expect(find.text('Bills Generated!'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(setup.billGenerations.contains('shop'), isTrue);
    },
  );

  testWidgets(
    'treasurer approves offline payment, views generated receipt, and rejects invalid submission',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final setup = await _createTreasurerApp();
      addTearDown(setup.controller.dispose);
      addTearDown(setup.client.close);

      await tester.pumpWidget(setup.app);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Verify'));
      await tester.pumpAndSettle();
      expect(find.byType(TreasurerVerificationListScreen), findsOneWidget);
      expect(find.text('Pending (1)'), findsOneWidget);
      expect(find.text('Approved (1)'), findsOneWidget);

      await tester.tap(find.textContaining('Review & Decide'));
      await tester.pumpAndSettle();
      expect(find.byType(TreasurerVerificationDetailsScreen), findsOneWidget);
      expect(find.text('Verification Details'), findsOneWidget);
      expect(find.text('UTR-PENDING-777'), findsOneWidget);
      expect(find.text('Associated Bill Information'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Approve Offline Payment'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Approve Offline Payment'));
      await tester.pumpAndSettle();
      expect(find.text('Approve Payment'), findsOneWidget);
      await tester.tap(find.text('Confirm Approval'));
      await tester.pumpAndSettle();

      expect(setup.verifiedDecisions['pay-pending'], 'approve');
      expect(find.text('Pending (0)'), findsOneWidget);

      await tester.tap(find.text('Approved (2)'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('UTR-PENDING-777'));
      await tester.pumpAndSettle();
      // Let any confirmation SnackBar dismiss before tapping bottom action.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('View Generated Official Receipt'), findsOneWidget);
      await tester.ensureVisible(find.text('View Generated Official Receipt'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View Generated Official Receipt'));
      await tester.pumpAndSettle();
      expect(find.byType(TreasurerReceiptDetailsScreen), findsOneWidget);
      expect(find.text('Official Society Receipt'), findsOneWidget);
      expect(find.text('DIGITALLY VERIFIED RECEIPT'), findsOneWidget);
    },
  );

  testWidgets(
    'treasurer rejection flow requires reason and posts reject decision',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final setup = await _createTreasurerApp();
      addTearDown(setup.controller.dispose);
      addTearDown(setup.client.close);

      await tester.pumpWidget(setup.app);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Verify'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Review & Decide'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Reject with Reason'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Reject with Reason'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).last,
        'UTR not found in bank statement',
      );
      await tester.tap(find.text('Confirm Rejection'));
      await tester.pumpAndSettle();

      expect(setup.verifiedDecisions['pay-pending'], 'reject');
      expect(
        setup.rejectionReasons['pay-pending'],
        'UTR not found in bank statement',
      );
    },
  );

  testWidgets(
    'treasurer views reports, profile, transaction ledger, rates, switches role, and signs out cleanly',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final setup = await _createTreasurerApp();
      addTearDown(setup.controller.dispose);
      addTearDown(setup.client.close);

      await tester.pumpWidget(setup.app);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Reports'));
      await tester.pumpAndSettle();
      expect(find.byType(TreasurerReportsScreen), findsOneWidget);
      expect(find.text('Collection & Audit Reports'), findsOneWidget);
      expect(find.text('Wing-Wise Recovery Analysis'), findsOneWidget);
      expect(find.text('Payment Channel Distribution'), findsOneWidget);
      expect(find.textContaining('Top Outstanding Dues'), findsOneWidget);

      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      expect(find.byType(TreasurerProfileScreen), findsOneWidget);
      expect(find.text('Treasurer Profile'), findsOneWidget);
      expect(find.text('Meera Deshmukh'), findsOneWidget);
      expect(find.text('Open Society Transaction Ledger'), findsOneWidget);

      await tester.tap(find.text('Open Society Transaction Ledger'));
      await tester.pumpAndSettle();
      expect(find.byType(TreasurerTransactionLedgerScreen), findsOneWidget);
      expect(find.text('Society Transaction Ledger'), findsOneWidget);
      expect(find.text('2 Recorded Transactions'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Maintenance & Parking Rates'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Maintenance & Parking Rates'));
      await tester.pumpAndSettle();
      expect(find.byType(TreasurerRatesScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Switch Dashboard Role'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Switch Dashboard Role'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Resident dashboard'));
      await tester.pumpAndSettle();
      expect(find.byType(ResidentShell), findsOneWidget);

      await tester.tap(find.byTooltip('Switch dashboard'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Treasurer dashboard').last);
      await tester.pumpAndSettle();
      expect(find.byType(TreasurerAuthenticatedShell), findsOneWidget);

      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Sign Out'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign Out'));
      await tester.pumpAndSettle();
      expect(setup.controller.isAuthenticated, isFalse);
    },
  );

  testWidgets(
    'restored treasurer UI adapts without overflow on 320x568, 360x800, 430x932 and enlarged text',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final size in const [
        Size(320, 568),
        Size(360, 800),
        Size(430, 932),
      ]) {
        await tester.binding.setSurfaceSize(size);
        final setup = await _createTreasurerApp(textScale: size.width == 360 ? 1.25 : 1.0);
        await tester.pumpWidget(setup.app);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'Dashboard $size');

        for (final label in const [
          'All Flats',
          'Bills',
          'Verify',
          'Reports',
          'Profile',
        ]) {
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$label at $size');
        }
        await tester.pumpWidget(const SizedBox.shrink());
        setup.controller.dispose();
        setup.client.close();
      }
    },
  );
}

Future<
  ({
    Widget app,
    AuthController controller,
    ApiClient client,
    List<String> requestedRoles,
    List<Map<String, dynamic>> createdShops,
    List<String> billGenerations,
    Map<String, String> verifiedDecisions,
    Map<String, String> rejectionReasons,
  })
>
_createTreasurerApp({double textScale = 1.0}) async {
  final storage = _MemorySessionStorage();
  final requestedRoles = <String>[];
  final createdShops = <Map<String, dynamic>>[];
  final billGenerations = <String>[];
  final verifiedDecisions = <String, String>{};
  final rejectionReasons = <String, String>{};

  final shops = <Map<String, dynamic>>[
    {
      'id': 'shop-1',
      'societyId': 'society-1',
      'shopNumber': 'S-01',
      'shopName': 'Lotus Bakery',
      'isActive': true,
    },
  ];
  final bills = <Map<String, dynamic>>[
    {
      'id': 'bill-a101',
      'societyId': 'society-1',
      'unitType': 'flat',
      'transactionCategory': 'residential',
      'flatId': 'flat-a101',
      'flat': {'wing': 'A', 'flatNumber': '101'},
      'billNumber': 'BILL-202612-A101',
      'billingMonth': 12,
      'billingYear': 2026,
      'chargeBreakdown': {'maintenance': 2000, 'parking': 500},
      'totalAmount': 2500,
      'dueDate': '2026-12-20T18:29:59.999Z',
      'status': 'unpaid',
    },
    {
      'id': 'bill-b101',
      'societyId': 'society-1',
      'unitType': 'flat',
      'transactionCategory': 'residential',
      'flatId': 'flat-b101',
      'flat': {'wing': 'B', 'flatNumber': '101'},
      'billNumber': 'BILL-202612-B101',
      'billingMonth': 12,
      'billingYear': 2026,
      'chargeBreakdown': {'maintenance': 1500, 'parking': 0},
      'totalAmount': 1500,
      'dueDate': '2026-12-20T18:29:59.999Z',
      'status': 'paid',
    },
    {
      'id': 'bill-s01',
      'societyId': 'society-1',
      'unitType': 'shop',
      'transactionCategory': 'commercial',
      'flatId': null,
      'shopId': 'shop-1',
      'shop': {'id': 'shop-1', 'shopNumber': 'S-01', 'shopName': 'Lotus Bakery'},
      'billNumber': 'SBILL-202612-S01',
      'billingMonth': 12,
      'billingYear': 2026,
      'chargeBreakdown': {'maintenance': 3000, 'parking': 0},
      'totalAmount': 3000,
      'dueDate': '2026-12-20T18:29:59.999Z',
      'status': 'paid',
    },
  ];
  final payments = <Map<String, dynamic>>[
    {
      'id': 'pay-pending',
      'societyId': 'society-1',
      'unitType': 'flat',
      'transactionCategory': 'residential',
      'flatId': 'flat-a101',
      'wing': 'A',
      'flatNumber': '101',
      'billId': 'bill-a101',
      'billNumber': 'BILL-202612-A101',
      'paymentMethod': 'offline',
      'offlineMode': 'upi',
      'amount': 2500,
      'transactionReference': 'UTR-PENDING-777',
      'status': 'pending_verification',
      'verification': {'verificationDate': null, 'rejectionReason': null},
      'createdAt': '2026-12-11T10:00:00.000Z',
    },
    {
      'id': 'pay-done',
      'societyId': 'society-1',
      'unitType': 'shop',
      'transactionCategory': 'commercial',
      'shopId': 'shop-1',
      'shopNumber': 'S-01',
      'shopName': 'Lotus Bakery',
      'billId': 'bill-s01',
      'billNumber': 'SBILL-202612-S01',
      'paymentMethod': 'offline',
      'offlineMode': 'bank_transfer',
      'amount': 3000,
      'transactionReference': 'NEFT-SHOP-1',
      'status': 'completed',
      'verification': {
        'verificationDate': '2026-12-10T10:00:00.000Z',
        'rejectionReason': null,
      },
      'createdAt': '2026-12-09T10:00:00.000Z',
    },
  ];
  final receipts = <Map<String, dynamic>>[
    {
      'id': 'rcpt-shop',
      'societyId': 'society-1',
      'unitType': 'shop',
      'transactionCategory': 'commercial',
      'shopId': 'shop-1',
      'shopNumber': 'S-01',
      'shopName': 'Lotus Bakery',
      'billId': 'bill-s01',
      'billNumber': 'SBILL-202612-S01',
      'paymentId': 'pay-done',
      'chargeType': 'maintenance',
      'receiptNumber': 'RCT-SBILL-202612-S01-M',
      'amountReceived': 3000,
      'paymentDate': '2026-12-10T10:00:00.000Z',
      'issuedAt': '2026-12-10T10:00:00.000Z',
    },
  ];

  final client = ApiClient(
    sessionStorage: storage,
    baseUrl: 'https://api.example.test/api/v1',
    client: MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/auth/me')) {
        return _ok({
          'user': {
            'id': 'user-treasurer',
            'fullName': 'Meera Deshmukh',
            'username': 'B101-TRES',
            'email': 'meera@sunrise.test',
            'phone': '9811122233',
          },
          'memberships': [
            {
              'id': 'membership-treasurer',
              'societyId': 'society-1',
              'society': {'id': 'society-1', 'name': 'Sunrise Heights CHS'},
              'role': 'treasurer',
              'roles': ['treasurer', 'resident'],
              'status': 'active',
              'flatId': 'flat-b101',
              'flat': {'id': 'flat-b101', 'wing': 'B', 'flatNumber': '101'},
            },
          ],
        });
      }
      if (path.endsWith('/auth/logout')) {
        return _ok({'loggedOut': true});
      }
      final role = request.url.queryParameters['role'];
      requestedRoles.add(role ?? '');
      if (path.endsWith('/dashboard')) {
        if (role == 'resident') {
          return _ok({
            'dashboard': {
              'role': 'resident',
              'flatId': 'flat-b101',
              'bills': {
                'count': 1,
                'billedAmount': 1500,
                'outstandingAmount': 0,
                'overdueCount': 0,
                'overdueAmount': 0,
              },
              'collections': {'completedAmount': 1500},
              'pendingPaymentVerifications': {'count': 0, 'amount': 0},
              'recentBills': [],
              'recentPayments': [],
            },
          });
        }
        final pendingList = payments
            .where((p) => p['status'] == 'pending_verification')
            .toList();
        return _ok({
          'dashboard': {
            'role': 'treasurer',
            'flats': {'total': 2},
            'shops': {'total': shops.length, 'active': shops.length},
            'bills': {
              'count': bills.length,
              'billedAmount': 7000,
              'outstandingAmount': payments.any(
                    (p) =>
                        p['id'] == 'pay-pending' && p['status'] == 'completed',
                  )
                  ? 0
                  : 2500,
              'overdueCount': 0,
              'overdueAmount': 0,
            },
            'collections': {'completedAmount': 4500},
            'pendingPaymentVerifications': {
              'count': pendingList.length,
              'amount': pendingList.fold<num>(
                0,
                (s, p) => s + (p['amount'] as num),
              ),
            },
            'flatCompliance': {
              'billedFlats': 2,
              'fullyPaidFlats': 1,
              'flatsWithOutstanding': 1,
              'overdueFlats': 0,
            },
            'shopCompliance': {
              'billedShops': 1,
              'fullyPaidShops': 1,
              'shopsWithOutstanding': 0,
              'overdueShops': 0,
            },
            'residentialSummary': {
              'bills': {
                'count': 2,
                'billedAmount': 4000,
                'outstandingAmount': 2500,
                'overdueCount': 0,
                'overdueAmount': 0,
              },
              'collections': {'completedAmount': 1500},
              'pendingPaymentVerifications': {'count': pendingList.length, 'amount': 2500},
            },
            'shopSummary': {
              'bills': {
                'count': 1,
                'billedAmount': 3000,
                'outstandingAmount': 0,
                'overdueCount': 0,
                'overdueAmount': 0,
              },
              'collections': {'completedAmount': 3000},
              'pendingPaymentVerifications': {'count': 0, 'amount': 0},
            },
            'recentBills': bills,
            'recentPayments': payments,
          },
        });
      }
      if (path.endsWith('/maintenance-config')) {
        return _ok({
          'maintenanceConfig': {
            'maintenanceMethod': 'fixed_per_flat',
            'fixedMonthlyAmount': 2000,
            'parkingPerSlot': 500,
            'dueDay': 10,
          },
        });
      }
      if (path.endsWith('/shop-maintenance-config')) {
        return _ok({
          'shopMaintenanceConfig': {
            'fixedMonthlyAmount': 3000,
            'paymentCycle': 'monthly',
            'dueDay': 20,
            'interestRate': 18,
            'gracePeriodDays': 5,
            'interestEnabled': false,
          },
        });
      }
      if (path.endsWith('/flats/flat-a101')) {
        return _ok({
          'flat': {
            'id': 'flat-a101',
            'societyId': 'society-1',
            'wing': 'A',
            'flatNumber': '101',
            'flatType': '2BHK',
            'floor': 1,
            'areaSqFt': 900,
            'parkingNumber': 'P-A1',
          },
        });
      }
      if (path.endsWith('/flats/flat-b101')) {
        return _ok({
          'flat': {
            'id': 'flat-b101',
            'societyId': 'society-1',
            'wing': 'B',
            'flatNumber': '101',
            'flatType': '1BHK',
            'floor': 1,
            'areaSqFt': 600,
          },
        });
      }
      if (path.endsWith('/flats')) {
        return _ok({
          'flats': [
            {
              'id': 'flat-a101',
              'societyId': 'society-1',
              'wing': 'A',
              'flatNumber': '101',
              'flatType': '2BHK',
              'floor': 1,
              'areaSqFt': 900,
              'parkingNumber': 'P-A1',
            },
            {
              'id': 'flat-b101',
              'societyId': 'society-1',
              'wing': 'B',
              'flatNumber': '101',
              'flatType': '1BHK',
              'floor': 1,
              'areaSqFt': 600,
            },
          ],
        });
      }
      if (path.endsWith('/shops') && request.method == 'POST') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        createdShops.add(body);
        final added = {
          'id': 'shop-${shops.length + 1}',
          'societyId': 'society-1',
          'shopNumber': body['shopNumber'],
          'shopName': body['shopName'],
          'isActive': body['isActive'],
        };
        shops.add(added);
        return _ok({'shop': added}, status: 201);
      }
      if (path.endsWith('/shops')) {
        return _ok({'shops': shops});
      }
      if (path.endsWith('/bills/generate')) {
        billGenerations.add('flat');
        return _ok({'bills': bills.where((b) => b['unitType'] == 'flat').toList()}, status: 201);
      }
      if (path.endsWith('/shop-bills/generate')) {
        billGenerations.add('shop');
        return _ok({'bills': bills.where((b) => b['unitType'] == 'shop').toList()}, status: 201);
      }
      if (path.contains('/bills/')) {
        final id = path.split('/').last;
        return _ok({'bill': bills.firstWhere((b) => b['id'] == id)});
      }
      if (path.endsWith('/bills')) {
        final unitType = request.url.queryParameters['unitType'];
        final flatId = request.url.queryParameters['flatId'];
        final filtered = bills.where((b) {
          if (unitType != null && b['unitType'] != unitType) return false;
          if (flatId != null && b['flatId'] != flatId) return false;
          return true;
        }).toList();
        return _page('bills', filtered);
      }
      if (path.endsWith('/verification') && request.method == 'PATCH') {
        final id = path.split('/')[path.split('/').length - 2];
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final decision = body['decision'] as String;
        verifiedDecisions[id] = decision;
        final payment = payments.firstWhere((p) => p['id'] == id);
        if (decision == 'approve') {
          payment['status'] = 'completed';
          payment['verification'] = {
            'verificationDate': '2026-12-12T10:00:00.000Z',
            'rejectionReason': null,
          };
          final bill = bills.firstWhere((b) => b['id'] == payment['billId']);
          bill['status'] = 'paid';
          final newReceipt = {
            'id': 'rcpt-new-$id',
            'societyId': 'society-1',
            'unitType': 'flat',
            'transactionCategory': 'residential',
            'flatId': 'flat-a101',
            'billId': 'bill-a101',
            'billNumber': 'BILL-202612-A101',
            'paymentId': id,
            'chargeType': 'maintenance',
            'receiptNumber': 'RCT-202612-A101-M',
            'amountReceived': 2500,
            'paymentDate': '2026-12-12T10:00:00.000Z',
            'issuedAt': '2026-12-12T10:00:00.000Z',
          };
          receipts.add(newReceipt);
          return _ok({'payment': payment, 'receipts': [newReceipt]});
        } else {
          final reason = body['rejectionReason'] as String;
          rejectionReasons[id] = reason;
          payment['status'] = 'rejected';
          payment['verification'] = {
            'verificationDate': '2026-12-12T10:00:00.000Z',
            'rejectionReason': reason,
          };
          return _ok({'payment': payment, 'receipts': const []});
        }
      }
      if (path.endsWith('/payments')) {
        final status = request.url.queryParameters['status'];
        final billId = request.url.queryParameters['billId'];
        final flatId = request.url.queryParameters['flatId'];
        final filtered = payments.where((p) {
          if (status != null && p['status'] != status) return false;
          if (billId != null && p['billId'] != billId) return false;
          if (flatId != null && p['flatId'] != flatId) return false;
          return true;
        }).toList();
        return _page('payments', filtered);
      }
      if (path.contains('/receipts/')) {
        final id = path.split('/').last;
        return _ok({'receipt': receipts.firstWhere((r) => r['id'] == id)});
      }
      if (path.endsWith('/receipts')) {
        final flatId = request.url.queryParameters['flatId'];
        final filtered = receipts.where((r) {
          if (flatId != null && r['flatId'] != flatId) return false;
          return true;
        }).toList();
        return _page('receipts', filtered);
      }
      throw StateError('Unexpected API request: ${request.method} $path');
    }),
  );

  final controller = AuthController(
    repository: AuthRepository(apiClient: client, sessionStorage: storage),
  );
  await controller.restoreSession();

  return (
    app: FinanceRepositoryProvider(
      repository: FinanceRepository(apiClient: client),
      child: AuthProvider(
        controller: controller,
        child: MaterialApp(
          theme: AppTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          ),
          home: const AuthRouter(),
        ),
      ),
    ),
    controller: controller,
    client: client,
    requestedRoles: requestedRoles,
    createdShops: createdShops,
    billGenerations: billGenerations,
    verifiedDecisions: verifiedDecisions,
    rejectionReasons: rejectionReasons,
  );
}

http.Response _ok(Map<String, dynamic> data, {int status = 200}) =>
    http.Response(jsonEncode({'success': true, 'data': data}), status);

http.Response _page(String key, List<Map<String, dynamic>> items) => _ok({
  key: items,
  'pagination': {'page': 1, 'limit': 100, 'total': items.length, 'pages': 1},
});
