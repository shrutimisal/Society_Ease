import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/core/network/api_client.dart';
import 'package:frontend/core/storage/session_storage.dart';
import 'package:frontend/features/finance/data/finance_models.dart';
import 'package:frontend/features/finance/data/finance_repository.dart';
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
  test('maps current maintenance configuration fields and rates', () {
    final config = MaintenanceConfig.fromJson({
      'maintenanceMethod': 'by_bhk',
      'fixedMonthlyAmount': null,
      'bhkRates': [
        {'bhkType': '1BHK', 'amount': 2000},
        {'bhkType': '2BHK', 'amount': 3000},
      ],
      'paymentCycle': 'monthly',
      'interestRate': 1.5,
      'gracePeriodDays': 5,
      'dueDay': 10,
      'parkingPerSlot': 500,
      'maintenancePerSqFt': 0,
      'waterPerSqFt': 0,
      'sinkingFundPerSqFt': 0,
      'repairFundPerSqFt': 0,
      'otherPerFlat': 0,
    });

    expect(config.maintenanceMethod, 'by_bhk');
    expect(config.fixedMonthlyAmount, isNull);
    expect(config.bhkRates.map((rate) => rate.amount), [2000, 3000]);
    expect(config.paymentCycle, 'monthly');
    expect(config.interestRate, 1.5);
    expect(config.gracePeriodDays, 5);
    expect(config.dueDay, 10);
    expect(config.parkingPerSlot, 500);
  });

  test('previews fixed and BHK rates without applying legacy area rates', () {
    const flat = FinanceFlat(
      id: 'flat-1',
      societyId: 'society-1',
      wing: 'A',
      flatNumber: '101',
      areaSqFt: 800,
      flatType: '2BHK',
      maintenanceRateOverride: 99,
    );
    final bhkConfig = MaintenanceConfig.fromJson({
      'maintenanceMethod': 'by_bhk',
      'bhkRates': [
        {'bhkType': '2BHK', 'amount': 3000},
      ],
      'paymentCycle': 'monthly',
      'dueDay': 10,
      'parkingPerSlot': 500,
      'maintenancePerSqFt': 0,
      'waterPerSqFt': 0,
      'sinkingFundPerSqFt': 0,
      'repairFundPerSqFt': 0,
      'otherPerFlat': 0,
    });
    final fixedConfig = MaintenanceConfig.fromJson({
      'maintenanceMethod': 'fixed_per_flat',
      'fixedMonthlyAmount': 2400,
      'paymentCycle': 'monthly',
      'dueDay': 10,
      'parkingPerSlot': 500,
      'maintenancePerSqFt': 99,
      'waterPerSqFt': 0,
      'sinkingFundPerSqFt': 0,
      'repairFundPerSqFt': 0,
      'otherPerFlat': 0,
    });

    expect(maintenanceAmountForFlat(flat, bhkConfig), 3000);
    expect(maintenanceAmountForFlat(flat, fixedConfig), 2400);
    expect(
      maintenanceAmountForFlat(
        const FinanceFlat(
          id: 'flat-2',
          societyId: 'society-1',
          wing: 'A',
          flatNumber: '102',
          areaSqFt: 800,
          flatType: '3BHK',
        ),
        bhkConfig,
      ),
      isNull,
    );
  });

  test('maps society dashboard summaries without client-side totals', () async {
    final client = _client((request) async {
      expect(request.url.queryParameters, {'role': 'treasurer'});
      return http.Response(
        jsonEncode({
          'success': true,
          'data': {
            'dashboard': {
              'role': 'treasurer',
              'flats': {'total': 140},
              'bills': {
                'count': 140,
                'billedAmount': 420000,
                'outstandingAmount': 75000,
                'overdueCount': 3,
                'overdueAmount': 9000,
                'nextDueDate': '2027-01-10T18:29:59.999Z',
              },
              'collections': {'completedAmount': 345000},
              'pendingPaymentVerifications': {'count': 4, 'amount': 12000},
              'flatCompliance': {
                'billedFlats': 10,
                'fullyPaidFlats': 7,
                'flatsWithOutstanding': 3,
                'overdueFlats': 2,
              },
            },
          },
        }),
        200,
      );
    });

    final dashboard = await client.repository.getDashboard(
      'society-1',
      role: 'treasurer',
    );

    expect(dashboard.flatCount, 140);
    expect(dashboard.billedAmount, 420000);
    expect(dashboard.outstandingAmount, 75000);
    expect(dashboard.overdueCount, 3);
    expect(dashboard.overdueAmount, 9000);
    expect(dashboard.nextDueDate, DateTime.parse('2027-01-10T18:29:59.999Z'));
    expect(dashboard.collectedAmount, 345000);
    expect(dashboard.pendingVerificationCount, 4);
    expect(dashboard.flatCompliance?.fullyPaidFlats, 7);
    client.apiClient.close();
  });

  test(
    'dashboard summary defaults missing metrics to zero and due date to null',
    () {
      final dashboard = FinanceDashboard.fromJson({
        'role': 'resident',
        'bills': const <String, dynamic>{},
        'collections': const <String, dynamic>{},
        'pendingPaymentVerifications': const <String, dynamic>{},
      });

      expect(dashboard.billedAmount, 0);
      expect(dashboard.outstandingAmount, 0);
      expect(dashboard.overdueAmount, 0);
      expect(dashboard.collectedAmount, 0);
      expect(dashboard.pendingVerificationAmount, 0);
      expect(dashboard.pendingVerificationCount, 0);
      expect(dashboard.nextDueDate, isNull);
    },
  );

  test(
    'parses SEDMO billing snapshots from Resident and Treasurer dashboards',
    () async {
      final snapshot = {
        'areaSqFt': 600,
        'rates': {
          'maintenanceMethod': 'by_bhk',
          'maintenancePerSqFt': null,
          'fixedMonthlyAmount': null,
          'bhkRates': [
            {'bhkType': '1BHK', 'amount': 2000},
            {'bhkType': '2BHK', 'amount': 3000},
          ],
          'waterPerSqFt': 0,
          'sinkingFundPerSqFt': 0,
          'repairFundPerSqFt': 0,
          'parkingPerSlot': 500,
          'otherPerFlat': 0,
        },
        'flatMaintenanceOverrideApplied': false,
        'flatParkingOverrideApplied': false,
      };

      for (final role in ['resident', 'treasurer']) {
        final client = _client((request) async {
          expect(request.url.queryParameters, {'role': role});
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'dashboard': {
                  'role': role,
                  'bills': const {},
                  'collections': const {},
                  'recentBills': [
                    {
                      'id': 'bill-a102',
                      'societyId': 'society-1',
                      'flatId': 'flat-a102',
                      'billNumber': 'BILL-202611-A102',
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
                      'dueDate': '2026-11-10T18:29:59.999Z',
                      'status': 'overdue',
                      'billingCalculationSnapshot': snapshot,
                    },
                  ],
                  'recentPayments': [],
                },
              },
            }),
            200,
          );
        });

        final dashboard = await client.repository.getDashboard(
          'society-1',
          role: role,
        );
        final bill = dashboard.recentBills.single;
        expect(
          bill.billingCalculationSnapshot?.rates?.maintenanceMethod,
          'by_bhk',
        );
        expect(
          bill.billingCalculationSnapshot?.rates?.maintenancePerSqFt,
          isNull,
        );
        expect(
          bill.billingCalculationSnapshot?.rates?.fixedMonthlyAmount,
          isNull,
        );
        expect(
          bill.billingCalculationSnapshot?.rates?.bhkRates.map(
            (rate) => rate.amount,
          ),
          [2000, 3000],
        );
        expect(bill.billingCalculationSnapshot?.rates?.parkingPerSlot, 500);
        expect(bill.appliedRates, {
          'waterPerSqFt': 0,
          'sinkingFundPerSqFt': 0,
          'repairFundPerSqFt': 0,
          'parkingPerSlot': 500,
          'otherPerFlat': 0,
        });
        client.apiClient.close();
      }
    },
  );

  test(
    'keeps legacy and fixed-rate snapshots compatible and validates methods',
    () {
      final legacyBill = _snapshotBill({
        'maintenancePerSqFt': 2.5,
        'waterPerSqFt': 0,
      });
      expect(legacyBill.appliedRates['maintenancePerSqFt'], 2.5);
      expect(
        legacyBill.billingCalculationSnapshot?.rates?.maintenanceMethod,
        isNull,
      );

      final fixedBill = _snapshotBill({
        'maintenanceMethod': 'fixed_per_flat',
        'maintenancePerSqFt': null,
        'fixedMonthlyAmount': 2400,
        'parkingPerSlot': 500,
      });
      expect(
        fixedBill.billingCalculationSnapshot?.rates?.maintenanceMethod,
        'fixed_per_flat',
      );
      expect(fixedBill.appliedRates['fixedMonthlyAmount'], 2400);

      expect(
        () => _snapshotBill({'maintenanceMethod': 'per_sq_ft'}),
        throwsFormatException,
      );
      expect(
        () => _snapshotBill({'maintenancePerSqFt': '2.5'}),
        throwsFormatException,
      );
    },
  );

  test(
    'sends the selected role with all Resident finance operations',
    () async {
      final flat = {
        'id': 'flat-1',
        'societyId': 'society-1',
        'wing': 'A',
        'flatNumber': '102',
        'areaSqFt': 600,
        'flatType': '1BHK',
        'parkingNumber': null,
      };
      final bill = {
        'id': 'bill-1',
        'societyId': 'society-1',
        'flatId': 'flat-1',
        'billNumber': 'BILL-202611-A102',
        'billingMonth': 11,
        'billingYear': 2026,
        'chargeBreakdown': {'maintenance': 2500},
        'totalAmount': 2500,
        'dueDate': '2026-11-10T18:29:59.999Z',
        'status': 'overdue',
      };
      final payment = {
        'id': 'payment-1',
        'societyId': 'society-1',
        'flatId': 'flat-1',
        'billId': 'bill-1',
        'paymentMethod': 'offline',
        'amount': 2500,
        'status': 'pending_verification',
        'verification': {'verificationDate': null, 'rejectionReason': null},
        'createdAt': '2026-11-08T10:00:00.000Z',
      };
      final receipt = {
        'id': 'receipt-1',
        'societyId': 'society-1',
        'flatId': 'flat-1',
        'billId': 'bill-1',
        'paymentId': 'payment-1',
        'chargeType': 'maintenance',
        'receiptNumber': 'RCT-202611-A102-M',
        'amountReceived': 2500,
        'paymentDate': '2026-11-09T10:00:00.000Z',
        'issuedAt': '2026-11-09T10:00:00.000Z',
      };
      final maintenanceConfig = {
        'maintenanceMethod': 'by_bhk',
        'bhkRates': [
          {'bhkType': '1BHK', 'amount': 2000},
        ],
        'paymentCycle': 'monthly',
        'dueDay': 10,
        'parkingPerSlot': 500,
      };
      final client = _client((request) async {
        expect(request.url.queryParameters['role'], 'resident');
        final path = request.url.path;
        final data = switch (true) {
          _ when path.endsWith('/flats/flat-1') => {'flat': flat},
          _ when path.endsWith('/flats') => {'flats': []},
          _ when path.endsWith('/maintenance-config') => {
            'maintenanceConfig': maintenanceConfig,
          },
          _ when path.endsWith('/bills/bill-1/payments/offline') => {
            'payment': payment,
          },
          _ when path.endsWith('/bills/bill-1') => {'bill': bill},
          _ when path.endsWith('/bills') => {
            'bills': [],
            'pagination': {'page': 1, 'limit': 100, 'total': 0, 'pages': 0},
          },
          _ when path.endsWith('/payments/payment-1/verification') => {
            'payment': payment,
            'receipts': [],
          },
          _ when path.endsWith('/payments') => {
            'payments': [],
            'pagination': {'page': 1, 'limit': 100, 'total': 0, 'pages': 0},
          },
          _ when path.endsWith('/receipts/receipt-1') => {'receipt': receipt},
          _ when path.endsWith('/receipts') => {
            'receipts': [],
            'pagination': {'page': 1, 'limit': 100, 'total': 0, 'pages': 0},
          },
          _ => throw StateError('Unexpected finance request: ${request.url}'),
        };
        return http.Response(jsonEncode({'success': true, 'data': data}), 200);
      });

      await client.repository.listFlats('society-1', role: 'resident');
      await client.repository.getFlat('society-1', 'flat-1', role: 'resident');
      await client.repository.getMaintenanceConfig(
        'society-1',
        role: 'resident',
      );
      await client.repository.listBills('society-1', role: 'resident');
      await client.repository.getBill('society-1', 'bill-1', role: 'resident');
      await client.repository.listPayments('society-1', role: 'resident');
      await client.repository.submitOfflinePayment(
        'society-1',
        'bill-1',
        role: 'resident',
        offlineMode: 'cash',
      );
      await client.repository.listReceipts('society-1', role: 'resident');
      await client.repository.getReceipt(
        'society-1',
        'receipt-1',
        role: 'resident',
      );
      await client.repository.verifyPayment(
        'society-1',
        'payment-1',
        role: 'resident',
        approve: true,
      );
      client.apiClient.close();
    },
  );

  test('sends only edited per-flat rate overrides', () async {
    final client = _client((request) async {
      expect(request.method, 'PATCH');
      expect(request.url.queryParameters['role'], 'treasurer');
      expect(
        request.url.path,
        '/api/v1/societies/society-1/flats/flat-1/charges',
      );
      expect(jsonDecode(request.body), {'maintenanceRateOverride': 3.25});
      return http.Response(
        jsonEncode({
          'success': true,
          'data': {
            'flat': {
              'id': 'flat-1',
              'societyId': 'society-1',
              'wing': 'A',
              'flatNumber': 'A-101',
              'floor': 1,
              'areaSqFt': 800,
              'flatType': '2BHK',
              'parkingNumber': 'P-A-101',
              'maintenanceRateOverride': 3.25,
              'parkingChargeOverride': null,
            },
          },
        }),
        200,
      );
    });

    final flat = await client.repository.updateFlatChargeOverrides(
      'society-1',
      'flat-1',
      role: 'treasurer',
      maintenanceRateOverride: 3.25,
    );

    expect(flat.maintenanceRateOverride, 3.25);
    expect(flat.hasParking, isTrue);
    client.apiClient.close();
  });

  test(
    'submits offline method and reference without a client amount',
    () async {
      final client = _client((request) async {
        expect(request.method, 'POST');
        expect(request.url.queryParameters['role'], 'resident');
        expect(
          request.url.path,
          '/api/v1/societies/society-1/bills/bill-1/payments/offline',
        );
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body, {
          'offlineMode': 'upi',
          'transactionReference': 'UTR12345',
        });
        expect(body.containsKey('amount'), isFalse);
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'payment': {
                'id': 'payment-1',
                'societyId': 'society-1',
                'flatId': 'flat-1',
                'billId': 'bill-1',
                'paymentMethod': 'offline',
                'offlineMode': 'upi',
                'amount': 3500,
                'transactionReference': 'UTR12345',
                'status': 'pending_verification',
                'verification': {
                  'verificationDate': null,
                  'rejectionReason': null,
                },
                'createdAt': '2026-03-01T09:00:00.000Z',
              },
            },
          }),
          201,
        );
      });

      final payment = await client.repository.submitOfflinePayment(
        'society-1',
        'bill-1',
        role: 'resident',
        offlineMode: 'upi',
        transactionReference: 'UTR12345',
      );

      expect(payment.amount, 3500);
      expect(payment.status, 'pending_verification');
      client.apiClient.close();
    },
  );

  test(
    'creates and verifies Razorpay orders without exposing a secret',
    () async {
      final client = _client((request) async {
        expect(request.url.queryParameters['role'], 'resident');
        if (request.url.path.endsWith('/payments/razorpay/order')) {
          expect(request.method, 'POST');
          expect(request.body, isEmpty);
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'order': {
                  'paymentId': 'payment-online-1',
                  'orderId': 'order_test_1',
                  'amount': 350000,
                  'currency': 'INR',
                  'keyId': 'rzp_test_public',
                  'status': 'initiated',
                  'reused': true,
                },
              },
            }),
            200,
          );
        }
        expect(
          request.url.path,
          '/api/v1/societies/society-1/payments/razorpay/verify',
        );
        expect(request.method, 'POST');
        expect(jsonDecode(request.body), {
          'razorpay_order_id': 'order_test_1',
          'razorpay_payment_id': 'pay_test_1',
          'razorpay_signature': 'a' * 64,
        });
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'payment': {
                'id': 'payment-online-1',
                'societyId': 'society-1',
                'flatId': 'flat-1',
                'billId': 'bill-1',
                'paymentMethod': 'online',
                'amount': 3500,
                'status': 'completed',
                'verification': {
                  'verificationDate': null,
                  'rejectionReason': null,
                },
                'createdAt': '2026-03-01T09:00:00.000Z',
              },
              'receipts': const [],
            },
          }),
          200,
        );
      });

      final order = await client.repository.createRazorpayOrder(
        'society-1',
        'bill-1',
        role: 'resident',
      );
      expect(order.keyId, 'rzp_test_public');
      expect(order.amount, 350000);
      expect(order.reused, isTrue);

      final result = await client.repository.verifyRazorpayPayment(
        'society-1',
        role: 'resident',
        orderId: order.orderId,
        paymentId: 'pay_test_1',
        signature: 'a' * 64,
      );
      expect(result.payment.status, 'completed');
      client.apiClient.close();
    },
  );

  test(
    'parses distinct maintenance and parking receipts from verification',
    () async {
      final client = _client((request) async {
        expect(request.method, 'PATCH');
        expect(request.url.queryParameters['role'], 'treasurer');
        expect(
          request.url.path,
          '/api/v1/societies/society-1/payments/payment-1/verification',
        );
        expect(jsonDecode(request.body), {'decision': 'approve'});
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'payment': {
                'id': 'payment-1',
                'societyId': 'society-1',
                'flatId': 'flat-1',
                'billId': 'bill-1',
                'paymentMethod': 'offline',
                'offlineMode': 'upi',
                'amount': 3500,
                'transactionReference': 'UTR12345',
                'status': 'completed',
                'verification': {
                  'verificationDate': '2026-03-01T10:00:00.000Z',
                  'rejectionReason': null,
                },
                'createdAt': '2026-03-01T09:00:00.000Z',
              },
              'receipts': [
                {
                  'id': 'receipt-maintenance',
                  'societyId': 'society-1',
                  'flatId': 'flat-1',
                  'billId': 'bill-1',
                  'paymentId': 'payment-1',
                  'chargeType': 'maintenance',
                  'receiptNumber': 'RCT-BILL-M',
                  'amountReceived': 3000,
                  'paymentDate': '2026-03-01T10:00:00.000Z',
                  'issuedAt': '2026-03-01T10:00:00.000Z',
                },
                {
                  'id': 'receipt-parking',
                  'societyId': 'society-1',
                  'flatId': 'flat-1',
                  'billId': 'bill-1',
                  'paymentId': 'payment-1',
                  'chargeType': 'parking',
                  'receiptNumber': 'RCT-BILL-P',
                  'amountReceived': 500,
                  'paymentDate': '2026-03-01T10:00:00.000Z',
                  'issuedAt': '2026-03-01T10:00:00.000Z',
                },
              ],
            },
          }),
          200,
        );
      });

      final result = await client.repository.verifyPayment(
        'society-1',
        'payment-1',
        role: 'treasurer',
        approve: true,
      );

      expect(result.payment.status, 'completed');
      expect(result.receipts.map((receipt) => receipt.chargeType), [
        'maintenance',
        'parking',
      ]);
      expect(result.receipts.map((receipt) => receipt.amountReceived), [
        3000,
        500,
      ]);
      client.apiClient.close();
    },
  );
}

({ApiClient apiClient, FinanceRepository repository}) _client(
  Future<http.Response> Function(http.Request) handler,
) {
  final apiClient = ApiClient(
    sessionStorage: _MemorySessionStorage(),
    baseUrl: 'https://api.example.test/api/v1',
    client: MockClient(handler),
  );
  return (
    apiClient: apiClient,
    repository: FinanceRepository(apiClient: apiClient),
  );
}

FinanceBill _snapshotBill(Map<String, dynamic> rates) => FinanceBill.fromJson({
  'id': 'bill-1',
  'societyId': 'society-1',
  'flatId': 'flat-1',
  'billNumber': 'BILL-202611-A102',
  'billingMonth': 11,
  'billingYear': 2026,
  'chargeBreakdown': {'maintenance': 2500},
  'totalAmount': 2500,
  'dueDate': '2026-11-10T18:29:59.999Z',
  'status': 'overdue',
  'billingCalculationSnapshot': {'rates': rates},
});
