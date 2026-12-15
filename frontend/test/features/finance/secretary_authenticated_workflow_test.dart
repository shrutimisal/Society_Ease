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
import 'package:frontend/features/finance/screens/secretary_authenticated_dashboard.dart';
import 'package:frontend/features/finance/screens/secretary_authenticated_shell.dart';
import 'package:frontend/features/finance/screens/secretary_pending_dues_screen.dart';
import 'package:frontend/features/finance/screens/secretary_reports_screens.dart';
import 'package:frontend/features/finance/screens/secretary_transactions_profile_screens.dart';
import 'package:frontend/features/finance/screens/secretary_units_directory_screen.dart';
import 'package:frontend/features/finance/screens/treasurer_authenticated_shell.dart';
import 'package:frontend/features/finance/screens/treasurer_bill_management_screen.dart';
import 'package:frontend/features/finance/screens/treasurer_common.dart';
import 'package:frontend/features/finance/screens/treasurer_profile_and_ledger_screens.dart';
import 'package:frontend/features/resident/screens/resident_shell.dart';
import 'package:frontend/features/secretary/screens/secretary_shell.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _MemorySessionStorage implements SessionStorage {
  String? token = 'secretary-token';
  String? membershipId = 'membership-secretary';
  String? dashboardSelection = 'membership-secretary:secretary';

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
    'authenticated secretary sees original Secretary Portal, 5-tab navigation, and zero Treasurer-only actions',
    (tester) async {
      final setup = await _createSecretaryApp();
      addTearDown(setup.controller.dispose);
      addTearDown(setup.client.close);

      await tester.pumpWidget(setup.app);
      await tester.pumpAndSettle();

      expect(find.byType(FinanceRoleShell), findsOneWidget);
      expect(find.byType(SecretaryAuthenticatedShell), findsOneWidget);
      expect(find.byType(SecretaryAuthenticatedDashboard), findsOneWidget);
      expect(find.byType(SecretaryShell), findsNothing);
      expect(find.byType(TreasurerAuthenticatedShell), findsNothing);

      expect(find.text('Secretary Portal'), findsOneWidget);
      expect(
        find.text('Kavita Kulkarni · Flat C-303 · Sunrise Heights CHS'),
        findsOneWidget,
      );
      expect(find.text('Secretary Governance Access'), findsOneWidget);
      expect(find.text('Total Collection'), findsOneWidget);
      expect(find.text('Pending Dues'), findsOneWidget);
      expect(find.text('Flats Compliance'), findsOneWidget);
      expect(find.text('Total shops'), findsOneWidget);
      expect(find.text('1 / 1'), findsOneWidget);
      expect(find.text('Total Billed'), findsOneWidget);
      expect(find.text('Overdue Bills'), findsOneWidget);
      expect(find.text('Residential vs Shop collections'), findsOneWidget);
      expect(find.text('Flat payment overview'), findsOneWidget);
      expect(find.text('Shop payment overview'), findsOneWidget);
      expect(find.text('Governance & Monitoring Sections'), findsOneWidget);
      expect(find.text('Recent Financial Activity'), findsOneWidget);

      // Ensure zero prototype data and zero Treasurer write controls.
      expect(find.textContaining('prototype sample data'), findsNothing);
      expect(find.textContaining('Anita Desai'), findsNothing);
      expect(find.textContaining('Greenfield Heights'), findsNothing);
      expect(find.textContaining('140 Flats'), findsNothing);
      expect(find.text('Generate New Bills'), findsNothing);
      expect(find.text('Generate Monthly Bills'), findsNothing);
      expect(find.text('Approve Offline Payment'), findsNothing);
      expect(find.text('Reject with Reason'), findsNothing);

      final bottomNav = tester.widget<BottomNavigationBar>(
        find.byType(BottomNavigationBar),
      );
      expect(bottomNav.items.length, 5);
      expect(
        bottomNav.items.map((item) => item.label),
        ['Dashboard', 'All Flats', 'Dues', 'Reports', 'Profile'],
      );
      expect(setup.requestedRoles, everyElement('secretary'));

      // Notifications button opens honest unavailable state.
      await tester.tap(find.byTooltip('Notices & Alerts'));
      await tester.pumpAndSettle();
      expect(find.byType(TreasurerNotificationsScreen), findsOneWidget);
      expect(find.text('Notifications Unavailable'), findsOneWidget);
    },
  );

  testWidgets(
    'secretary inspects read-only flat details and manages commercial shops directory',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final setup = await _createSecretaryApp();
      addTearDown(setup.controller.dispose);
      addTearDown(setup.client.close);

      await tester.pumpWidget(setup.app);
      await tester.pumpAndSettle();

      await tester.tap(find.text('All Flats'));
      await tester.pumpAndSettle();

      expect(find.byType(SecretaryUnitsDirectoryScreen), findsOneWidget);
      expect(find.text('Flat-Wise Payment Status'), findsOneWidget);
      expect(find.text('Flat A-101'), findsOneWidget);
      expect(find.text('Flat B-101'), findsOneWidget);
      expect(find.text('Wing A (1)'), findsOneWidget);
      expect(find.text('Wing B (1)'), findsOneWidget);

      // Open read-only flat bottom sheet and view read-only bill breakdown.
      await tester.tap(find.text('Flat A-101'));
      await tester.pumpAndSettle();
      expect(find.text('Outstanding Balance'), findsOneWidget);
      expect(find.text('Issued Bills (Read-Only)'), findsOneWidget);
      expect(
        find.textContaining('Secretary can configure society rates'),
        findsOneWidget,
      );
      expect(find.text('Edit flat rates'), findsNothing);
      await tester.tap(find.textContaining('BILL-202612-A101'));
      await tester.pumpAndSettle();
      expect(find.byType(TreasurerBillBreakdownScreen), findsOneWidget);
      expect(find.text('Approve Offline Payment'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Switch to commercial shops tab and add a shop.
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
    'secretary tracks pending dues across flats & shops and inspects financial reports without fake data',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final setup = await _createSecretaryApp();
      addTearDown(setup.controller.dispose);
      addTearDown(setup.client.close);

      await tester.pumpWidget(setup.app);
      await tester.pumpAndSettle();

      // Tab 2: Pending Dues & Defaulters
      await tester.tap(find.text('Dues'));
      await tester.pumpAndSettle();
      expect(find.byType(SecretaryPendingDuesScreen), findsOneWidget);
      expect(find.text('Pending Dues & Defaulters'), findsOneWidget);
      expect(find.text('Total Overdue Exposure'), findsOneWidget);
      expect(find.text('Flat A-101'), findsOneWidget);
      expect(find.text('Shop S-01 • Lotus Bakery'), findsOneWidget);
      expect(find.text('Log Reminder'), findsNothing);

      await tester.ensureVisible(find.text('Shops (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Shops (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Shop S-01 • Lotus Bakery'), findsOneWidget);
      expect(find.text('Flat A-101'), findsNothing);

      await tester.tap(find.text('View Bills'));
      await tester.pumpAndSettle();
      expect(find.byType(TreasurerBillBreakdownScreen), findsOneWidget);
      expect(find.text('SBILL-202612-S01'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Tab 3: Financial Reports
      await tester.tap(find.text('Reports'));
      await tester.pumpAndSettle();
      expect(find.byType(SecretaryFinancialReportsScreen), findsOneWidget);
      expect(find.text('Financial Reports'), findsOneWidget);
      expect(find.text('Live collection overview'), findsOneWidget);
      expect(find.text('Residential vs Commercial Breakdown'), findsOneWidget);
      expect(find.text('Verified Payment Channel Mix'), findsOneWidget);
      expect(find.text('Wing-Wise Recovery Health'), findsOneWidget);

      // No hardcoded expenses or simulated PDF export.
      expect(find.text('24/7 Security Agency Contract'), findsNothing);
      expect(find.text('Download Full Audit Pack (PDF)'), findsNothing);

      await tester.scrollUntilVisible(
        find.text('Overall Collection Overview'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Overall Collection Overview'));
      await tester.pumpAndSettle();
      expect(find.byType(SecretaryCollectionScreen), findsOneWidget);
      expect(
        find.text('Secretary View: Read-only summary of society collection'),
        findsOneWidget,
      );
      expect(find.text('Collection Realization Rate'), findsOneWidget);
      expect(find.text('Realized Collections by Charge Head'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Society Bills Overview (Read-Only)'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Society Bills Overview (Read-Only)'));
      await tester.pumpAndSettle();
      expect(find.byType(SecretaryBillsOverviewScreen), findsOneWidget);
      expect(
        find.textContaining('Secretary View: Read-only billing ledger'),
        findsOneWidget,
      );
      expect(find.text('Generate New Bills'), findsNothing);
      expect(find.text('Commercial shops'), findsOneWidget);
      await tester.ensureVisible(find.text('Commercial shops'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Commercial shops'));
      await tester.pumpAndSettle();
      expect(find.textContaining('SBILL-202612-S01'), findsOneWidget);
      expect(find.textContaining('BILL-202612-A101'), findsNothing);
    },
  );

  testWidgets(
    'secretary reviews read-only audit log, receipts, configures rates, switches role, and signs out',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final setup = await _createSecretaryApp();
      addTearDown(setup.controller.dispose);
      addTearDown(setup.client.close);

      await tester.pumpWidget(setup.app);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      expect(find.byType(SecretaryAuthenticatedProfileScreen), findsOneWidget);
      expect(find.text('Secretary Profile'), findsOneWidget);
      expect(find.text('Kavita Kulkarni'), findsOneWidget);

      await tester.ensureVisible(
        find.text('Society Audit & Transaction Log'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Society Audit & Transaction Log'));
      await tester.pumpAndSettle();
      expect(find.byType(SecretaryTransactionsScreen), findsOneWidget);
      expect(find.text('Society Audit & Transactions'), findsOneWidget);
      expect(find.text('Secretary View: Read-only audit log'), findsOneWidget);
      expect(find.text('Approve Offline Payment'), findsNothing);
      expect(find.text('Reject with Reason'), findsNothing);
      expect(find.text('View Receipt (RCT-202612-B101-M)'), findsOneWidget);
      await tester.tap(find.text('View Receipt (RCT-202612-B101-M)'));
      await tester.pumpAndSettle();
      expect(find.byType(TreasurerReceiptDetailsScreen), findsOneWidget);
      expect(find.text('Official Society Receipt'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Confirmed Society Receipts'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmed Society Receipts'));
      await tester.pumpAndSettle();
      expect(find.byType(TreasurerReceiptsArchiveScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Maintenance & Parking Rates'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Maintenance & Parking Rates'));
      await tester.pumpAndSettle();
      expect(find.byType(TreasurerRatesScreen), findsOneWidget);
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(setup.savedRates.length, 1);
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
      await tester.tap(find.text('Secretary dashboard').last);
      await tester.pumpAndSettle();
      expect(find.byType(SecretaryAuthenticatedShell), findsOneWidget);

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
    'restored secretary UI adapts without overflow on 320x568, 360x800, 430x932 and enlarged text',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final size in const [
        Size(320, 568),
        Size(360, 800),
        Size(430, 932),
      ]) {
        await tester.binding.setSurfaceSize(size);
        final setup = await _createSecretaryApp(
          textScale: size.width == 360 ? 1.25 : 1.0,
        );
        await tester.pumpWidget(setup.app);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'Dashboard at $size');

        for (final label in const [
          'All Flats',
          'Dues',
          'Reports',
          'Profile',
        ]) {
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$label at $size');
        }

        // Also inspect Shops directory and Flat details sheet at compact width.
        await tester.tap(find.text('All Flats'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Shops'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'Shops at $size');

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
    List<String> savedRates,
  })
>
_createSecretaryApp({double textScale = 1.0}) async {
  final storage = _MemorySessionStorage();
  final requestedRoles = <String>[];
  final createdShops = <Map<String, dynamic>>[];
  final savedRates = <String>[];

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
      'status': 'overdue',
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
      'chargeBreakdown': {'maintenance': 1500},
      'totalAmount': 1500,
      'dueDate': '2026-12-20T18:29:59.999Z',
      'status': 'paid',
    },
    {
      'id': 'sbill-1',
      'societyId': 'society-1',
      'unitType': 'shop',
      'transactionCategory': 'commercial',
      'shopId': 'shop-1',
      'shop': {'shopNumber': 'S-01', 'shopName': 'Lotus Bakery'},
      'billNumber': 'SBILL-202612-S01',
      'billingMonth': 12,
      'billingYear': 2026,
      'chargeBreakdown': {'maintenance': 3000},
      'totalAmount': 3000,
      'dueDate': '2026-12-20T18:29:59.999Z',
      'status': 'unpaid',
    },
  ];
  final payments = <Map<String, dynamic>>[
    {
      'id': 'pay-done',
      'societyId': 'society-1',
      'unitType': 'flat',
      'transactionCategory': 'residential',
      'flatId': 'flat-b101',
      'wing': 'B',
      'flatNumber': '101',
      'billId': 'bill-b101',
      'billNumber': 'BILL-202612-B101',
      'paymentMethod': 'online',
      'amount': 1500,
      'transactionReference': 'RZP-9001',
      'status': 'completed',
      'verification': {'verificationDate': '2026-12-06T10:00:00.000Z'},
      'createdAt': '2026-12-06T09:59:00.000Z',
    },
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
      'createdAt': '2026-12-10T11:30:00.000Z',
    },
  ];
  final receipts = <Map<String, dynamic>>[
    {
      'id': 'rcpt-1',
      'societyId': 'society-1',
      'unitType': 'flat',
      'transactionCategory': 'residential',
      'flatId': 'flat-b101',
      'wing': 'B',
      'flatNumber': '101',
      'billId': 'bill-b101',
      'billNumber': 'BILL-202612-B101',
      'paymentId': 'pay-done',
      'chargeType': 'maintenance',
      'receiptNumber': 'RCT-202612-B101-M',
      'amountReceived': 1500,
      'paymentDate': '2026-12-06T10:00:00.000Z',
      'issuedAt': '2026-12-06T10:00:00.000Z',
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
            'id': 'user-sec',
            'fullName': 'Kavita Kulkarni',
            'email': 'kavita@sunrise.test',
            'username': 'SHS-C303',
            'phone': '9820012345',
          },
          'memberships': [
            {
              'id': 'membership-secretary',
              'societyId': 'society-1',
              'society': {'id': 'society-1', 'name': 'Sunrise Heights CHS'},
              'role': 'secretary',
              'roles': ['resident', 'secretary'],
              'status': 'active',
              'flatId': 'flat-a101',
              'flat': {
                'id': 'flat-a101',
                'wing': 'C',
                'flatNumber': '303',
                'flatType': '2BHK',
                'floor': 3,
                'areaSqFt': 950,
              },
            },
          ],
        });
      }
      final requestedRole = request.url.queryParameters['role'];
      if (requestedRole != null) requestedRoles.add(requestedRole);

      if (path.endsWith('/auth/logout')) {
        return _ok({});
      }
      if (path.endsWith('/dashboard')) {
        if (requestedRole == 'resident') {
          return _ok({
            'dashboard': {
              'role': 'resident',
              'flatId': 'flat-a101',
              'bills': {
                'count': 1,
                'billedAmount': 2500,
                'outstandingAmount': 2500,
                'overdueCount': 1,
                'overdueAmount': 2500,
              },
              'collections': {'completedAmount': 0},
              'pendingPaymentVerifications': {'count': 1, 'amount': 2500},
              'recentBills': [bills.first],
              'recentPayments': [payments.last],
            },
          });
        }
        return _ok({
          'dashboard': {
            'role': 'secretary',
            'flats': {'total': 2},
            'shops': {'total': shops.length, 'active': shops.length},
            'bills': {
              'count': bills.length,
              'billedAmount': 7000,
              'outstandingAmount': 5500,
              'overdueCount': 1,
              'overdueAmount': 2500,
            },
            'collections': {'completedAmount': 1500},
            'pendingPaymentVerifications': {'count': 1, 'amount': 2500},
            'flatCompliance': {
              'billedFlats': 2,
              'fullyPaidFlats': 1,
              'flatsWithOutstanding': 1,
              'overdueFlats': 1,
            },
            'shopCompliance': {
              'billedShops': 1,
              'fullyPaidShops': 0,
              'shopsWithOutstanding': 1,
              'overdueShops': 0,
            },
            'residentialSummary': {
              'bills': {
                'count': 2,
                'billedAmount': 4000,
                'outstandingAmount': 2500,
                'overdueCount': 1,
                'overdueAmount': 2500,
              },
              'collections': {'completedAmount': 1500},
              'pendingPaymentVerifications': {'count': 1, 'amount': 2500},
            },
            'shopSummary': {
              'bills': {
                'count': 1,
                'billedAmount': 3000,
                'outstandingAmount': 3000,
                'overdueCount': 0,
                'overdueAmount': 0,
              },
              'collections': {'completedAmount': 0},
              'pendingPaymentVerifications': {'count': 0, 'amount': 0},
            },
            'combinedSummary': {
              'bills': {
                'count': 3,
                'billedAmount': 7000,
                'outstandingAmount': 5500,
                'overdueCount': 1,
                'overdueAmount': 2500,
              },
              'collections': {'completedAmount': 1500},
              'pendingPaymentVerifications': {'count': 1, 'amount': 2500},
            },
            'recentBills': bills,
            'recentPayments': payments,
          },
        });
      }
      if (path.endsWith('/maintenance-config')) {
        if (request.method == 'PATCH') savedRates.add('maintenance');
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
    savedRates: savedRates,
  );
}

http.Response _ok(Map<String, dynamic> data, {int status = 200}) =>
    http.Response(jsonEncode({'success': true, 'data': data}), status);

http.Response _page(String key, List<Map<String, dynamic>> items) => _ok({
  key: items,
  'pagination': {'page': 1, 'limit': 100, 'total': items.length, 'pages': 1},
});
