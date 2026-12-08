import 'package:flutter/foundation.dart';

import '../../../core/network/api_exception.dart';
import 'auth_models.dart';
import 'auth_repository.dart';

class AuthController extends ChangeNotifier {
  AuthController({required AuthRepository repository})
    : _repository = repository;

  final AuthRepository _repository;

  AuthSession? _session;
  SocietyMembership? _selectedMembership;
  bool _isRestoring = true;
  bool _isSubmitting = false;
  bool _requiresDashboardRoleSelection = false;
  String? _restoreError;

  AuthSession? get session => _session;
  SocietyMembership? get selectedMembership => _selectedMembership;
  bool get isRestoring => _isRestoring;
  bool get isSubmitting => _isSubmitting;
  String? get restoreError => _restoreError;
  bool get isAuthenticated => _session != null;
  bool get requiresDashboardRoleSelection => _requiresDashboardRoleSelection;

  List<SocietyMembership> get activeMemberships =>
      _session?.memberships
          .where((membership) => membership.isActive)
          .toList(growable: false) ??
      const [];

  Future<void> restoreSession() async {
    _isRestoring = true;
    _restoreError = null;
    notifyListeners();
    try {
      _session = await _repository.restoreSession();
      await _restoreSelectedMembership();
    } on ApiException catch (error) {
      _session = null;
      _selectedMembership = null;
      _restoreError = error.message;
    } on FormatException {
      _session = null;
      _selectedMembership = null;
      _restoreError =
          'The server returned an invalid session. Please retry or sign in again.';
    } finally {
      _isRestoring = false;
      notifyListeners();
    }
  }

  Future<void> login({
    String? username,
    String? email,
    required String password,
  }) async {
    _isSubmitting = true;
    _restoreError = null;
    notifyListeners();
    try {
      _session = await _repository.login(
        username: username,
        email: email,
        password: password,
      );
      await _restoreSelectedMembership();
    } finally {
      _isSubmitting = false;
      notifyListeners();
    }
  }

  Future<void> register({
    required String username,
    required String invitationCode,
    required String password,
    required String confirmPassword,
  }) async {
    _isSubmitting = true;
    _restoreError = null;
    notifyListeners();
    try {
      _session = await _repository.register(
        username: username,
        invitationCode: invitationCode,
        password: password,
        confirmPassword: confirmPassword,
      );
      await _restoreSelectedMembership();
    } finally {
      _isSubmitting = false;
      notifyListeners();
    }
  }

  Future<void> chooseMembership(SocietyMembership membership) async {
    if (!membership.isActive || !membership.isSupportedRole) {
      throw StateError('This membership cannot access the application.');
    }
    if (!_session!.memberships.any((item) => item.id == membership.id)) {
      throw StateError('This membership does not belong to the current user.');
    }
    await _repository.selectMembership(membership.id);
    final savedRole = await _savedRoleFor(membership);
    if (savedRole != null) {
      _selectedMembership = membership.withRole(savedRole);
      _requiresDashboardRoleSelection = false;
    } else if (membership.dashboardRoles.length > 1) {
      _selectedMembership = membership;
      _requiresDashboardRoleSelection = true;
    } else {
      final role = membership.dashboardRoles.single;
      _selectedMembership = membership.withRole(role);
      _requiresDashboardRoleSelection = false;
      await _repository.selectDashboard(membership.id, role);
    }
    notifyListeners();
  }

  Future<void> chooseDashboardRole(String role) async {
    final membership = _selectedMembership;
    if (membership == null || !membership.dashboardRoles.contains(role)) {
      throw StateError('This role is not assigned to the selected membership.');
    }
    await _repository.selectDashboard(membership.id, role);
    _selectedMembership = membership.withRole(role);
    _requiresDashboardRoleSelection = false;
    notifyListeners();
  }

  Future<void> logout() async {
    _isSubmitting = true;
    notifyListeners();
    try {
      await _repository.logout();
    } finally {
      _session = null;
      _selectedMembership = null;
      _requiresDashboardRoleSelection = false;
      _isSubmitting = false;
      notifyListeners();
    }
  }

  Future<void> _restoreSelectedMembership() async {
    _selectedMembership = null;
    _requiresDashboardRoleSelection = false;
    final session = _session;
    if (session == null) {
      _selectedMembership = null;
      _requiresDashboardRoleSelection = false;
      return;
    }
    final active = session.memberships
        .where(
          (membership) => membership.isActive && membership.isSupportedRole,
        )
        .toList(growable: false);
    final savedId = await _repository.readSelectedMembershipId();
    for (final membership in active) {
      if (membership.id == savedId) {
        await _selectRestoredRole(membership);
        break;
      }
    }

    if (_selectedMembership == null && active.length == 1) {
      await _selectRestoredRole(active.single);
      await _repository.selectMembership(active.single.id);
    }
  }

  Future<void> _selectRestoredRole(SocietyMembership membership) async {
    final savedRole = await _savedRoleFor(membership);
    if (savedRole != null) {
      _selectedMembership = membership.withRole(savedRole);
      _requiresDashboardRoleSelection = false;
    } else if (membership.dashboardRoles.length > 1) {
      _selectedMembership = membership;
      _requiresDashboardRoleSelection = true;
    } else {
      final role = membership.dashboardRoles.single;
      _selectedMembership = membership.withRole(role);
      _requiresDashboardRoleSelection = false;
      await _repository.selectDashboard(membership.id, role);
    }
  }

  Future<String?> _savedRoleFor(SocietyMembership membership) async {
    final value = await _repository.readDashboardSelection();
    if (value == null) return null;
    final separator = value.lastIndexOf(':');
    if (separator < 0 || value.substring(0, separator) != membership.id) {
      return null;
    }
    final role = value.substring(separator + 1);
    return membership.dashboardRoles.contains(role) ? role : null;
  }
}
