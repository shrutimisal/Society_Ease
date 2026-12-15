import 'dart:convert';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/core/network/api_client.dart';
import 'package:frontend/core/storage/session_storage.dart';
import 'package:frontend/core/theme/app_theme.dart';
import 'package:frontend/features/auth/data/auth_models.dart';
import 'package:frontend/features/auth/data/auth_controller.dart';
import 'package:frontend/features/auth/data/auth_provider.dart';
import 'package:frontend/features/auth/data/auth_repository.dart';
import 'package:frontend/features/auth/screens/auth_router.dart';
import 'package:frontend/features/finance/data/finance_provider.dart';
import 'package:frontend/features/finance/data/finance_repository.dart';
import 'package:frontend/features/finance/screens/finance_operations_pages.dart';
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
    'authenticated officer role routing avoids the prototype finance data',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final delayedResidentResponse = Completer<http.Response>();
      final requestedRoles = <String>[];
      var residentCalls = 0;
      final apiClient = ApiClient(
        sessionStorage: _MemorySessionStorage(),
        baseUrl: 'https://api.example.test/api/v1',
        client: MockClient((request) async {
          if (request.url.path.endsWith('/auth/me')) {
            return http.Response(
              jsonEncode({
                'success': true,
                'data': {
                  'user': {
                    'id': 'user-1',
                    'fullName': 'Aarav Mehta',
                    'username': 'SEDMO-A102',
                  },
                  'memberships': [
                    {
                      'id': 'membership-a102',
                      'societyId': 'society-1',
                      'society': {
                        'id': 'society-1',
                        'name': 'Society Ease Demo',
                      },
                      'role': 'treasurer',
                      'roles': ['resident', 'treasurer', 'secretary'],
                      'status': 'active',
                      'flatId': 'flat-a102',
                      'flat': {
                        'id': 'flat-a102',
                        'wing': 'A',
                        'flatNumber': '102',
                        'flatType': '1BHK',
                        'floor': 1,
                        'areaSqFt': 600,
                        'parkingNumber': 'A-P01',
                      },
                    },
                  ],
                },
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/dashboard')) {
            final role = request.url.queryParameters['role'];
            requestedRoles.add(role ?? '');
            if (role == 'resident') {
              residentCalls++;
              if (residentCalls == 1) return delayedResidentResponse.future;
              return _dashboardResponse('resident');
            }
            return _dashboardResponse(role ?? '');
          }
          throw StateError('Unexpected API request: ${request.url}');
        }),
      );
      final controller = AuthController(
        repository: AuthRepository(
          apiClient: apiClient,
          sessionStorage: _MemorySessionStorage(),
        ),
      );
      addTearDown(controller.dispose);
      addTearDown(apiClient.close);
      await controller.restoreSession();
      expect(controller.requiresDashboardRoleSelection, isTrue);

      await tester.pumpWidget(
        FinanceRepositoryProvider(
          repository: FinanceRepository(apiClient: apiClient),
          child: AuthProvider(
            controller: controller,
            child: MaterialApp(theme: AppTheme.light, home: const AuthRouter()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Choose a dashboard'), findsOneWidget);
      expect(requestedRoles, isEmpty);

      await tester.tap(find.byKey(const ValueKey('dashboard-role-treasurer')));
      await tester.pumpAndSettle();
      expect(find.byType(FinanceRoleShell), findsOneWidget);
      expect(find.text('Treasurer Dashboard'), findsOneWidget);
      expect(find.textContaining('Society Ease Demo'), findsOneWidget);
      expect(requestedRoles, ['treasurer']);
      expect(find.textContaining('prototype sample data'), findsNothing);
    },
  );

  testWidgets('all API role tabs fit compact, standard and large phones', (
    tester,
  ) async {
    const sizes = [Size(320, 568), Size(360, 800), Size(430, 932)];
    addTearDown(() => tester.binding.setSurfaceSize(null));

    for (final size in sizes) {
      await tester.binding.setSurfaceSize(size);
      for (final role in ['resident', 'treasurer', 'secretary']) {
        final testApp = _shellApp(role);
        await tester.pumpWidget(testApp.widget);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$role at $size');
        if (role == 'resident') {
          expect(find.text('Welcome back, Demo Member'), findsOneWidget);
          expect(find.text('OUTSTANDING DUES'), findsOneWidget);
          await tester.drag(find.byType(ListView).first, const Offset(0, -250));
          await tester.pumpAndSettle();
          expect(find.text('Quick actions'), findsOneWidget);
          await tester.tap(find.text('Make payment'));
          await tester.pumpAndSettle();
          expect(find.text('Bills').first, findsOneWidget);
          await tester.tap(find.text('Home').last);
          await tester.pumpAndSettle();
          await tester.drag(find.byType(ListView).first, const Offset(0, -600));
          await tester.pumpAndSettle();
          expect(find.text('Recent bills'), findsOneWidget);
          expect(find.text('Recent payments'), findsOneWidget);
          await tester.drag(find.byType(ListView).first, const Offset(0, -500));
          await tester.pumpAndSettle();
          expect(find.text('My flat'), findsOneWidget);
          expect(find.text('2BHK'), findsOneWidget);
          final layoutError = tester.takeException();
          expect(
            layoutError,
            isNull,
            reason: '$role quick action at $size: $layoutError',
          );
        }

        final labels = switch (role) {
          'resident' => ['Home', 'Bills', 'Payments', 'Receipts', 'Profile'],
          'treasurer' => [
            'Dashboard',
            'All Flats',
            'Bills',
            'Verify',
            'Reports',
            'Profile',
          ],
          _ => ['Dashboard', 'All Flats', 'Dues', 'Reports', 'Profile'],
        };
        for (final label in labels) {
          await tester.tap(find.text(label).last);
          await tester.pumpAndSettle();
          if (role == 'resident') {
            switch (label) {
              case 'Bills':
                expect(find.text('No bills found'), findsOneWidget);
              case 'Payments':
                expect(find.text('No payments yet'), findsOneWidget);
              case 'Receipts':
                expect(find.text('No receipts available'), findsOneWidget);
            }
          }
          expect(
            tester.takeException(),
            isNull,
            reason: '$role / $label at $size',
          );
        }
        await tester.pumpWidget(const SizedBox.shrink());
        testApp.apiClient.close();
      }
    }
  });

  testWidgets(
    'flat directory omits override buttons and rate config supports fixed and BHK methods',
    (tester) async {
      final apiClient = ApiClient(
        sessionStorage: _MemorySessionStorage(),
        baseUrl: 'https://api.example.test/api/v1',
        client: MockClient((request) async {
          final path = request.url.path;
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
                      'flatType': '2BHK',
                      'areaSqFt': 800,
                      'parkingNumber': 'P-A-101',
                    },
                  ],
                },
              }),
              200,
            );
          }
          if (path.endsWith('/maintenance-config')) {
            if (request.method == 'PATCH') {
              final body = jsonDecode(request.body) as Map<String, dynamic>;
              expect(body['maintenanceMethod'], 'fixed_per_flat');
              expect(body['fixedMonthlyAmount'], 3000);
              expect(body.containsKey('maintenancePerSqFt'), isFalse);
              expect(body.containsKey('waterPerSqFt'), isFalse);
              expect(body.containsKey('sinkingFundPerSqFt'), isFalse);
              expect(body.containsKey('repairFundPerSqFt'), isFalse);
              expect(body.containsKey('otherPerFlat'), isFalse);
            }
            return http.Response(
              jsonEncode({
                'success': true,
                'data': {
                  'maintenanceConfig': {
                    'maintenanceMethod': 'fixed_per_flat',
                    'fixedMonthlyAmount': 3000,
                    'parkingPerSlot': 500,
                    'dueDay': 10,
                  },
                },
              }),
              200,
            );
          }
          throw StateError('Unexpected API request: $path');
        }),
      );
      addTearDown(apiClient.close);
      final repository = FinanceRepository(apiClient: apiClient);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: FlatDirectoryPage(
              repository: repository,
              societyId: 'society-1',
              role: 'treasurer',
              canEditRates: true,
              onChanged: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('A-101'), findsOneWidget);
      expect(find.text('Edit flat rates'), findsNothing);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: MaintenanceConfigurationPage(
              repository: repository,
              societyId: 'society-1',
              role: 'treasurer',
              onChanged: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Fixed per flat'), findsOneWidget);
      expect(find.text('By BHK'), findsOneWidget);
      expect(find.text('Maintenance per sq.ft.'), findsNothing);
      expect(find.text('Water per sq.ft.'), findsNothing);

      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(find.text('Society rates saved.'), findsOneWidget);
    },
  );
}

http.Response _dashboardResponse(String role) {
  final resident = role == 'resident';
  return http.Response(
    jsonEncode({
      'success': true,
      'data': {
        'dashboard': {
          'role': role,
          if (resident) 'flatId': 'flat-a102',
          if (!resident) 'flats': {'total': 12},
          'bills': {
            'count': resident ? 1 : 12,
            'billedAmount': resident ? 2500 : 34000,
            'outstandingAmount': resident ? 2500 : 34000,
            'overdueCount': resident ? 1 : 12,
            'overdueAmount': resident ? 2500 : 34000,
            if (resident) 'nextDueDate': '2027-01-10T18:29:59.999Z',
          },
          'collections': {'completedAmount': resident ? 1250 : 0},
          'pendingPaymentVerifications': {
            'count': resident ? 1 : 0,
            'amount': resident ? 500 : 0,
          },
          if (!resident)
            'flatCompliance': {
              'billedFlats': 12,
              'fullyPaidFlats': 0,
              'flatsWithOutstanding': 12,
              'overdueFlats': 12,
            },
          'recentBills': [],
          'recentPayments': [],
        },
      },
    }),
    200,
  );
}

({Widget widget, ApiClient apiClient}) _shellApp(String role) {
  final apiClient = ApiClient(
    sessionStorage: _MemorySessionStorage(),
    baseUrl: 'https://api.example.test/api/v1',
    client: MockClient((request) async {
      final path = request.url.path;
      expect(
        request.url.queryParameters['role'],
        role,
        reason: 'Selected role missing from $path',
      );
      final data = switch (true) {
        _ when path.endsWith('/dashboard') => {
          'dashboard': {
            'role': role,
            if (role == 'resident') 'flatId': 'flat-1',
            if (role == 'resident')
              'bills': {
                'count': 1,
                'billedAmount': 2500,
                'outstandingAmount': 2500,
                'overdueCount': 1,
                'overdueAmount': 2500,
                'nextDueDate': '2027-01-10T18:29:59.999Z',
              },
            if (role != 'resident') 'flats': {'total': 140},
            if (role != 'resident')
              'bills': {'count': 0, 'billedAmount': 0, 'outstandingAmount': 0},
            'collections': {'completedAmount': role == 'resident' ? 1250 : 0},
            if (role != 'resident')
              'flatCompliance': {
                'billedFlats': 12,
                'fullyPaidFlats': 12,
                'flatsWithOutstanding': 0,
                'overdueFlats': 0,
              },
            'pendingPaymentVerifications': role == 'resident'
                ? {'count': 1, 'amount': 500}
                : {'count': 0, 'amount': 0},
            'recentBills': role == 'resident'
                ? [
                    {
                      'id': 'bill-1',
                      'societyId': 'society-1',
                      'flatId': 'flat-1',
                      'billNumber': 'BILL-202611-A101',
                      'billingMonth': 11,
                      'billingYear': 2026,
                      'chargeBreakdown': {'maintenance': 2000, 'parking': 500},
                      'totalAmount': 2500,
                      'dueDate': '2026-11-10T18:29:59.999Z',
                      'status': 'overdue',
                    },
                  ]
                : [],
            'recentPayments': role == 'resident'
                ? [
                    {
                      'id': 'payment-1',
                      'societyId': 'society-1',
                      'flatId': 'flat-1',
                      'billId': 'bill-1',
                      'billNumber': 'BILL-202610-A101',
                      'paymentMethod': 'offline',
                      'offlineMode': 'upi',
                      'amount': 2500,
                      'transactionReference': 'TEST-REF',
                      'status': 'pending_verification',
                      'verification': {
                        'verificationDate': null,
                        'rejectionReason': null,
                      },
                      'createdAt': '2026-10-08T12:00:00.000Z',
                    },
                  ]
                : [],
          },
        },
        _ when path.endsWith('/maintenance-config') => {
          'maintenanceConfig': {
            'maintenanceMethod': 'fixed_per_flat',
            'fixedMonthlyAmount': 2500,
            'parkingPerSlot': 500,
            'dueDay': 10,
          },
        },
        _ when path.endsWith('/flats') => {
          'flats': [
            {
              'id': 'flat-1',
              'societyId': 'society-1',
              'wing': 'A',
              'flatNumber': 'A-101',
              'floor': 1,
              'areaSqFt': 800,
              'flatType': '2BHK',
              'parkingNumber': 'P-A-101',
            },
          ],
        },
        _ when path.endsWith('/bills') => {
          'bills': [],
          'pagination': {'page': 1, 'limit': 100, 'total': 0, 'pages': 0},
        },
        _ when path.endsWith('/payments') => {
          'payments': [],
          'pagination': {'page': 1, 'limit': 100, 'total': 0, 'pages': 0},
        },
        _ when path.endsWith('/receipts') => {
          'receipts': [],
          'pagination': {'page': 1, 'limit': 100, 'total': 0, 'pages': 0},
        },
        _ => throw StateError('Unexpected API request: $path'),
      };
      return http.Response(jsonEncode({'success': true, 'data': data}), 200);
    }),
  );
  final membership = SocietyMembership(
    id: 'membership-1',
    societyId: 'society-1',
    societyName: 'Sample Society',
    role: role,
    roles: [role],
    status: 'active',
    flatId: role == 'resident' ? 'flat-1' : null,
    flatNumber: role == 'resident' ? 'A-101' : null,
    wing: role == 'resident' ? 'A' : null,
    flatType: role == 'resident' ? '2BHK' : null,
    floor: role == 'resident' ? 1 : null,
    flatAreaSqFt: role == 'resident' ? 850 : null,
    parkingNumber: role == 'resident' ? 'A-P01' : null,
  );
  const user = AuthUser(
    id: 'user-1',
    fullName: 'Demo Member',
    email: 'member@example.test',
    username: 'A-101-ABC',
    phone: '9876543210',
  );
  return (
    widget: FinanceRepositoryProvider(
      repository: FinanceRepository(apiClient: apiClient),
      child: MaterialApp(
        theme: AppTheme.light,
        home: FinanceRoleShell(membership: membership, user: user),
      ),
    ),
    apiClient: apiClient,
  );
}
