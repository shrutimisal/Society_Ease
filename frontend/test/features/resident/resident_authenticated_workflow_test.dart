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
import 'package:frontend/features/resident/screens/bill_details_screen.dart';
import 'package:frontend/features/resident/screens/offline_payment_screen.dart';
import 'package:frontend/features/resident/screens/receipt_details_screen.dart';
import 'package:frontend/features/resident/screens/resident_dashboard_screen.dart';
import 'package:frontend/features/resident/screens/resident_shell.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _MemorySessionStorage implements SessionStorage {
  String? token = 'resident-token';
  String? membershipId = 'membership-resident';
  String? dashboardSelection = 'membership-resident:resident';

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
  testWidgets('resident shell displays live dashboard and scopes API calls', (
    tester,
  ) async {
    final setup = await _createApp();
    addTearDown(setup.controller.dispose);
    addTearDown(setup.client.close);

    await tester.pumpWidget(setup.app);
    await tester.pumpAndSettle();

    expect(find.byType(ResidentShell), findsOneWidget);
    expect(find.text('Resident User'), findsOneWidget);
    expect(find.text('Flat A-101 · 1BHK · 610 sq.ft'), findsOneWidget);
    expect(find.text('Pending month'), findsOneWidget);
    expect(find.text('November 2026'), findsOneWidget);
    expect(find.text('No paid months'), findsOneWidget);
    expect(find.text('₹2,500'), findsAtLeastNWidgets(1));
    expect(find.text('Fake Payment'), findsNothing);
    expect(find.text('Upcoming Society Meeting'), findsNothing);
    expect(setup.requestedRoles, isNotEmpty);
    expect(setup.requestedRoles, everyElement('resident'));
    expect(setup.flatFilters, containsAll(['flat-101']));
  });

  testWidgets('resident can read bill details and charge breakdown', (
    tester,
  ) async {
    final setup = await _createApp();
    addTearDown(setup.controller.dispose);
    addTearDown(setup.client.close);

    await tester.pumpWidget(setup.app);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bills').last);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('BILL-2026-11-A101'));
    await tester.pumpAndSettle();

    expect(find.byType(BillDetailsScreen), findsOneWidget);
    expect(find.text('Charge Breakdown'), findsOneWidget);
    expect(find.text('Maintenance'), findsOneWidget);
    expect(find.text('Parking'), findsOneWidget);
    expect(setup.requestedRoles, everyElement('resident'));
  });

  testWidgets('offline submission uses API and refreshes resident data', (
    tester,
  ) async {
    final setup = await _createApp();
    addTearDown(setup.controller.dispose);
    addTearDown(setup.client.close);

    await tester.pumpWidget(setup.app);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Submit Offline'),
      300,
      scrollable: find.descendant(
        of: find.byType(ResidentDashboardScreen),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(find.text('Submit Offline'));
    await tester.pumpAndSettle();
    expect(find.byType(OfflinePaymentScreen), findsOneWidget);
    expect(find.textContaining('₹2,500'), findsAtLeastNWidgets(1));

    await tester.enterText(find.byType(TextFormField).first, 'UTR12345');
    await tester.tap(find.text('Submit for verification'));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Payment submitted'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(setup.submission['offlineMode'], 'upi');
    expect(setup.submission['transactionReference'], 'UTR12345');
    expect(setup.submission['role'], 'resident');
    expect(setup.paymentListCalls.single, greaterThanOrEqualTo(2));
    expect(find.byType(OfflinePaymentScreen), findsNothing);
    expect(setup.paymentListCalls.single, greaterThanOrEqualTo(3));
  });

  testWidgets('receipt details require a completed payment', (tester) async {
    final setup = await _createApp(includeReceipt: true);
    addTearDown(setup.controller.dispose);
    addTearDown(setup.client.close);

    await tester.pumpWidget(setup.app);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Receipts').last);
    await tester.pumpAndSettle();
    expect(find.text('RCPT-2026-001'), findsOneWidget);
    await tester.tap(find.text('RCPT-2026-001'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Official payment receipt'),
      200,
      scrollable: find.byType(Scrollable).last,
    );

    expect(find.byType(ReceiptDetailsScreen), findsOneWidget);
    expect(find.text('Official payment receipt'), findsOneWidget);
    expect(find.text('Completed'), findsNothing);
    expect(setup.requestedRoles, everyElement('resident'));
    expect(setup.flatFilters, contains('flat-101'));
  });

  testWidgets(
    'resident refresh shows retryable API errors without sample data',
    (tester) async {
      final setup = await _createApp(failDashboard: true);
      addTearDown(setup.controller.dispose);
      addTearDown(setup.client.close);

      await tester.pumpWidget(setup.app);
      await tester.pumpAndSettle();
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('A-402'), findsNothing);
      expect(find.text('₹34,000'), findsNothing);
    },
  );
}

Future<
  ({
    Widget app,
    AuthController controller,
    ApiClient client,
    List<String> requestedRoles,
    List<String> flatFilters,
    Map<String, dynamic> submission,
    List<int> paymentListCalls,
  })
>
_createApp({bool failDashboard = false, bool includeReceipt = false}) async {
  final storage = _MemorySessionStorage();
  final requestedRoles = <String>[];
  final flatFilters = <String>[];
  final submission = <String, dynamic>{};
  final paymentListCalls = <int>[0];
  var submitted = false;
  final client = ApiClient(
    sessionStorage: storage,
    baseUrl: 'https://api.example.test/api/v1',
    client: MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/auth/me')) {
        return _ok({
          'user': {
            'id': 'resident-user',
            'fullName': 'Resident User',
            'username': 'A101-USER',
            'email': 'resident@example.test',
            'phone': '9999999999',
          },
          'memberships': [
            {
              'id': 'membership-resident',
              'societyId': 'society-1',
              'society': {'id': 'society-1', 'name': 'Real Society'},
              'role': 'resident',
              'roles': ['resident'],
              'status': 'active',
              'flatId': 'flat-101',
              'flat': {'id': 'flat-101', 'flatNumber': 'A-101'},
            },
          ],
        });
      }
      final role = request.url.queryParameters['role'];
      requestedRoles.add(role ?? '');
      if (path.endsWith('/dashboard')) {
        if (failDashboard) return http.Response('unavailable', 503);
        return _ok({
          'dashboard': {
            'role': 'resident',
            'flatId': 'flat-101',
            'flats': {'total': 1},
            'bills': {
              'count': 1,
              'billedAmount': 2500,
              'outstandingAmount': 2500,
              'overdueCount': 0,
              'overdueAmount': 0,
              'nextDueDate': '2026-12-10T18:29:59.999Z',
            },
            'collections': {'completedAmount': 0},
            'pendingPaymentVerifications': submitted
                ? {'count': 1, 'amount': 2500}
                : {'count': 0, 'amount': 0},
            'recentBills': [_billJson()],
            'recentPayments': submitted
                ? [_paymentJson(status: 'pending_verification')]
                : [],
          },
        });
      }
      if (path.endsWith('/flats/flat-101')) {
        return _ok({
          'flat': {
            'id': 'flat-101',
            'societyId': 'society-1',
            'wing': 'A',
            'flatNumber': 'A-101',
            'floor': 1,
            'areaSqFt': 610,
            'flatType': '1BHK',
            'parkingNumber': null,
          },
        });
      }
      if (path.endsWith('/bills/bill-1')) return _ok({'bill': _billJson()});
      if (path.endsWith('/bills')) {
        flatFilters.add(request.url.queryParameters['flatId'] ?? '');
        return _page('bills', [_billJson()]);
      }
      if (path.endsWith('/payments')) {
        paymentListCalls[0]++;
        flatFilters.add(request.url.queryParameters['flatId'] ?? '');
        return _page(
          'payments',
          submitted
              ? [_paymentJson(status: 'pending_verification')]
              : includeReceipt
              ? [_paymentJson(status: 'completed')]
              : <Map<String, dynamic>>[],
        );
      }
      if (path.endsWith('/receipts/receipt-1')) {
        return _ok({'receipt': _receiptJson()});
      }
      if (path.endsWith('/receipts')) {
        flatFilters.add(request.url.queryParameters['flatId'] ?? '');
        return _page('receipts', includeReceipt ? [_receiptJson()] : []);
      }
      if (path.endsWith('/payments/offline') && request.method == 'POST') {
        submitted = true;
        submission.addAll(jsonDecode(request.body) as Map<String, dynamic>);
        submission['role'] = role;
        return _ok({
          'payment': _paymentJson(status: 'pending_verification'),
        }, status: 201);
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
        child: MaterialApp(theme: AppTheme.light, home: const AuthRouter()),
      ),
    ),
    controller: controller,
    client: client,
    requestedRoles: requestedRoles,
    flatFilters: flatFilters,
    submission: submission,
    paymentListCalls: paymentListCalls,
  );
}

http.Response _ok(Map<String, dynamic> data, {int status = 200}) =>
    http.Response(jsonEncode({'success': true, 'data': data}), status);

http.Response _page(String key, List<Map<String, dynamic>> items) => _ok({
  key: items,
  'pagination': {'page': 1, 'limit': 100, 'total': items.length, 'pages': 1},
});

Map<String, dynamic> _billJson() => {
  'id': 'bill-1',
  'societyId': 'society-1',
  'flatId': 'flat-101',
  'flat': {'flatNumber': 'A-101'},
  'billNumber': 'BILL-2026-11-A101',
  'billingMonth': 11,
  'billingYear': 2026,
  'chargeBreakdown': {
    'maintenance': 2000,
    'water': 0,
    'sinkingFund': 0,
    'repairFund': 0,
    'parking': 500,
    'other': 0,
  },
  'totalAmount': 2500,
  'dueDate': '2026-12-10T18:29:59.999Z',
  'status': 'unpaid',
};

Map<String, dynamic> _paymentJson({required String status}) => {
  'id': 'payment-1',
  'societyId': 'society-1',
  'flatId': 'flat-101',
  'billId': 'bill-1',
  'billNumber': 'BILL-2026-11-A101',
  'paymentMethod': 'offline',
  'offlineMode': 'upi',
  'amount': 2500,
  'transactionReference': 'UTR12345',
  'status': status,
  'verification': {'verificationDate': null, 'rejectionReason': null},
  'createdAt': '2026-11-09T12:00:00.000Z',
};

Map<String, dynamic> _receiptJson() => {
  'id': 'receipt-1',
  'societyId': 'society-1',
  'flatId': 'flat-101',
  'billId': 'bill-1',
  'paymentId': 'payment-1',
  'chargeType': 'maintenance',
  'receiptNumber': 'RCPT-2026-001',
  'amountReceived': 2500,
  'paymentDate': '2026-11-10T12:00:00.000Z',
  'issuedAt': '2026-11-10T12:01:00.000Z',
};
