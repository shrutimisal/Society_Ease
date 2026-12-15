class AuthUser {
  const AuthUser({
    required this.id,
    required this.fullName,
    required this.email,
    required this.username,
    required this.phone,
  });

  final String id;
  final String fullName;
  final String? email;
  final String? username;
  final String? phone;

  factory AuthUser.fromJson(Map<String, dynamic> json) => AuthUser(
    id: _stringValue(json['id'], 'user.id'),
    fullName: _stringValue(json['fullName'], 'user.fullName'),
    email: _optionalString(json['email']),
    username: _optionalString(json['username']),
    phone: _optionalString(json['phone']),
  );
}

class MembershipShop {
  const MembershipShop({
    required this.id,
    required this.shopNumber,
    this.shopName,
    this.isActive = true,
  });

  final String id;
  final String shopNumber;
  final String? shopName;
  final bool isActive;

  String get displayLabel {
    final name = shopName?.trim();
    if (name != null && name.isNotEmpty) {
      return '$shopNumber • $name';
    }
    return shopNumber;
  }

  factory MembershipShop.fromJson(Map<String, dynamic> json) => MembershipShop(
    id: _stringValue(json['id'], 'shop.id'),
    shopNumber: _stringValue(json['shopNumber'], 'shop.shopNumber'),
    shopName: _optionalString(json['shopName']),
    isActive: json['isActive'] is bool ? json['isActive'] as bool : true,
  );
}

class SocietyMembership {
  const SocietyMembership({
    required this.id,
    required this.societyId,
    required this.societyName,
    required this.role,
    required this.roles,
    required this.status,
    this.flatId,
    this.flatNumber,
    this.wing,
    this.floor,
    this.flatType,
    this.flatAreaSqFt,
    this.parkingNumber,
    this.parkingDetails,
    this.shopIds = const [],
    this.shops = const [],
  });

  final String id;
  final String societyId;
  final String societyName;
  final String role;
  final List<String> roles;
  final String status;
  final String? flatId;
  final String? flatNumber;
  final String? wing;
  final int? floor;
  final String? flatType;
  final double? flatAreaSqFt;
  final String? parkingNumber;
  final String? parkingDetails;
  final List<String> shopIds;
  final List<MembershipShop> shops;

  bool get isActive => status == 'active';
  bool get hasFlat => flatId != null && flatId!.isNotEmpty;
  bool get hasShops => shopIds.isNotEmpty || shops.isNotEmpty;

  List<String> get dashboardRoles {
    final hasResident = roles.contains('resident');
    return roles
        .where((value) {
          if (value == 'shop_owner') {
            return !hasResident;
          }
          return value == 'resident' ||
              value == 'treasurer' ||
              value == 'secretary';
        })
        .toList(growable: false);
  }

  bool get isSupportedRole => dashboardRoles.isNotEmpty;

  SocietyMembership withRole(String selectedRole) => SocietyMembership(
    id: id,
    societyId: societyId,
    societyName: societyName,
    role: selectedRole,
    roles: roles,
    status: status,
    flatId: flatId,
    flatNumber: flatNumber,
    wing: wing,
    floor: floor,
    flatType: flatType,
    flatAreaSqFt: flatAreaSqFt,
    parkingNumber: parkingNumber,
    parkingDetails: parkingDetails,
    shopIds: shopIds,
    shops: shops,
  );

  factory SocietyMembership.fromJson(Map<String, dynamic> json) {
    final society = _mapValue(json['society']);
    final flat = _mapValueOrEmpty(json['flat']);
    final role = _stringValue(json['role'], 'membership.role');
    final rolesValue = json['roles'];
    final roles = rolesValue is List
        ? rolesValue.whereType<String>().toSet().toList(growable: false)
        : <String>[role];
    final shopsValue = json['shops'];
    final parsedShops = shopsValue is List
        ? shopsValue
            .map((entry) => MembershipShop.fromJson(_mapValue(entry)))
            .toList(growable: false)
        : const <MembershipShop>[];
    final shopIdsValue = json['shopIds'];
    final parsedShopIds = shopIdsValue is List
        ? shopIdsValue.whereType<String>().toSet().toList(growable: false)
        : parsedShops.map((shop) => shop.id).toSet().toList(growable: false);
    return SocietyMembership(
      id: _stringValue(json['id'], 'membership.id'),
      societyId: _stringValue(
        json['societyId'] ?? society['id'],
        'membership.societyId',
      ),
      societyName: _optionalString(society['name']) ?? 'Society',
      role: role,
      roles: roles.contains(role) ? roles : [role, ...roles],
      status: _stringValue(json['status'], 'membership.status'),
      flatId: _optionalString(json['flatId']) ?? _optionalString(flat['id']),
      flatNumber: _optionalString(flat['flatNumber']),
      wing: _optionalString(flat['wing']),
      floor: _optionalInt(flat['floor']),
      flatType: _optionalString(flat['flatType']),
      flatAreaSqFt: _optionalDouble(flat['areaSqFt']),
      parkingNumber: _optionalString(flat['parkingNumber']),
      parkingDetails: _optionalString(flat['parkingDetails']),
      shopIds: parsedShopIds,
      shops: parsedShops,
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

double? _optionalDouble(Object? value) =>
    value is num && value.isFinite ? value.toDouble() : null;
