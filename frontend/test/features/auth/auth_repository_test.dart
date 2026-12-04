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
  test(
    'login parses user and active membership and stores the token',
    () async {
      final storage = _MemorySessionStorage();
      final client = ApiClient(
        sessionStorage: storage,
        baseUrl: 'https://api.example.test/api/v1',
        client: MockClient((request) async {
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
      final repository = AuthRepository(
        apiClient: client,
        sessionStorage: storage,
      );

      final session = await repository.login(
        email: ' resident@example.test ',
        password: 'valid-password',
      );

      expect(storage.token, 'issued-token');
      expect(session.user.fullName, 'Resident One');
      expect(session.memberships.single.isActive, isTrue);
      expect(session.memberships.single.flatNumber, 'A-101');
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
