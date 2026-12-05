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

        final labels = switch (role) {
          'resident' => ['Home', 'Bills', 'Payments', 'Receipts', 'Profile'],
          'treasurer' => ['Home', 'Flats', 'Bills', 'Verify', 'Rates'],
          _ => ['Home', 'Flats', 'Bills', 'Reports', 'Rates'],
        };
        for (final label in labels) {
          await tester.tap(find.text(label).last);
          await tester.pumpAndSettle();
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
}

({Widget widget, ApiClient apiClient}) _shellApp(String role) {
  final apiClient = ApiClient(
    sessionStorage: _MemorySessionStorage(),
    baseUrl: 'https://api.example.test/api/v1',
    client: MockClient((request) async {
      final path = request.url.path;
      final data = switch (true) {
        _ when path.endsWith('/dashboard') => {
          'dashboard': {
            'role': role,
            if (role == 'resident') 'flatId': 'flat-1',
            if (role == 'resident')
              'bills': {'count': 0, 'billedAmount': 0, 'outstandingAmount': 0},
            if (role != 'resident') 'flats': {'total': 140},
            if (role != 'resident')
              'bills': {'count': 0, 'billedAmount': 0, 'outstandingAmount': 0},
            if (role != 'resident') 'collections': {'completedAmount': 0},
            'pendingPaymentVerifications': role == 'resident'
                ? 0
                : {'count': 0, 'amount': 0},
            'recentBills': [],
            'recentPayments': [],
          },
        },
        _ when path.endsWith('/maintenance-config') => {
          'maintenanceConfig': {
            'maintenancePerSqFt': 2.5,
            'parkingPerSlot': 500,
            'waterPerSqFt': 0,
            'sinkingFundPerSqFt': 0,
            'repairFundPerSqFt': 0,
            'otherPerFlat': 0,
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
