class AuthUser {
  const AuthUser({
    required this.id,
    required this.fullName,
    required this.email,
    required this.phone,
  });

  final String id;
  final String fullName;
  final String email;
  final String phone;

  factory AuthUser.fromJson(Map<String, dynamic> json) => AuthUser(
    id: _stringValue(json['id'], 'user.id'),
    fullName: _stringValue(json['fullName'], 'user.fullName'),
    email: _stringValue(json['email'], 'user.email'),
    phone: _stringValue(json['phone'], 'user.phone'),
  );
}

class SocietyMembership {
  const SocietyMembership({
    required this.id,
    required this.societyId,
    required this.societyName,
    required this.role,
    required this.status,
    this.flatId,
    this.flatNumber,
    this.wing,
    this.floor,
    this.flatType,
  });

  final String id;
  final String societyId;
  final String societyName;
  final String role;
  final String status;
  final String? flatId;
  final String? flatNumber;
  final String? wing;
  final int? floor;
  final String? flatType;

  bool get isActive => status == 'active';
  bool get isSupportedRole =>
      role == 'resident' || role == 'treasurer' || role == 'secretary';

  factory SocietyMembership.fromJson(Map<String, dynamic> json) {
    final society = _mapValue(json['society']);
    final flat = _mapValueOrEmpty(json['flat']);
    return SocietyMembership(
      id: _stringValue(json['id'], 'membership.id'),
      societyId: _stringValue(
        json['societyId'] ?? society['id'],
        'membership.societyId',
      ),
      societyName: _optionalString(society['name']) ?? 'Society',
      role: _stringValue(json['role'], 'membership.role'),
      status: _stringValue(json['status'], 'membership.status'),
      flatId: _optionalString(json['flatId']) ?? _optionalString(flat['id']),
      flatNumber: _optionalString(flat['flatNumber']),
      wing: _optionalString(flat['wing']),
      floor: _optionalInt(flat['floor']),
      flatType: _optionalString(flat['flatType']),
    );
  }

  factory SocietyMembership.fromSocietyListEntry(Map<String, dynamic> entry) {
    final membership = _mapValue(entry['membership']);
    final society = _mapValue(entry['society']);
    return SocietyMembership.fromJson({
      ...membership,
      'society': society,
      'societyId': society['id'],
    });
  }
}

class AuthSession {
  const AuthSession({required this.user, required this.memberships});

  final AuthUser user;
  final List<SocietyMembership> memberships;

  factory AuthSession.fromProfile(Map<String, dynamic> data) {
    final userData = _mapValue(data['user']);
    final membershipsData = data['memberships'];
    if (membershipsData is! List) {
      throw const FormatException('The server returned invalid memberships.');
    }
    return AuthSession(
      user: AuthUser.fromJson(userData),
      memberships: membershipsData
          .map(
            (membership) => SocietyMembership.fromJson(_mapValue(membership)),
          )
          .toList(growable: false),
    );
  }
}

Map<String, dynamic> _mapValue(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  throw const FormatException('The server returned invalid data.');
}

Map<String, dynamic> _mapValueOrEmpty(Object? value) {
  if (value == null) return const {};
  return _mapValue(value);
}

String _stringValue(Object? value, String field) {
  if (value is String && value.isNotEmpty) return value;
  throw FormatException('The server response is missing $field.');
}

String? _optionalString(Object? value) =>
    value is String && value.isNotEmpty ? value : null;

int? _optionalInt(Object? value) => value is num ? value.toInt() : null;
