import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/storage/session_storage.dart';
import 'auth_models.dart';

class AuthRepository {
  AuthRepository({
    required ApiClient apiClient,
    required SessionStorage sessionStorage,
  }) : _apiClient = apiClient,
       _sessionStorage = sessionStorage;

  final ApiClient _apiClient;
  final SessionStorage _sessionStorage;

  Future<AuthSession?> restoreSession() async {
    final token = await _sessionStorage.readToken();
    if (token == null || token.isEmpty) return null;

    try {
      final response = await _apiClient.get(ApiEndpoints.currentUser);
      return AuthSession.fromProfile(_requiredData(response));
    } on ApiException catch (error) {
      if (error.statusCode == 401 || error.statusCode == 403) {
        await clearSession();
        return null;
      }
      rethrow;
    }
  }

  Future<AuthSession> login({
    required String email,
    required String password,
  }) async {
    final response = await _apiClient.post(
      ApiEndpoints.login,
      authenticated: false,
      body: {'email': email.trim(), 'password': password},
    );
    final data = _requiredData(response);
    final token = data['accessToken'];
    if (token is! String || token.isEmpty) {
      throw const FormatException(
        'The server response is missing an access token.',
      );
    }
    await _sessionStorage.writeToken(token);
    return AuthSession.fromProfile(data);
  }

  Future<AuthSession> register({
    required String fullName,
    required String email,
    required String phone,
    required String password,
    String? societyId,
    String? flatId,
    String? invitationToken,
  }) async {
    final body = <String, Object?>{
      'fullName': fullName.trim(),
      'email': email.trim(),
      'phone': phone.trim(),
      'password': password,
      'societyId': ?societyId,
      'flatId': ?flatId,
      'invitationToken': ?invitationToken?.trim(),
    };
    final response = await _apiClient.post(
      ApiEndpoints.register,
      authenticated: false,
      body: body,
    );
    final data = _requiredData(response);
    final token = data['accessToken'];
    if (token is! String || token.isEmpty) {
      throw const FormatException(
        'The server response is missing an access token.',
      );
    }
    await _sessionStorage.writeToken(token);

    final profile = await _apiClient.get(ApiEndpoints.currentUser);
    return AuthSession.fromProfile(_requiredData(profile));
  }

  Future<void> selectMembership(String membershipId) =>
      _sessionStorage.writeMembershipId(membershipId);

  Future<String?> readSelectedMembershipId() =>
      _sessionStorage.readMembershipId();

  Future<void> clearSession() async {
    await _sessionStorage.deleteToken();
    await _sessionStorage.deleteMembershipId();
  }

  Future<void> logout() async {
    final token = await _sessionStorage.readToken();
    if (token == null || token.isEmpty) {
      await clearSession();
      return;
    }
    try {
      await _apiClient.post(ApiEndpoints.logout);
    } finally {
      await clearSession();
    }
  }

  Map<String, dynamic> _requiredData(Map<String, dynamic> response) {
    final data = response['data'];
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    throw const FormatException('The server returned an invalid response.');
  }
}
