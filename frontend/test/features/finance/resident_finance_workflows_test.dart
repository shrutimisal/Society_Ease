import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/core/network/api_client.dart';
import 'package:frontend/core/storage/session_storage.dart';
import 'package:frontend/core/theme/app_theme.dart';
import 'package:frontend/features/auth/data/auth_models.dart';
import 'package:frontend/features/finance/data/finance_provider.dart';
import 'package:frontend/features/finance/data/finance_repository.dart';
import 'package:frontend/features/finance/screens/finance_role_shell.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _MemorySessionStorage implements SessionStorage {
  @override
  Future<void> deleteMembershipId() async {}
  @override
  Future<void> deleteDashboardSelection() async {}
  @override
  Future<void> deleteToken() async {}
  @override
  Future<String?> readMembershipId() async => null;
  @override
  Future<String?> readDashboardSelection() async => null;
  @override
  Future<String?> readToken() async => 'test-token';
  @override
  Future<void> writeMembershipId(String membershipId) async {}
  @override
  Future<void> writeDashboardSelection(String selection) async {}
  @override
  Future<void> writeToken(String token) async {}
}

void main() {
  testWidgets(
    'resident bill, offline payment, history, and receipt flows use scoped APIs',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final requests = <http.Request>[];
      Map<String, dynamic>? submittedBody;
      var paymentAttempts = 0;
      var submissionSucceeded = false;
      var paymentHistoryFailed = false;
      var receiptListFailed = false;
      final client = ApiClient(
        sessionStorage: _MemorySessionStorage(),
        baseUrl: 'https://api.example.test/api/v1',
        client: MockClient((request) async {
          requests.add(request);
          if (request.url.path.startsWith('/societies/')) {
            expect(request.url.queryParameters['role'], 'resident');
          }
          final path = request.url.path;
          dynamic data;
          if (path.endsWith('/dashboard')) {
            data = {
              'dashboard': {
                'role': 'resident',
                'flatId': 'flat-1',
                'bills': {
                  'count': 3,
                  'billedAmount': 6500,
                  'outstandingAmount': 5500,
                  'overdueCount': 1,
                  'overdueAmount': 2500,
                  'nextDueDate': '2027-01-10T18:29:59.999Z',
                },
                'collections': {'completedAmount': 1000},
                'pendingPaymentVerifications': !submissionSucceeded
                    ? {'count': 1, 'amount': 3000}
                    : {'count': 2, 'amount': 5500},
                'recentBills': [_bill('bill-1', 'overdue', 2500)],
                'recentPayments': [
                  _payment('payment-pending', 'pending_verification', 2500),
                ],
              },
            };
          } else if (path.endsWith('/bills/bill-1/payments/offline') &&
              request.method == 'POST') {
            submittedBody = jsonDecode(request.body) as Map<String, dynamic>;
            paymentAttempts++;
            if (paymentAttempts == 1) {
              return http.Response(
                jsonEncode({
                  'success': false,
                  'message': 'A payment is already awaiting verification.',
                }),
                409,
              );
            }
            submissionSucceeded = true;
            data = {
              'payment': _payment('payment-new', 'pending_verification', 2500),
            };
          } else if (path.contains('/bills/')) {
            data = {
              'bill': path.endsWith('/bill-paid')
                  ? _bill('bill-paid', 'paid', 1000)
                  : _bill('bill-1', 'overdue', 2500),
            };
          } else if (path.endsWith('/bills')) {
            data = {
              'bills': [
                _bill('bill-1', 'overdue', 2500),
                _bill('bill-paid', 'paid', 1000),
                _bill('bill-pending', 'unpaid', 3000),
              ],
              'pagination': {'page': 1, 'limit': 100, 'total': 3, 'pages': 1},
            };
          } else if (path.endsWith('/payments')) {
            final pendingOnly =
                request.url.queryParameters['status'] == 'pending_verification';
            if (!pendingOnly && !paymentHistoryFailed) {
              paymentHistoryFailed = true;
              return http.Response(
                jsonEncode({
                  'success': false,
                  'message': 'Payment history unavailable.',
                }),
                503,
              );
            }
            data = {
              'payments': pendingOnly
                  ? [
                      _payment(
                        'payment-pending',
                        'pending_verification',
                        3000,
                        billId: 'bill-pending',
                      ),
                      if (submissionSucceeded)
                        _payment('payment-new', 'pending_verification', 2500),
                    ]
                  : [
                      _payment(
                        'payment-complete',
                        'completed',
                        1000,
                        billId: 'bill-paid',
                      ),
                      _payment(
                        'payment-pending',
                        'pending_verification',
                        3000,
                        billId: 'bill-pending',
                      ),
                      _payment(
                        'payment-rejected',
                        'rejected',
                        500,
                        billId: 'bill-1',
                      ),
                    ],
              'pagination': {
                'page': 1,
                'limit': 100,
                'total': pendingOnly ? 1 : 3,
                'pages': 1,
              },
            };
          } else if (path.endsWith('/receipts/receipt-1')) {
            data = {'receipt': _receipt()};
          } else if (path.endsWith('/receipts')) {
            if (!receiptListFailed) {
              receiptListFailed = true;
              return http.Response(
                jsonEncode({
                  'success': false,
                  'message': 'Receipts unavailable.',
                }),
                503,
              );
            }
            data = {
              'receipts': [_receipt()],
              'pagination': {'page': 1, 'limit': 100, 'total': 1, 'pages': 1},
            };
          } else if (path.endsWith('/flats/flat-1')) {
            data = {
              'flat': {
                'id': 'flat-1',
                'societyId': 'society-1',
                'wing': 'A',
                'flatNumber': '101',
                'flatType': '1BHK',
                'floor': 1,
                'parkingNumber': 'A-P01',
              },
            };
          } else {
            throw StateError('Unexpected request: ${request.method} $path');
          }
          return http.Response(
            jsonEncode({'success': true, 'data': data}),
            200,
          );
        }),
      );
      addTearDown(client.close);
      const membership = SocietyMembership(
        id: 'membership-1',
        societyId: 'society-1',
        societyName: 'Demo Society',
        role: 'resident',
        roles: ['resident'],
        status: 'active',
        flatId: 'flat-1',
        flatNumber: '101',
        wing: 'A',
        flatType: '1BHK',
      );
      const user = AuthUser(
        id: 'user-1',
        fullName: 'Resident One',
        email: 'resident@example.test',
        username: 'A101-TEST',
        phone: '9876543210',
      );

      await tester.pumpWidget(
        FinanceRepositoryProvider(
          repository: FinanceRepository(apiClient: client),
          child: MaterialApp(
            theme: AppTheme.light,
            home: const FinanceRoleShell(membership: membership, user: user),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Recent bills'), findsOneWidget);
      expect(find.text('No bills yet'), findsNothing);
      await tester.drag(find.byType(ListView).first, const Offset(0, -500));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('resident-recent-bill-bill-1')));
      await tester.pumpAndSettle();
      expect(find.text('Bill details'), findsOneWidget);
      expect(find.text('Outstanding amount'), findsOneWidget);
      expect(
        requests.any((request) => request.url.path.endsWith('/bills/bill-1')),
        isTrue,
      );
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      await tester.drag(find.byType(ListView).first, const Offset(0, 700));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('View bills'));
      await tester.tap(find.text('View bills'));
      await tester.pumpAndSettle();
      expect(find.text('Choose a bill to pay'), findsNothing);
      expect(find.text('3 of 3 bills'), findsOneWidget);
      await tester.tap(find.text('Home').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Make payment'));
      await tester.tap(find.text('Make payment'));
      await tester.pumpAndSettle();
      expect(find.text('Choose a bill to pay'), findsOneWidget);
      expect(find.byKey(const Key('payment-choice-bill-1')), findsOneWidget);
      expect(find.byKey(const Key('payment-choice-bill-paid')), findsNothing);
      expect(
        find.byKey(const Key('payment-choice-bill-pending')),
        findsNothing,
      );

      await tester.tap(find.byKey(const Key('payment-choice-bill-1')));
      await tester.pumpAndSettle();
      expect(find.text('Regular maintenance'), findsOneWidget);
      expect(find.text('Parking maintenance'), findsOneWidget);
      expect(find.text('Amount due'), findsOneWidget);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Submit for verification'));
      await tester.pumpAndSettle();
      expect(
        find.text('Enter a valid reference (3–128 characters)'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextFormField), 'UTR12345');
      await tester.tap(find.text('Submit for verification'));
      await tester.pumpAndSettle();
      expect(
        find.text('A payment is already awaiting verification.'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('payment-choice-bill-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'UTR12345');
      await tester.tap(find.text('Submit for verification'));
      await tester.pumpAndSettle();
      expect(submittedBody, {
        'offlineMode': 'upi',
        'transactionReference': 'UTR12345',
      });
      expect(paymentAttempts, 2);
      expect(
        requests.where((request) => request.method == 'POST'),
        hasLength(2),
      );

      await tester.tap(find.text('Home').last);
      await tester.pumpAndSettle();
      expect(find.text('2 payments'), findsOneWidget);
      expect(find.text('₹5500'), findsAtLeastNWidgets(1));

      await tester.ensureVisible(find.text('Payment history'));
      await tester.tap(find.text('Payment history'));
      await tester.pumpAndSettle();
      expect(find.text('Try again'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Paid'), findsOneWidget);
      expect(find.text('Pending verification'), findsOneWidget);
      expect(find.text('Rejected'), findsOneWidget);
      expect(find.textContaining('Verified 15/12/2026'), findsOneWidget);
      expect(
        find.textContaining('Submitted 10/12/2026'),
        findsAtLeastNWidgets(1),
      );
      expect(find.textContaining('Reference: UTR-PAYMENT'), findsOneWidget);

      await tester.tap(find.text('Home').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('View receipts'));
      await tester.tap(find.text('View receipts'));
      await tester.pumpAndSettle();
      expect(find.text('Try again'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('RCT-2026-A101-M'), findsOneWidget);
      await tester.tap(find.text('RCT-2026-A101-M'));
      await tester.pumpAndSettle();
      expect(find.text('Digital receipt'), findsOneWidget);
      expect(find.text('Billing period'), findsOneWidget);
      expect(find.text('Payment reference'), findsOneWidget);
      expect(
        requests.any(
          (request) => request.url.path.endsWith('/receipts/receipt-1'),
        ),
        isTrue,
      );
      expect(
        requests.every(
          (request) => request.url.queryParameters['role'] == 'resident',
        ),
        isTrue,
      );
    },
  );
}

Map<String, dynamic> _bill(String id, String status, double amount) => {
  'id': id,
  'societyId': 'society-1',
  'flatId': 'flat-1',
  'billNumber': 'BILL-202611-A101',
  'billingMonth': 11,
  'billingYear': 2026,
  'chargeBreakdown': {
    'maintenance': amount - (id == 'bill-1' ? 500 : 0),
    'water': 0,
    'sinkingFund': 0,
    'repairFund': 0,
    'parking': id == 'bill-1' ? 500 : 0,
    'other': 0,
  },
  'totalAmount': amount,
  'dueDate': '2026-11-10T18:29:59.999Z',
  'status': status,
};

Map<String, dynamic> _payment(
  String id,
  String status,
  double amount, {
  String billId = 'bill-1',
}) => {
  'id': id,
  'societyId': 'society-1',
  'flatId': 'flat-1',
  'billId': billId,
  'billNumber': 'BILL-202611-A101',
  'paymentMethod': 'offline',
  'offlineMode': 'upi',
  'amount': amount,
  'transactionReference': status == 'completed'
      ? 'UTR-PAYMENT'
      : status == 'rejected'
      ? 'UTR-REJECTED'
      : null,
  'status': status,
  'verification': {
    'verificationDate': status == 'completed'
        ? '2026-12-15T10:00:00.000Z'
        : null,
    'rejectionReason': status == 'rejected' ? 'Reference mismatch' : null,
  },
  'createdAt': '2026-12-10T10:00:00.000Z',
};

Map<String, dynamic> _receipt() => {
  'id': 'receipt-1',
  'societyId': 'society-1',
  'flatId': 'flat-1',
  'billId': 'bill-paid',
  'paymentId': 'payment-complete',
  'chargeType': 'maintenance',
  'receiptNumber': 'RCT-2026-A101-M',
  'amountReceived': 1000,
  'paymentDate': '2026-12-15T10:00:00.000Z',
  'issuedAt': '2026-12-15T10:00:00.000Z',
};
