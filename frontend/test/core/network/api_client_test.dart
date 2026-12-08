import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/core/network/api_client.dart';
import 'package:frontend/core/network/api_exception.dart';
import 'package:frontend/core/storage/session_storage.dart';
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
  test('sends versioned authenticated JSON requests', () async {
    final storage = _MemorySessionStorage()..token = 'test-access-token';
    final client = ApiClient(
      sessionStorage: storage,
      baseUrl: 'https://api.example.test/api/v1',
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/societies/soc-1/action');
        expect(request.headers['authorization'], 'Bearer test-access-token');
        expect(jsonDecode(request.body), {'confirmed': true});
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {'accepted': true},
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    final response = await client.post(
      '/societies/soc-1/action',
      body: {'confirmed': true},
    );

    expect(response['data'], {'accepted': true});
    client.close();
  });

  test('does not attach a token to public requests', () async {
    final storage = _MemorySessionStorage()..token = 'test-access-token';
    final client = ApiClient(
      sessionStorage: storage,
      baseUrl: 'https://api.example.test/api/v1',
      client: MockClient((request) async {
        expect(request.headers.containsKey('authorization'), isFalse);
        return http.Response('{"success":true,"data":{}}', 200);
      }),
    );

    await client.post('/auth/login', authenticated: false, body: {});
    client.close();
  });

  test('returns safe messages for server errors', () async {
    final client = ApiClient(
      sessionStorage: _MemorySessionStorage(),
      baseUrl: 'https://api.example.test/api/v1',
      client: MockClient(
        (_) async => http.Response(
          '{"success":false,"message":"database password leaked"}',
          500,
        ),
      ),
    );

    await expectLater(
      client.get('/health'),
      throwsA(
        isA<ApiException>()
            .having((error) => error.statusCode, 'statusCode', 500)
            .having(
              (error) => error.message,
              'message',
              'The server encountered an error. Try again later.',
            ),
      ),
    );
    client.close();
  });
}
