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
    String? username,
    String? email,
    required String password,
  }) async {
    final identifier = username != null
        ? username.trim().toUpperCase()
        : email?.trim();
    if (identifier == null || identifier.isEmpty) {
      throw ArgumentError('A username is required.');
    }
    final response = await _apiClient.post(
      ApiEndpoints.login,
      authenticated: false,
      body: {
        if (username != null) 'username': identifier,
        if (username == null) 'email': identifier,
        'password': password,
      },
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
    required String username,
    required String invitationCode,
    required String password,
    required String confirmPassword,
  }) async {
    final body = <String, Object?>{
      'username': username.trim().toUpperCase(),
      'invitationCode': invitationCode.trim().toUpperCase(),
      'password': password,
      'confirmPassword': confirmPassword,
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

    if (data['memberships'] is List) {
      return AuthSession.fromProfile(data);
    }
    final profile = await _apiClient.get(ApiEndpoints.currentUser);
    return AuthSession.fromProfile(_requiredData(profile));
  }

  Future<void> selectMembership(String membershipId) =>
      _sessionStorage.writeMembershipId(membershipId);

  Future<String?> readSelectedMembershipId() =>
      _sessionStorage.readMembershipId();

  Future<String?> readDashboardSelection() =>
      _sessionStorage.readDashboardSelection();

  Future<void> selectDashboard(String membershipId, String role) =>
      _sessionStorage.writeDashboardSelection('$membershipId:$role');

  Future<void> clearSession() async {
    await _sessionStorage.deleteToken();
    await _sessionStorage.deleteMembershipId();
    await _sessionStorage.deleteDashboardSelection();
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
