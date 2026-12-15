import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/core/network/api_client.dart';
import 'package:frontend/core/storage/session_storage.dart';
import 'package:frontend/core/theme/app_theme.dart';
import 'package:frontend/features/auth/data/auth_controller.dart';
import 'package:frontend/features/auth/data/auth_models.dart';
import 'package:frontend/features/auth/data/auth_provider.dart';
import 'package:frontend/features/auth/data/auth_repository.dart';
import 'package:frontend/features/auth/screens/auth_router.dart';
import 'package:frontend/features/finance/data/finance_models.dart';
import 'package:frontend/features/finance/data/finance_provider.dart';
import 'package:frontend/features/finance/data/finance_repository.dart';
import 'package:frontend/features/finance/screens/finance_role_shell.dart';
import 'package:frontend/features/resident/screens/payment_method_screen.dart';
import 'package:frontend/features/resident/screens/receipt_details_screen.dart';
import 'package:frontend/features/resident/screens/resident_shell.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _MemorySessionStorage implements SessionStorage {
  String? token = 'session-token';
  String? membershipId = 'membership-1';
  String? dashboardSelection;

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

Map<String, dynamic> _shopJson({
  required String id,
  required String shopNumber,
  String? shopName,
  bool isActive = true,
}) => {
  'id': id,
  'societyId': 'society-1',
  'shopNumber': shopNumber,
  'shopName': shopName,
  'isActive': isActive,
};

Map<String, dynamic> _shopBillJson({
  required String id,
  required String shopId,
  required String shopNumber,
  String? shopName,
  required double amount,
  required String status,
  String? billNumber,
}) => {
  'id': id,
  'societyId': 'society-1',
  'unitType': 'shop',
  'transactionCategory': 'commercial',
  'flatId': null,
  'shopId': shopId,
  'shop': _shopJson(id: shopId, shopNumber: shopNumber, shopName: shopName),
  'billNumber': billNumber ?? 'SBILL-202612-$shopNumber',
  'billingMonth': 12,
  'billingYear': 2026,
  'chargeBreakdown': {
    'maintenance': amount,
    'water': 0,
    'sinkingFund': 0,
    'repairFund': 0,
    'parking': 0,
    'other': 0,
  },
  'totalAmount': amount,
  'dueDate': '2026-12-20T18:29:59.999Z',
  'status': status,
  'billingCalculationSnapshot': {
    'areaSqFt': null,
    'rates': {
      'maintenanceMethod': 'fixed_per_shop',
      'fixedMonthlyAmount': amount,
      'dueDay': 20,
      'interestRate': 18,
      'gracePeriodDays': 5,
      'interestEnabled': false,
    },
  },
};

Map<String, dynamic> _flatBillJson({
  required String id,
  required double amount,
  required String status,
}) => {
  'id': id,
  'societyId': 'society-1',
  'unitType': 'flat',
  'transactionCategory': 'residential',
  'flatId': 'flat-1',
  'flat': {
    'id': 'flat-1',
    'societyId': 'society-1',
    'wing': 'A',
    'flatNumber': '101',
    'flatType': '2BHK',
    'areaSqFt': 900,
  },
  'shopId': null,
  'billNumber': 'BILL-202612-A101',
  'billingMonth': 12,
  'billingYear': 2026,
  'chargeBreakdown': {
    'maintenance': amount,
    'water': 0,
    'sinkingFund': 0,
    'repairFund': 0,
    'parking': 0,
    'other': 0,
  },
  'totalAmount': amount,
  'dueDate': '2026-12-10T18:29:59.999Z',
  'status': status,
  'billingCalculationSnapshot': {
    'areaSqFt': 900,
    'rates': {
      'maintenanceMethod': 'fixed_per_flat',
      'fixedMonthlyAmount': amount,
    },
  },
};

void main() {
  group('Shop Owner & Dual-Unit Models', () {
    test('dual-unit resident omits shop_owner dashboard switch and parses shop bills', () {
      final dual = SocietyMembership.fromJson({
        'id': 'membership-1',
        'societyId': 'society-1',
        'society': {'id': 'society-1', 'name': 'Lotus Residency'},
        'role': 'resident',
        'roles': ['resident', 'shop_owner'],
        'status': 'active',
        'flatId': 'flat-1',
        'flat': {'id': 'flat-1', 'flatNumber': '101', 'wing': 'A'},
        'shopIds': ['shop-1', 'shop-2'],
        'shops': [
          _shopJson(id: 'shop-1', shopNumber: 'S-01', shopName: 'Fresh Mart'),
          _shopJson(id: 'shop-2', shopNumber: 'S-02', shopName: 'City Pharma'),
        ],
      });

      expect(dual.hasFlat, isTrue);
      expect(dual.hasShops, isTrue);
      expect(dual.shopIds, ['shop-1', 'shop-2']);
      expect(dual.shops.length, 2);
      // Must NOT introduce shop_owner switch for dual-unit resident
      expect(dual.dashboardRoles, ['resident']);

      final shopOnly = SocietyMembership.fromJson({
        'id': 'membership-2',
        'societyId': 'society-1',
        'society': {'id': 'society-1', 'name': 'Lotus Residency'},
        'role': 'shop_owner',
        'roles': ['shop_owner'],
        'status': 'active',
        'flatId': null,
        'shopIds': ['shop-1'],
        'shops': [_shopJson(id: 'shop-1', shopNumber: 'S-01')],
      });
      expect(shopOnly.hasFlat, isFalse);
      expect(shopOnly.hasShops, isTrue);
      expect(shopOnly.dashboardRoles, ['shop_owner']);

      final parsedBill = FinanceBill.fromJson(
        _shopBillJson(
          id: 'bill-s1',
          shopId: 'shop-1',
          shopNumber: 'S-01',
          shopName: 'Fresh Mart',
          amount: 3000,
          status: 'unpaid',
        ),
      );
      expect(parsedBill.isShopBill, isTrue);
      expect(parsedBill.isCommercial, isTrue);
      expect(parsedBill.flatId, isNull);
      expect(parsedBill.shopId, 'shop-1');
      expect(parsedBill.unitDisplayLabel, 'Shop S-01 • Fresh Mart');
    });
  });

  group('Dual-Unit Resident & Shop-Only Workflows', () {
    testWidgets(
      'resident with 1 flat + 2 shops sees residential card + 2 separate shop cards with independent Pay Now and no dashboard switch',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 915));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final storage = _MemorySessionStorage();
        final shop1Bill = _shopBillJson(
          id: 'bill-shop-1',
          shopId: 'shop-1',
          shopNumber: 'S-01',
          shopName: 'Fresh Mart',
          amount: 3000,
          status: 'unpaid',
        );
        final shop2Bill = _shopBillJson(
          id: 'bill-shop-2',
          shopId: 'shop-2',
          shopNumber: 'S-02',
          shopName: 'City Pharma',
          amount: 3500,
          status: 'unpaid',
        );
        final flatBill = _flatBillJson(
          id: 'bill-flat-1',
          amount: 2200,
          status: 'unpaid',
        );
        final shop1Receipt = {
          'id': 'receipt-shop-1',
          'societyId': 'society-1',
          'unitType': 'shop',
          'transactionCategory': 'commercial',
          'flatId': null,
          'shopId': 'shop-1',
          'shopNumber': 'S-01',
          'shopName': 'Fresh Mart',
          'billId': 'bill-shop-1',
          'billNumber': 'SBILL-202612-S-01',
          'paymentId': 'pay-shop-1',
          'chargeType': 'maintenance',
          'receiptNumber': 'RCT-SBILL-202612-S-01-M',
          'amountReceived': 3000,
          'issuedAt': '2026-12-12T10:00:00.000Z',
        };

        final client = ApiClient(
          sessionStorage: storage,
          baseUrl: 'https://api.example.test/api/v1',
          client: MockClient((request) async {
            final path = request.url.path;
            if (path.endsWith('/auth/me')) {
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {
                    'user': {
                      'id': 'user-1',
                      'fullName': 'Ananya Kulkarni',
                      'username': 'A-101-LOTUS',
                    },
                    'memberships': [
                      {
                        'id': 'membership-1',
                        'societyId': 'society-1',
                        'society': {
                          'id': 'society-1',
                          'name': 'Lotus Residency',
                        },
                        'role': 'resident',
                        'roles': ['resident', 'shop_owner'],
                        'status': 'active',
                        'flatId': 'flat-1',
                        'flat': {
                          'id': 'flat-1',
                          'wing': 'A',
                          'flatNumber': '101',
                          'flatType': '2BHK',
                        },
                        'shopIds': ['shop-1', 'shop-2'],
                        'shops': [
                          _shopJson(
                            id: 'shop-1',
                            shopNumber: 'S-01',
                            shopName: 'Fresh Mart',
                          ),
                          _shopJson(
                            id: 'shop-2',
                            shopNumber: 'S-02',
                            shopName: 'City Pharma',
                          ),
                        ],
                      },
                    ],
                  },
                }),
                200,
              );
            }
            if (path.endsWith('/dashboard')) {
              expect(request.url.queryParameters['role'], 'resident');
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {
                    'dashboard': {
                      'role': 'resident',
                      'flatId': 'flat-1',
                      'shopIds': ['shop-1', 'shop-2'],
                      'bills': {
                        'count': 1,
                        'billedAmount': 2200,
                        'outstandingAmount': 2200,
                        'overdueCount': 0,
                        'overdueAmount': 0,
                      },
                      'collections': {'completedAmount': 0},
                      'pendingPaymentVerifications': {
                        'count': 0,
                        'amount': 0,
                      },
                      'recentBills': [flatBill],
                      'recentPayments': [],
                      'shops': [
                        {
                          'shop': _shopJson(
                            id: 'shop-1',
                            shopNumber: 'S-01',
                            shopName: 'Fresh Mart',
                          ),
                          'bills': {
                            'count': 1,
                            'billedAmount': 3000,
                            'outstandingAmount': 3000,
                            'overdueCount': 0,
                            'overdueAmount': 0,
                          },
                          'collections': {'completedAmount': 0},
                          'pendingPaymentVerifications': {
                            'count': 0,
                            'amount': 0,
                          },
                          'currentBill': shop1Bill,
                        },
                        {
                          'shop': _shopJson(
                            id: 'shop-2',
                            shopNumber: 'S-02',
                            shopName: 'City Pharma',
                          ),
                          'bills': {
                            'count': 1,
                            'billedAmount': 3500,
                            'outstandingAmount': 3500,
                            'overdueCount': 0,
                            'overdueAmount': 0,
                          },
                          'collections': {'completedAmount': 0},
                          'pendingPaymentVerifications': {
                            'count': 0,
                            'amount': 0,
                          },
                          'currentBill': shop2Bill,
                        },
                      ],
                    },
                  },
                }),
                200,
              );
            }
            if (path.endsWith('/flats/flat-1')) {
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {
                    'flat': {
                      'id': 'flat-1',
                      'societyId': 'society-1',
                      'wing': 'A',
                      'flatNumber': '101',
                      'flatType': '2BHK',
                      'areaSqFt': 900,
                    },
                  },
                }),
                200,
              );
            }
            if (path.endsWith('/shops')) {
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {
                    'shops': [
                      _shopJson(
                        id: 'shop-1',
                        shopNumber: 'S-01',
                        shopName: 'Fresh Mart',
                      ),
                      _shopJson(
                        id: 'shop-2',
                        shopNumber: 'S-02',
                        shopName: 'City Pharma',
                      ),
                    ],
                  },
                }),
                200,
              );
            }
            if (path.endsWith('/bills')) {
              expect(request.url.queryParameters['flatId'], isNull);
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {
                    'bills': [flatBill, shop1Bill, shop2Bill],
                    'pagination': {'page': 1, 'limit': 100, 'total': 3},
                  },
                }),
                200,
              );
            }
            if (path.endsWith('/payments')) {
              expect(request.url.queryParameters['flatId'], isNull);
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {
                    'payments': [],
                    'pagination': {'page': 1, 'limit': 100, 'total': 0},
                  },
                }),
                200,
              );
            }
            if (path.endsWith('/receipts')) {
              expect(request.url.queryParameters['flatId'], isNull);
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {
                    'receipts': [shop1Receipt],
                    'pagination': {'page': 1, 'limit': 100, 'total': 1},
                  },
                }),
                200,
              );
            }
            throw StateError('Unexpected request: ${request.url}');
          }),
        );

        final controller = AuthController(
          repository: AuthRepository(apiClient: client, sessionStorage: storage),
        );
        addTearDown(controller.dispose);
        addTearDown(client.close);
        await controller.restoreSession();

        await tester.pumpWidget(
          FinanceRepositoryProvider(
            repository: FinanceRepository(apiClient: client),
            child: AuthProvider(
              controller: controller,
              child: MaterialApp(
                theme: AppTheme.light,
                home: const AuthRouter(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Choose a dashboard'), findsNothing);
        expect(find.byType(ResidentShell), findsOneWidget);
        expect(find.text('Switch dashboard'), findsNothing);
        expect(find.text('TOTAL OUTSTANDING DUES'), findsOneWidget);
        expect(find.text('₹2,200'), findsWidgets);
        expect(find.text('Commercial Shop Maintenance'), findsOneWidget);
        expect(find.text('S-01 • Fresh Mart'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('S-02 • City Pharma'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('S-02 • City Pharma'), findsOneWidget);
        expect(find.text('₹3,000'), findsWidgets);
        expect(find.text('₹3,500'), findsWidgets);
        await tester.scrollUntilVisible(
          find.text('Pay Now · Shop S-01'),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Pay Now · Shop S-01'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Pay Now · Shop S-02'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Pay Now · Shop S-02'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('Pay Now · Shop S-01'),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Pay Now · Shop S-01'));
        await tester.pumpAndSettle();

        expect(find.byType(PaymentMethodScreen), findsOneWidget);
        expect(find.textContaining('SBILL-202612-S-01'), findsWidgets);
        expect(find.text('₹3,000'), findsWidgets);
      },
    );

    testWidgets(
      'shop-only owner opens dedicated Shop Owner dashboard, views commercial receipts, and never fetches flats',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 915));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final storage = _MemorySessionStorage();
        final shopBill = _shopBillJson(
          id: 'bill-shop-1',
          shopId: 'shop-1',
          shopNumber: 'S-01',
          shopName: 'Alpha Traders',
          amount: 4000,
          status: 'paid',
        );
        final shopPayment = {
          'id': 'pay-shop-1',
          'societyId': 'society-1',
          'unitType': 'shop',
          'transactionCategory': 'commercial',
          'flatId': null,
          'shopId': 'shop-1',
          'shopNumber': 'S-01',
          'shopName': 'Alpha Traders',
          'billId': 'bill-shop-1',
          'billNumber': 'SBILL-202612-S-01',
          'paymentMethod': 'online',
          'amount': 4000,
          'status': 'completed',
          'verification': {'verificationDate': '2026-12-12T10:00:00.000Z'},
          'createdAt': '2026-12-12T09:59:00.000Z',
        };
        final shopReceipt = {
          'id': 'receipt-shop-1',
          'societyId': 'society-1',
          'unitType': 'shop',
          'transactionCategory': 'commercial',
          'flatId': null,
          'shopId': 'shop-1',
          'shopNumber': 'S-01',
          'shopName': 'Alpha Traders',
          'billId': 'bill-shop-1',
          'billNumber': 'SBILL-202612-S-01',
          'paymentId': 'pay-shop-1',
          'chargeType': 'maintenance',
          'receiptNumber': 'RCT-SBILL-202612-S-01-M',
          'amountReceived': 4000,
          'issuedAt': '2026-12-12T10:00:00.000Z',
        };

        var flatRequests = 0;
        final client = ApiClient(
          sessionStorage: storage,
          baseUrl: 'https://api.example.test/api/v1',
          client: MockClient((request) async {
            final path = request.url.path;
            if (path.contains('/flats')) {
              flatRequests++;
              throw StateError('Shop owner must never request flats');
            }
            if (path.endsWith('/auth/me')) {
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {
                    'user': {
                      'id': 'user-shop',
                      'fullName': 'Ramesh Shah',
                      'username': 'SHOP-S01-LOTUS',
                    },
                    'memberships': [
                      {
                        'id': 'membership-shop',
                        'societyId': 'society-1',
                        'society': {
                          'id': 'society-1',
                          'name': 'Lotus Residency',
                        },
                        'role': 'shop_owner',
                        'roles': ['shop_owner'],
                        'status': 'active',
                        'flatId': null,
                        'shopIds': ['shop-1', 'shop-2'],
                        'shops': [
                          _shopJson(
                            id: 'shop-1',
                            shopNumber: 'S-01',
                            shopName: 'Alpha Traders',
                          ),
                          _shopJson(
                            id: 'shop-2',
                            shopNumber: 'S-02',
                            shopName: 'Metro Salon',
                          ),
                        ],
                      },
                    ],
                  },
                }),
                200,
              );
            }
            if (path.endsWith('/dashboard')) {
              expect(request.url.queryParameters['role'], 'shop_owner');
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {
                    'dashboard': {
                      'role': 'shop_owner',
                      'shopIds': ['shop-1', 'shop-2'],
                      'bills': {
                        'count': 1,
                        'billedAmount': 4000,
                        'outstandingAmount': 0,
                        'overdueCount': 0,
                        'overdueAmount': 0,
                      },
                      'collections': {'completedAmount': 4000},
                      'pendingPaymentVerifications': {
                        'count': 0,
                        'amount': 0,
                      },
                      'recentBills': [shopBill],
                      'recentPayments': [shopPayment],
                      'shops': [
                        {
                          'shop': _shopJson(
                            id: 'shop-1',
                            shopNumber: 'S-01',
                            shopName: 'Alpha Traders',
                          ),
                          'bills': {
                            'count': 1,
                            'billedAmount': 4000,
                            'outstandingAmount': 0,
                            'overdueCount': 0,
                            'overdueAmount': 0,
                          },
                          'collections': {'completedAmount': 4000},
                          'pendingPaymentVerifications': {
                            'count': 0,
                            'amount': 0,
                          },
                          'currentBill': shopBill,
                        },
                        {
                          'shop': _shopJson(
                            id: 'shop-2',
                            shopNumber: 'S-02',
                            shopName: 'Metro Salon',
                          ),
                          'bills': {
                            'count': 0,
                            'billedAmount': 0,
                            'outstandingAmount': 0,
                            'overdueCount': 0,
                            'overdueAmount': 0,
                          },
                          'collections': {'completedAmount': 0},
                          'pendingPaymentVerifications': {
                            'count': 0,
                            'amount': 0,
                          },
                          'currentBill': null,
                        },
                      ],
                    },
                  },
                }),
                200,
              );
            }
            if (path.endsWith('/shops')) {
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {
                    'shops': [
                      _shopJson(
                        id: 'shop-1',
                        shopNumber: 'S-01',
                        shopName: 'Alpha Traders',
                      ),
                      _shopJson(
                        id: 'shop-2',
                        shopNumber: 'S-02',
                        shopName: 'Metro Salon',
                      ),
                    ],
                  },
                }),
                200,
              );
            }
            if (path.endsWith('/bills')) {
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {
                    'bills': [shopBill],
                    'pagination': {'page': 1, 'limit': 100, 'total': 1},
                  },
                }),
                200,
              );
            }
            if (path.endsWith('/bills/bill-shop-1')) {
              return http.Response(
                jsonEncode({'success': true, 'data': {'bill': shopBill}}),
                200,
              );
            }
            if (path.endsWith('/payments')) {
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {
                    'payments': [shopPayment],
                    'pagination': {'page': 1, 'limit': 100, 'total': 1},
                  },
                }),
                200,
              );
            }
            if (path.endsWith('/receipts')) {
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {
                    'receipts': [shopReceipt],
                    'pagination': {'page': 1, 'limit': 100, 'total': 1},
                  },
                }),
                200,
              );
            }
            if (path.endsWith('/receipts/receipt-shop-1')) {
              return http.Response(
                jsonEncode({'success': true, 'data': {'receipt': shopReceipt}}),
                200,
              );
            }
            throw StateError('Unexpected request: ${request.url}');
          }),
        );

        final controller = AuthController(
          repository: AuthRepository(apiClient: client, sessionStorage: storage),
        );
        addTearDown(controller.dispose);
        addTearDown(client.close);
        await controller.restoreSession();

        await tester.pumpWidget(
          FinanceRepositoryProvider(
            repository: FinanceRepository(apiClient: client),
            child: AuthProvider(
              controller: controller,
              child: MaterialApp(
                theme: AppTheme.light,
                home: const AuthRouter(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(flatRequests, 0);
        expect(find.text('Shop Owner'), findsOneWidget);
        expect(find.text('SHOP MAINTENANCE DUES'), findsOneWidget);
        expect(find.text('My Shops & Maintenance'), findsOneWidget);
        expect(find.text('S-01 • Alpha Traders'), findsOneWidget);
        expect(find.text('S-02 • Metro Salon'), findsOneWidget);

        await tester.tap(find.text('Receipts').last);
        await tester.pumpAndSettle();
        expect(find.text('RCT-SBILL-202612-S-01-M'), findsOneWidget);

        await tester.tap(find.text('RCT-SBILL-202612-S-01-M'));
        await tester.pumpAndSettle();
        expect(find.byType(ReceiptDetailsScreen), findsOneWidget);
        expect(find.text('Commercial'), findsOneWidget);
        expect(find.text('Shop S-01 • Alpha Traders'), findsOneWidget);
      },
    );
  });

  group('Treasurer & Secretary Split Collections & Shop Configuration', () {
    testWidgets(
      'Secretary sees residential vs shop collections, shop compliance, and shop rate configuration',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 915));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final client = ApiClient(
          sessionStorage: _MemorySessionStorage(),
          baseUrl: 'https://api.example.test/api/v1',
          client: MockClient((request) async {
            final path = request.url.path;
            if (path.endsWith('/dashboard')) {
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {
                    'dashboard': {
                      'role': 'secretary',
                      'flats': {'total': 10},
                      'shops': {'total': 5, 'active': 4},
                      'bills': {
                        'count': 15,
                        'billedAmount': 45000,
                        'outstandingAmount': 15000,
                        'overdueCount': 2,
                        'overdueAmount': 5000,
                      },
                      'collections': {'completedAmount': 30000},
                      'pendingPaymentVerifications': {
                        'count': 1,
                        'amount': 3000,
                      },
                      'flatCompliance': {
                        'billedFlats': 10,
                        'fullyPaidFlats': 7,
                        'flatsWithOutstanding': 3,
                        'overdueFlats': 1,
                      },
                      'shopCompliance': {
                        'billedShops': 5,
                        'fullyPaidShops': 3,
                        'shopsWithOutstanding': 2,
                        'overdueShops': 1,
                      },
                      'residentialSummary': {
                        'bills': {
                          'count': 10,
                          'billedAmount': 30000,
                          'outstandingAmount': 9000,
                          'overdueCount': 1,
                          'overdueAmount': 2000,
                        },
                        'collections': {'completedAmount': 21000},
                        'pendingPaymentVerifications': {
                          'count': 0,
                          'amount': 0,
                        },
                      },
                      'shopSummary': {
                        'bills': {
                          'count': 5,
                          'billedAmount': 15000,
                          'outstandingAmount': 6000,
                          'overdueCount': 1,
                          'overdueAmount': 3000,
                        },
                        'collections': {'completedAmount': 9000},
                        'pendingPaymentVerifications': {
                          'count': 1,
                          'amount': 3000,
                        },
                      },
                      'combinedSummary': {
                        'bills': {
                          'count': 15,
                          'billedAmount': 45000,
                          'outstandingAmount': 15000,
                          'overdueCount': 2,
                          'overdueAmount': 5000,
                        },
                        'collections': {'completedAmount': 30000},
                        'pendingPaymentVerifications': {
                          'count': 1,
                          'amount': 3000,
                        },
                      },
                      'recentBills': [],
                      'recentPayments': [
                        {
                          'id': 'p-shop-1',
                          'societyId': 'society-1',
                          'unitType': 'shop',
                          'transactionCategory': 'commercial',
                          'flatId': null,
                          'shopId': 'shop-1',
                          'shopNumber': 'S-01',
                          'shopName': 'Fresh Mart',
                          'billId': 'b-1',
                          'billNumber': 'SBILL-202612-S-01',
                          'paymentMethod': 'online',
                          'amount': 3000,
                          'status': 'completed',
                          'verification': {},
                          'createdAt': '2026-12-12T10:00:00.000Z',
                        },
                      ],
                    },
                  },
                }),
                200,
              );
            }
            if (path.endsWith('/maintenance-config')) {
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {
                    'maintenanceConfig': {
                      'maintenanceMethod': 'fixed_per_flat',
                      'fixedMonthlyAmount': 2500,
                      'parkingPerSlot': 250,
                      'dueDay': 10,
                    },
                  },
                }),
                200,
              );
            }
            if (path.endsWith('/shop-maintenance-config')) {
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {
                    'shopMaintenanceConfig': {
                      'fixedMonthlyAmount': 3500,
                      'paymentCycle': 'monthly',
                      'dueDay': 20,
                      'interestRate': 18,
                      'gracePeriodDays': 5,
                      'interestEnabled': false,
                    },
                  },
                }),
                200,
              );
            }
            if (path.endsWith('/flats')) {
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {
                    'flats': [
                      {
                        'id': 'flat-1',
                        'societyId': 'society-1',
                        'wing': 'A',
                        'flatNumber': '101',
                        'areaSqFt': 900,
                      },
                    ],
                  },
                }),
                200,
              );
            }
            if (path.endsWith('/shops')) {
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {
                    'shops': [
                      _shopJson(
                        id: 'shop-1',
                        shopNumber: 'S-01',
                        shopName: 'Fresh Mart',
                      ),
                    ],
                  },
                }),
                200,
              );
            }
            if (path.endsWith('/bills')) {
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {
                    'bills': [
                      _shopBillJson(
                        id: 'b-shop-1',
                        shopId: 'shop-1',
                        shopNumber: 'S-01',
                        shopName: 'Fresh Mart',
                        amount: 3500,
                        status: 'unpaid',
                      ),
                    ],
                    'pagination': {'page': 1, 'limit': 100, 'total': 1},
                  },
                }),
                200,
              );
            }
            throw StateError('Unexpected request: ${request.url}');
          }),
        );

        final membership = const SocietyMembership(
          id: 'm-sec',
          societyId: 'society-1',
          societyName: 'Lotus Residency',
          role: 'secretary',
          roles: ['resident', 'secretary'],
          status: 'active',
          flatId: 'flat-1',
        );
        const user = AuthUser(
          id: 'u-sec',
          fullName: 'Vikram Rao',
          email: 'vikram@example.com',
          username: 'A-101-LOTUS',
          phone: null,
        );
        final storage = _MemorySessionStorage();
        final authController = AuthController(
          repository: AuthRepository(apiClient: client, sessionStorage: storage),
        );
        addTearDown(authController.dispose);
        addTearDown(client.close);

        await tester.pumpWidget(
          FinanceRepositoryProvider(
            repository: FinanceRepository(apiClient: client),
            child: AuthProvider(
              controller: authController,
              child: MaterialApp(
                theme: AppTheme.light,
                home: FinanceRoleShell(membership: membership, user: user),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Total shops'), findsOneWidget);
        expect(find.text('4 / 5'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Combined Society Total'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Residential vs Shop collections'), findsOneWidget);
        expect(find.text('Residential (Flats)'), findsOneWidget);
        expect(find.text('Commercial (Shops)'), findsOneWidget);
        expect(find.text('Combined Society Total'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Shop payment overview'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Shop payment overview'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.textContaining('Shop S-01 • Fresh Mart · Commercial'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.textContaining('Shop S-01 • Fresh Mart · Commercial'),
          findsOneWidget,
        );

        await tester.tap(find.text('All Flats'));
        await tester.pumpAndSettle();
        expect(find.text('Flat-Wise Payment Status'), findsOneWidget);
        expect(find.text('Flat A-101'), findsOneWidget);
        await tester.tap(find.text('Shops'));
        await tester.pumpAndSettle();
        expect(find.text('Add commercial shop'), findsOneWidget);
        expect(find.text('S-01 • Fresh Mart'), findsOneWidget);

        await tester.tap(find.text('Profile'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.text('Society Bills Overview (Read-Only)'),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Society Bills Overview (Read-Only)'));
        await tester.pumpAndSettle();
        expect(find.text('Commercial shops'), findsOneWidget);
        expect(
          find.textContaining(
            'Shop S-01 • Fresh Mart · Commercial · SBILL-202612-S-01',
          ),
          findsOneWidget,
        );
        await tester.pageBack();
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Maintenance & Parking Rates'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Maintenance & Parking Rates'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Commercial Shops'));
        await tester.pumpAndSettle();
        expect(find.text('Commercial shop maintenance'), findsOneWidget);
        expect(
          find.textContaining('Interest calculation is disabled'),
          findsOneWidget,
        );
        expect(find.text('Fixed monthly amount per shop'), findsOneWidget);
      },
    );
  });
}
