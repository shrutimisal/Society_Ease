import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/core/network/api_client.dart';
import 'package:frontend/core/network/api_exception.dart';
import 'package:frontend/core/storage/session_storage.dart';
import 'package:frontend/features/auth/data/auth_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _MemorySessionStorage implements SessionStorage {
  String? token;
  String? membershipId;
  String? dashboardSelection;

  @override
  Future<void> deleteMembershipId() async => membershipId = null;
  @override
  Future<void> deleteDashboardSelection() async => dashboardSelection = null;

  @override
  Future<void> deleteToken() async => token = null;

  @override
  Future<String?> readMembershipId() async => membershipId;
  @override
  Future<String?> readDashboardSelection() async => dashboardSelection;

  @override
  Future<String?> readToken() async => token;

  @override
  Future<void> writeMembershipId(String value) async => membershipId = value;
  @override
  Future<void> writeDashboardSelection(String value) async =>
      dashboardSelection = value;

  @override
  Future<void> writeToken(String value) async => token = value;
}

void main() {
  test(
    'username login sends the assigned username and stores the token',
    () async {
      final storage = _MemorySessionStorage();
      final client = ApiClient(
        sessionStorage: storage,
        baseUrl: 'https://api.example.test/api/v1',
        client: MockClient((request) async {
          expect(request.url.path, '/api/v1/auth/login');
          expect(jsonDecode(request.body), {
            'username': 'A-101-ABC',
            'password': 'valid-password',
          });
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'accessToken': 'username-token',
                'user': {
                  'id': 'user-1',
                  'fullName': 'Resident One',
                  'username': 'A-101-ABC',
                },
                'memberships': [
                  {
                    'id': 'membership-1',
                    'societyId': 'society-1',
                    'society': {'id': 'society-1', 'name': 'Sample Society'},
                    'role': 'resident',
                    'roles': ['resident'],
                    'status': 'active',
                  },
                ],
              },
            }),
            200,
          );
        }),
      );
      final repository = AuthRepository(
        apiClient: client,
        sessionStorage: storage,
      );

      final session = await repository.login(
        username: ' a-101-abc ',
        password: 'valid-password',
      );

      expect(session.user.username, 'A-101-ABC');
      expect(storage.token, 'username-token');
      client.close();
    },
  );

  test('legacy email login remains supported', () async {
    final storage = _MemorySessionStorage();
    final client = ApiClient(
      sessionStorage: storage,
      baseUrl: 'https://api.example.test/api/v1',
      client: MockClient((request) async {
        expect(jsonDecode(request.body), {
          'email': 'resident@example.test',
          'password': 'valid-password',
        });
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'accessToken': 'legacy-token',
              'user': {
                'id': 'user-1',
                'fullName': 'Resident One',
                'email': 'resident@example.test',
              },
              'memberships': [
                {
                  'id': 'membership-1',
                  'societyId': 'society-1',
                  'society': {'id': 'society-1', 'name': 'Sample Society'},
                  'role': 'resident',
                  'status': 'active',
                },
              ],
            },
          }),
          200,
        );
      }),
    );
    final repository = AuthRepository(
      apiClient: client,
      sessionStorage: storage,
    );

    final session = await repository.login(
      email: ' resident@example.test ',
      password: 'valid-password',
    );

    expect(session.user.fullName, 'Resident One');
    expect(session.memberships.single.isActive, isTrue);
    client.close();
  });

  test(
    'registration parses returned active membership without another request',
    () async {
      final storage = _MemorySessionStorage();
      final client = ApiClient(
        sessionStorage: storage,
        baseUrl: 'https://api.example.test/api/v1',
        client: MockClient((request) async {
          expect(request.url.path, '/api/v1/auth/register');
          expect(jsonDecode(request.body), {
            'username': 'A-101-ABC',
            'invitationCode': 'SE-7K9P-X4QM',
            'password': 'StrongPassword1',
            'confirmPassword': 'StrongPassword1',
          });
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'accessToken': 'new-resident-token',
                'user': {
                  'id': 'user-1',
                  'fullName': 'Resident One',
                  'username': 'A-101-ABC',
                },
                'memberships': [
                  {
                    'id': 'membership-1',
                    'societyId': 'society-1',
                    'society': {'id': 'society-1', 'name': 'Sample Society'},
                    'role': 'resident',
                    'roles': ['resident'],
                    'status': 'active',
                    'flatId': 'flat-1',
                    'flat': {
                      'id': 'flat-1',
                      'wing': 'A',
                      'flatNumber': '101',
                      'flatType': '2BHK',
                      'floor': 1,
                      'areaSqFt': 850,
                      'parkingNumber': 'A-P01',
                      'parkingDetails': 'Basement level',
                    },
                  },
                ],
              },
            }),
            201,
          );
        }),
      );
      final repository = AuthRepository(
        apiClient: client,
        sessionStorage: storage,
      );

      final session = await repository.register(
        username: 'a-101-abc',
        invitationCode: 'se-7k9p-x4qm',
        password: 'StrongPassword1',
        confirmPassword: 'StrongPassword1',
      );

      expect(storage.token, 'new-resident-token');
      expect(session.memberships.single.isActive, isTrue);
      expect(session.memberships.single.societyName, 'Sample Society');
      expect(session.memberships.single.flatType, '2BHK');
      expect(session.memberships.single.flatAreaSqFt, 850);
      expect(session.memberships.single.parkingNumber, 'A-P01');
      expect(session.memberships.single.parkingDetails, 'Basement level');
      client.close();
    },
  );

  test('session restoration clears a token rejected by the backend', () async {
    final storage = _MemorySessionStorage()..token = 'expired-token';
    final client = ApiClient(
      sessionStorage: storage,
      baseUrl: 'https://api.example.test/api/v1',
      client: MockClient(
        (_) async => http.Response(
          '{"success":false,"message":"Authentication token has expired"}',
          401,
        ),
      ),
    );
    final repository = AuthRepository(
      apiClient: client,
      sessionStorage: storage,
    );

    expect(await repository.restoreSession(), isNull);
    expect(storage.token, isNull);
    client.close();
  });

  test(
    'session restoration preserves credentials during a service outage',
    () async {
      final storage = _MemorySessionStorage()..token = 'still-valid-token';
      final client = ApiClient(
        sessionStorage: storage,
        baseUrl: 'https://api.example.test/api/v1',
        client: MockClient(
          (_) async =>
              http.Response('{"success":false,"message":"server error"}', 503),
        ),
      );
      final repository = AuthRepository(
        apiClient: client,
        sessionStorage: storage,
      );

      await expectLater(
        repository.restoreSession(),
        throwsA(isA<ApiException>()),
      );
      expect(storage.token, 'still-valid-token');
      client.close();
    },
  );
}
