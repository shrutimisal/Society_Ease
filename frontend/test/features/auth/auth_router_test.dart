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
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _MemorySessionStorage implements SessionStorage {
  String? token;
  String? membershipId;

  @override
  Future<void> deleteMembershipId() async => membershipId = null;

  @override
  Future<void> deleteToken() async => token = null;

  @override
  Future<String?> readMembershipId() async => membershipId;

  @override
  Future<String?> readToken() async => token;

  @override
  Future<void> writeMembershipId(String value) async => membershipId = value;

  @override
  Future<void> writeToken(String value) async => token = value;
}

void main() {
  testWidgets('successful login opens the server-authorized membership', (
    tester,
  ) async {
    final storage = _MemorySessionStorage();
    final client = ApiClient(
      sessionStorage: storage,
      baseUrl: 'https://api.example.test/api/v1',
      client: MockClient((request) async {
        if (request.url.path == '/api/v1/societies/society-1/dashboard') {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'dashboard': {
                  'role': 'resident',
                  'flatId': 'flat-1',
                  'bills': {
                    'count': 0,
                    'billedAmount': 0,
                    'outstandingAmount': 0,
                  },
                  'pendingPaymentVerifications': 0,
                  'recentBills': [],
                  'recentPayments': [],
                },
              },
            }),
            200,
          );
        }
        expect(request.url.path, '/api/v1/auth/login');
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'accessToken': 'issued-token',
              'user': {
                'id': 'user-1',
                'fullName': 'Resident One',
                'email': 'resident@example.test',
                'phone': '9876543210',
              },
              'memberships': [
                {
                  'id': 'membership-1',
                  'societyId': 'society-1',
                  'society': {'id': 'society-1', 'name': 'Sample Society'},
                  'role': 'resident',
                  'status': 'active',
                  'flatId': 'flat-1',
                  'flat': {
                    'id': 'flat-1',
                    'wing': 'A',
                    'flatNumber': 'A-101',
                    'floor': 1,
                    'flatType': '1BHK',
                  },
                },
              ],
            },
          }),
          200,
        );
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
          child: MaterialApp(theme: AppTheme.light, home: const AuthRouter()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);

    await tester.ensureVisible(find.text('Sign in'));
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'resident@example.test',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'valid-pass-1');
    await tester.tap(find.text('Log in'));
    await tester.pumpAndSettle();

    expect(find.text('Home'), findsWidgets);
    expect(find.text('Hello, Resident One'), findsOneWidget);
    expect(find.textContaining('Sample Society'), findsWidgets);
    expect(storage.membershipId, 'membership-1');
  });
}
