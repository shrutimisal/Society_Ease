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
  Future<void> deleteToken() async {}

  @override
  Future<String?> readMembershipId() async => null;

  @override
  Future<String?> readToken() async => 'test-token';

  @override
  Future<void> writeMembershipId(String membershipId) async {}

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
    final client = _client(
      (request) async => http.Response(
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
              },
              'collections': {'completedAmount': 345000},
              'pendingPaymentVerifications': {'count': 4, 'amount': 12000},
            },
          },
        }),
        200,
      ),
    );

    final dashboard = await client.repository.getDashboard('society-1');

    expect(dashboard.flatCount, 140);
    expect(dashboard.billedAmount, 420000);
    expect(dashboard.outstandingAmount, 75000);
    expect(dashboard.overdueCount, 3);
    expect(dashboard.overdueAmount, 9000);
    expect(dashboard.collectedAmount, 345000);
    expect(dashboard.pendingVerificationCount, 4);
    client.apiClient.close();
  });

  test('sends only edited per-flat rate overrides', () async {
    final client = _client((request) async {
      expect(request.method, 'PATCH');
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
        offlineMode: 'upi',
        transactionReference: 'UTR12345',
      );

      expect(payment.amount, 3500);
      expect(payment.status, 'pending_verification');
      client.apiClient.close();
    },
  );

  test(
    'parses distinct maintenance and parking receipts from verification',
    () async {
      final client = _client((request) async {
        expect(request.method, 'PATCH');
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
