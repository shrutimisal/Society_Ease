import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class SessionStorage {
  Future<String?> readToken();
  Future<void> writeToken(String token);
  Future<void> deleteToken();
  Future<String?> readMembershipId();
  Future<void> writeMembershipId(String membershipId);
  Future<void> deleteMembershipId();
  Future<String?> readDashboardSelection();
  Future<void> writeDashboardSelection(String selection);
  Future<void> deleteDashboardSelection();
}

class SecureSessionStorage implements SessionStorage {
  SecureSessionStorage({FlutterSecureStorage? storage})
    : _storage = storage ?? FlutterSecureStorage();

  static const _tokenKey = 'society_ease_access_token';
  static const _membershipKey = 'society_ease_membership_id';
  static const _dashboardSelectionKey = 'society_ease_dashboard_selection';

  final FlutterSecureStorage _storage;

  @override
  Future<String?> readToken() => _storage.read(key: _tokenKey);

  @override
  Future<void> writeToken(String token) =>
      _storage.write(key: _tokenKey, value: token);

  @override
  Future<void> deleteToken() => _storage.delete(key: _tokenKey);

  @override
  Future<String?> readMembershipId() => _storage.read(key: _membershipKey);

  @override
  Future<void> writeMembershipId(String membershipId) =>
      _storage.write(key: _membershipKey, value: membershipId);

  @override
  Future<void> deleteMembershipId() => _storage.delete(key: _membershipKey);

  @override
  Future<String?> readDashboardSelection() =>
      _storage.read(key: _dashboardSelectionKey);

  @override
  Future<void> writeDashboardSelection(String selection) =>
      _storage.write(key: _dashboardSelectionKey, value: selection);

  @override
  Future<void> deleteDashboardSelection() =>
      _storage.delete(key: _dashboardSelectionKey);
}
