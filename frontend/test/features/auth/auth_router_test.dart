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
import 'package:frontend/features/auth/screens/role_selection_screen.dart';
import 'package:frontend/data/society_provider.dart';
import 'package:frontend/data/society_repository.dart';
import 'package:frontend/features/finance/data/finance_provider.dart';
import 'package:frontend/features/finance/data/finance_repository.dart';
import 'package:frontend/features/finance/screens/finance_role_shell.dart';
import 'package:frontend/features/resident/screens/resident_shell.dart';
import 'package:frontend/features/secretary/screens/secretary_shell.dart';
import 'package:frontend/features/treasurer/screens/treasurer_shell.dart';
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

void main() {
  for (final role in ['resident', 'treasurer', 'secretary']) {
    testWidgets('$role-only membership opens its safe role destination', (
      tester,
    ) async {
      final storage = _MemorySessionStorage();
      final setup = await _createRouter(storage, roles: [role], primary: role);
      addTearDown(setup.controller.dispose);
      addTearDown(setup.client.close);

      await tester.pumpWidget(_app(setup.controller, setup.client));
      await tester.pumpAndSettle();

      if (role == 'resident') {
        expect(find.byType(ResidentShell), findsOneWidget);
        expect(find.text('TOTAL OUTSTANDING DUES'), findsOneWidget);
        expect(find.textContaining('prototype sample data'), findsNothing);
      } else {
        expect(find.byType(FinanceRoleShell), findsOneWidget);
        if (role == 'treasurer') {
          expect(find.text('Treasurer Dashboard'), findsOneWidget);
          expect(find.textContaining('Live Society'), findsOneWidget);
        } else {
          expect(find.text('Secretary Portal'), findsOneWidget);
          expect(find.textContaining('Live Society'), findsOneWidget);
        }
        expect(find.textContaining('prototype sample data'), findsNothing);
      }
      expect(find.text('Switch dashboard'), findsNothing);
      expect(
        find.byType(ResidentShell),
        role == 'resident' ? findsOneWidget : findsNothing,
      );
      expect(find.byType(TreasurerShell), findsNothing);
      expect(find.byType(SecretaryShell), findsNothing);
    });
  }

  for (final roles in [
    ['resident', 'treasurer'],
    ['resident', 'secretary'],
  ]) {
    testWidgets('${roles.join(' + ')} can choose and switch assigned roles', (
      tester,
    ) async {
      final storage = _MemorySessionStorage();
      final setup = await _createRouter(
        storage,
        roles: roles,
        primary: roles.last,
      );
      addTearDown(setup.controller.dispose);
      addTearDown(setup.client.close);

      await tester.pumpWidget(_app(setup.controller, setup.client));
      await tester.pumpAndSettle();

      expect(find.text('Choose a dashboard'), findsOneWidget);
      for (final role in roles) {
        expect(find.text('${_title(role)} dashboard'), findsOneWidget);
      }
      expect(
        find.text('Secretary dashboard'),
        roles.contains('secretary') ? findsOneWidget : findsNothing,
      );
      expect(
        find.text('Treasurer dashboard'),
        roles.contains('treasurer') ? findsOneWidget : findsNothing,
      );

      await tester.tap(find.byKey(ValueKey('dashboard-role-${roles.first}')));
      await tester.pumpAndSettle();
      if (roles.first == 'resident') {
        expect(find.byType(ResidentShell), findsOneWidget);
        expect(find.text('TOTAL OUTSTANDING DUES'), findsOneWidget);
      }
      expect(storage.dashboardSelection, 'membership-1:${roles.first}');

      await tester.tap(find.byTooltip('Switch dashboard'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('${_title(roles.last)} dashboard').last);
      await tester.pumpAndSettle();
      expect(find.byType(FinanceRoleShell), findsOneWidget);
      if (roles.last == 'treasurer') {
        expect(find.text('Treasurer Dashboard'), findsOneWidget);
        expect(find.textContaining('Live Society'), findsOneWidget);
      } else {
        expect(find.text('Secretary Portal'), findsOneWidget);
        expect(find.textContaining('Live Society'), findsOneWidget);
      }
      expect(storage.dashboardSelection, 'membership-1:${roles.last}');
      expect(find.byType(ResidentShell), findsNothing);
      expect(find.byType(TreasurerShell), findsNothing);
      expect(find.byType(SecretaryShell), findsNothing);
    });
  }

  test('role selection rejects roles not assigned to membership', () async {
    final setup = await _createRouter(
      _MemorySessionStorage(),
      roles: const ['resident', 'treasurer'],
      primary: 'treasurer',
    );
    addTearDown(setup.controller.dispose);
    addTearDown(setup.client.close);
    await expectLater(
      setup.controller.chooseDashboardRole('secretary'),
      throwsStateError,
    );
  });

  test('restored role selection is reused only for its membership', () async {
    final storage = _MemorySessionStorage()
      ..dashboardSelection = 'membership-1:resident';
    final setup = await _createRouter(
      storage,
      roles: const ['resident', 'treasurer'],
      primary: 'treasurer',
    );
    addTearDown(setup.controller.dispose);
    addTearDown(setup.client.close);
    expect(setup.controller.selectedMembership?.role, 'resident');
    expect(setup.controller.requiresDashboardRoleSelection, isFalse);
  });

  testWidgets('demo role selection cannot run inside authenticated navigation', (
    tester,
  ) async {
    final storage = _MemorySessionStorage()..token = null;
    final setup = await _createRouter(
      storage,
      roles: const ['resident'],
      primary: 'resident',
    );
    addTearDown(setup.controller.dispose);
    addTearDown(setup.client.close);

    await setup.controller.logout();
    final demoRepository = SocietyRepository();
    addTearDown(demoRepository.dispose);
    await tester.pumpWidget(
      SocietyProvider(
        repository: demoRepository,
        child: AuthProvider(
          controller: setup.controller,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const RoleSelectionScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Demo Mode Unavailable'), findsOneWidget);
    expect(find.text('Select Role (Prototype)'), findsNothing);
    expect(find.byType(ResidentShell), findsNothing);
  });
}

Widget _app(AuthController controller, ApiClient client) =>
    FinanceRepositoryProvider(
      repository: FinanceRepository(apiClient: client),
      child: AuthProvider(
        controller: controller,
        child: MaterialApp(theme: AppTheme.light, home: const AuthRouter()),
      ),
    );

Future<({AuthController controller, ApiClient client})> _createRouter(
  _MemorySessionStorage storage, {
  required List<String> roles,
  required String primary,
}) async {
  final client = ApiClient(
    sessionStorage: storage,
    baseUrl: 'https://api.example.test/api/v1',
    client: MockClient((request) async {
      if (request.url.path.endsWith('/dashboard')) {
        final requestedRole = request.url.queryParameters['role'];
        expect(
          ['resident', 'shop_owner', 'treasurer', 'secretary'],
          contains(requestedRole),
        );
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'dashboard': {
                'role': requestedRole,
                if (requestedRole == 'resident') 'flatId': 'flat-1',
                'flats': {'total': 1},
                if (requestedRole == 'secretary')
                  'flatCompliance': {
                    'billedFlats': 1,
                    'fullyPaidFlats': 1,
                    'flatsWithOutstanding': 0,
                    'overdueFlats': 0,
                  },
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
            },
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/bills') ||
          request.url.path.endsWith('/payments') ||
          request.url.path.endsWith('/receipts')) {
        expect(request.url.queryParameters['role'], 'resident');
        final key = request.url.path.endsWith('/bills')
            ? 'bills'
            : request.url.path.endsWith('/payments')
            ? 'payments'
            : 'receipts';
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              key: [],
              'pagination': {'page': 1, 'limit': 100, 'total': 0, 'pages': 0},
            },
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/flats/flat-1')) {
        expect(request.url.queryParameters['role'], 'resident');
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
                'areaSqFt': 600,
                'flatType': '1BHK',
              },
            },
          }),
          200,
        );
      }
      expect(request.url.path, '/api/v1/auth/me');
      return http.Response(
        jsonEncode({
          'success': true,
          'data': {
            'user': {'id': 'user-1', 'fullName': 'Authenticated User'},
            'memberships': [
              {
                'id': 'membership-1',
                'societyId': 'society-1',
                'society': {'id': 'society-1', 'name': 'Live Society'},
                'role': primary,
                'roles': roles,
                'status': 'active',
                'flatId': 'flat-1',
                'flat': {'id': 'flat-1', 'flatNumber': 'A-101'},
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
  await controller.restoreSession();
  return (controller: controller, client: client);
}

String _title(String role) => switch (role) {
  'resident' => 'Resident',
  'treasurer' => 'Treasurer',
  'secretary' => 'Secretary',
  _ => role,
};
