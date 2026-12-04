import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class SessionStorage {
  Future<String?> readToken();
  Future<void> writeToken(String token);
  Future<void> deleteToken();
  Future<String?> readMembershipId();
  Future<void> writeMembershipId(String membershipId);
  Future<void> deleteMembershipId();
}

class SecureSessionStorage implements SessionStorage {
  SecureSessionStorage({FlutterSecureStorage? storage})
    : _storage = storage ?? FlutterSecureStorage();

  static const _tokenKey = 'society_ease_access_token';
  static const _membershipKey = 'society_ease_membership_id';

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
}
