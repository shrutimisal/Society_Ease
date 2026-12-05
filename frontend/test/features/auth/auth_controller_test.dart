import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/core/network/api_client.dart';
import 'package:frontend/core/storage/session_storage.dart';
import 'package:frontend/features/auth/data/auth_controller.dart';
import 'package:frontend/features/auth/data/auth_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _MemorySessionStorage implements SessionStorage {
  String? token = 'session-token';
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
    'restores active memberships and persists an explicit selection',
    () async {
      final storage = _MemorySessionStorage();
      final client = ApiClient(
        sessionStorage: storage,
        baseUrl: 'https://api.example.test/api/v1',
        client: MockClient((request) async {
          expect(request.headers['Authorization'], 'Bearer session-token');
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'user': {
                  'id': 'user-1',
                  'fullName': 'Committee Member',
                  'email': 'member@example.test',
                  'phone': '9876543210',
                },
                'memberships': [
                  {
                    'id': 'membership-resident',
                    'societyId': 'society-1',
                    'society': {'id': 'society-1', 'name': 'Sample Society'},
                    'role': 'resident',
                    'status': 'active',
                  },
                  {
                    'id': 'membership-treasurer',
                    'societyId': 'society-2',
                    'society': {'id': 'society-2', 'name': 'Second Society'},
                    'role': 'resident',
                    'roles': ['resident', 'treasurer'],
                    'status': 'active',
                  },
                  {
                    'id': 'membership-invited',
                    'societyId': 'society-3',
                    'society': {'id': 'society-3', 'name': 'Pending Society'},
                    'role': 'resident',
                    'status': 'invited',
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

      expect(
        controller.isAuthenticated,
        isTrue,
        reason: controller.restoreError,
      );
      expect(controller.activeMemberships, hasLength(2));
      expect(controller.selectedMembership, isNull);

      await controller.chooseMembership(controller.activeMemberships.last);

      expect(controller.selectedMembership?.role, 'resident');
      expect(storage.membershipId, 'membership-treasurer');

      controller.chooseDashboardRole('treasurer');
      expect(controller.selectedMembership?.role, 'treasurer');
    },
  );
}
