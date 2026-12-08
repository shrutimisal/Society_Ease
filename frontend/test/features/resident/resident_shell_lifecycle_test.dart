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
import 'package:frontend/features/resident/screens/resident_shell.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _LifecycleStorage implements SessionStorage {
  String? membershipId = 'membership-a';
  String? dashboardSelection = 'membership-a:resident';

  @override
  Future<void> deleteDashboardSelection() async => dashboardSelection = null;

  @override
  Future<void> deleteMembershipId() async => membershipId = null;

  @override
  Future<void> deleteToken() async {}

  @override
  Future<String?> readDashboardSelection() async => dashboardSelection;

  @override
  Future<String?> readMembershipId() async => membershipId;

  @override
  Future<String?> readToken() async => 'resident-token';

  @override
  Future<void> writeDashboardSelection(String value) async =>
      dashboardSelection = value;

  @override
  Future<void> writeMembershipId(String value) async => membershipId = value;

  @override
  Future<void> writeToken(String value) async {}
}

void main() {
  testWidgets('resident membership changes reload the new flat scope', (
    tester,
  ) async {
    final storage = _LifecycleStorage();
    final requestedDashboards = <String>[];
    final client = ApiClient(
      sessionStorage: storage,
      baseUrl: 'https://api.example.test/api/v1',
      client: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/auth/me')) {
          return _ok({
            'user': {
              'id': 'user-1',
              'fullName': 'Resident User',
              'username': 'RESIDENT-1',
              'email': 'resident@example.test',
              'phone': '9999999999',
            },
            'memberships': [
              _membershipJson(
                id: 'membership-a',
                societyId: 'society-a',
                societyName: 'Society A',
                flatId: 'flat-a',
                flatNumber: 'A-101',
              ),
              _membershipJson(
                id: 'membership-b',
                societyId: 'society-b',
                societyName: 'Society B',
                flatId: 'flat-b',
                flatNumber: 'B-202',
              ),
            ],
          });
        }

        final societyId = _societyFromPath(path);
        if (path.endsWith('/dashboard')) {
          requestedDashboards.add(societyId);
          return _ok({
            'dashboard': {
              'role': 'resident',
              'flatId': societyId == 'society-a' ? 'flat-a' : 'flat-b',
              'bills': {
                'count': 0,
                'billedAmount': 0,
                'outstandingAmount': 0,
                'overdueCount': 0,
                'overdueAmount': 0,
              },
              'collections': {'completedAmount': 0},
              'pendingPaymentVerifications': {'count': 0, 'amount': 0},
              'recentBills': [],
              'recentPayments': [],
            },
          });
        }
        if (path.contains('/flats/')) {
          final flatId = path.endsWith('/flat-a') ? 'flat-a' : 'flat-b';
          return _ok({
            'flat': {
              'id': flatId,
              'societyId': societyId,
              'wing': flatId == 'flat-a' ? 'A' : 'B',
              'flatNumber': flatId == 'flat-a' ? 'A-101' : 'B-202',
            },
          });
        }
        if (path.endsWith('/bills')) return _page('bills');
        if (path.endsWith('/payments')) return _page('payments');
        if (path.endsWith('/receipts')) return _page('receipts');
        throw StateError('Unexpected request: ${request.method} $path');
      }),
    );
    addTearDown(client.close);

    final controller = AuthController(
      repository: AuthRepository(apiClient: client, sessionStorage: storage),
    );
    addTearDown(controller.dispose);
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
    expect(find.byType(ResidentShell), findsOneWidget);
    expect(find.text('Society A'), findsOneWidget);
    expect(find.text('Flat A-101'), findsOneWidget);

    await controller.chooseMembership(controller.session!.memberships[1]);
    await tester.pumpAndSettle();

    expect(find.byType(ResidentShell), findsOneWidget);
    expect(find.text('Society B'), findsOneWidget);
    expect(find.text('Flat B-202'), findsOneWidget);
    expect(find.text('Society A'), findsNothing);
    expect(requestedDashboards, containsAll(['society-a', 'society-b']));
  });
}

Map<String, dynamic> _membershipJson({
  required String id,
  required String societyId,
  required String societyName,
  required String flatId,
  required String flatNumber,
}) => {
  'id': id,
  'societyId': societyId,
  'society': {'id': societyId, 'name': societyName},
  'role': 'resident',
  'roles': ['resident'],
  'status': 'active',
  'flatId': flatId,
  'flat': {'id': flatId, 'flatNumber': flatNumber},
};

String _societyFromPath(String path) =>
    path.split('/societies/').last.split('/').first;

http.Response _ok(Map<String, dynamic> data) =>
    http.Response(jsonEncode({'success': true, 'data': data}), 200);

http.Response _page(String key) => _ok({
  key: [],
  'pagination': {'page': 1, 'limit': 100, 'total': 0, 'pages': 0},
});
