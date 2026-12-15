import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../data/auth_models.dart';
import '../data/auth_provider.dart';
import '../widgets/auth_brand_header.dart';
import 'splash_screen.dart';
import 'welcome_screen.dart';
import '../../finance/data/finance_provider.dart';
import '../../finance/screens/finance_role_shell.dart';
import '../../resident/screens/resident_shell.dart';

class AuthRouter extends StatelessWidget {
  const AuthRouter({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = AuthProvider.of(context);
    if (controller.isRestoring) {
      return const SplashScreen(autoNavigate: false);
    }
    if (!controller.isAuthenticated) {
      return WelcomeScreen(
        errorMessage: controller.restoreError,
        onRetry: controller.restoreSession,
      );
    }

    final supportedMemberships = controller.activeMemberships;
    if (supportedMemberships.isEmpty) {
      return _MembershipStatusScreen(
        session: controller.session!,
        memberships: controller.session!.memberships,
        onSignOut: controller.logout,
      );
    }

    final selectedMembership = controller.selectedMembership;
    if (selectedMembership == null) {
      return _MembershipPickerScreen(memberships: supportedMemberships);
    }

    if (controller.requiresDashboardRoleSelection) {
      return _DashboardRolePicker(membership: selectedMembership);
    }

    if (selectedMembership.role == 'resident' ||
        selectedMembership.role == 'shop_owner') {
      return ResidentShell(
        membership: selectedMembership,
        repository: FinanceRepositoryProvider.of(context),
      );
    }

    if (selectedMembership.role == 'treasurer' ||
        selectedMembership.role == 'secretary') {
      return FinanceRoleShell(
        membership: selectedMembership,
        user: controller.session!.user,
      );
    }

    return _AuthenticatedDashboardGate(membership: selectedMembership);
  }
}

class _DashboardRolePicker extends StatelessWidget {
  const _DashboardRolePicker({required this.membership});

  final SocietyMembership membership;

  @override
  Widget build(BuildContext context) {
    final controller = AuthProvider.of(context);
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Choose a dashboard'),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            onPressed: controller.logout,
            icon: const Icon(Icons.logout_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const AuthBrandHeader(),
          const SizedBox(height: 20),
          Text(
            membership.societyName,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          const Text('Choose one of the roles assigned to your membership.'),
          const SizedBox(height: 16),
          for (final role in membership.dashboardRoles)
            Card(
              child: ListTile(
                key: ValueKey('dashboard-role-$role'),
                leading: Icon(_roleIcon(role)),
                title: Text('${_roleName(role)} dashboard'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => controller.chooseDashboardRole(role),
              ),
            ),
        ],
      ),
    );
  }
}

/// Keeps authenticated users out of prototype screens until those screens
/// consume live API data. The role switch remains available during this phase.
class _AuthenticatedDashboardGate extends StatelessWidget {
  const _AuthenticatedDashboardGate({required this.membership});

  final SocietyMembership membership;

  @override
  Widget build(BuildContext context) {
    final controller = AuthProvider.of(context);
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text('${_roleName(membership.role)} dashboard'),
        actions: [
          if (membership.dashboardRoles.length > 1)
            PopupMenuButton<String>(
              key: const ValueKey('authenticated-role-switcher'),
              tooltip: 'Switch dashboard',
              icon: const Icon(Icons.swap_horiz),
              onSelected: controller.chooseDashboardRole,
              itemBuilder: (context) => [
                for (final role in membership.dashboardRoles)
                  PopupMenuItem(
                    value: role,
                    child: Text('${_roleName(role)} dashboard'),
                  ),
              ],
            ),
          IconButton(
            tooltip: 'Sign out',
            onPressed: controller.logout,
            icon: const Icon(Icons.logout_outlined),
          ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _roleIcon(membership.role),
                  size: 48,
                  color: AppColors.blue,
                ),
                const SizedBox(height: 16),
                Text(
                  '${_roleName(membership.role)} dashboard selected',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 12),
                Text(
                  'This account is signed in to ${membership.societyName}. '
                  'The original ${_roleName(membership.role).toLowerCase()} '
                  'screens still use prototype sample data, so they are hidden '
                  'until they are connected to authenticated society data.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                if (membership.flatNumber != null) ...[
                  const SizedBox(height: 8),
                  Text('Flat ${membership.flatNumber}'),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _roleName(String role) => switch (role) {
  'resident' => 'Resident',
  'shop_owner' => 'Shop Owner',
  'treasurer' => 'Treasurer',
  'secretary' => 'Secretary',
  _ => role,
};

IconData _roleIcon(String role) => switch (role) {
  'resident' => Icons.home_outlined,
  'shop_owner' => Icons.storefront_outlined,
  'treasurer' => Icons.payments_outlined,
  'secretary' => Icons.apartment_outlined,
  _ => Icons.dashboard_outlined,
};

class _MembershipStatusScreen extends StatelessWidget {
  const _MembershipStatusScreen({
    required this.session,
    required this.memberships,
    required this.onSignOut,
  });

  final AuthSession session;
  final List<SocietyMembership> memberships;
  final Future<void> Function() onSignOut;

  @override
  Widget build(BuildContext context) {
    final hasInvited = memberships.any((item) => item.status == 'invited');
    final title = hasInvited
        ? 'Membership awaiting approval'
        : memberships.isEmpty
        ? 'Join your society'
        : 'Society access unavailable';
    final message = hasInvited
        ? 'Your account is registered, but a society administrator must activate your membership before society data is available.'
        : memberships.isEmpty
        ? 'Your account is ready. Contact your society administrator for an active membership assignment.'
        : 'Your current society membership is not active. Contact a society administrator for help.';

    return _StatusScaffold(
      title: title,
      message: message,
      userName: session.user.fullName,
      onSignOut: onSignOut,
    );
  }
}

class _MembershipPickerScreen extends StatelessWidget {
  const _MembershipPickerScreen({required this.memberships});

  final List<SocietyMembership> memberships;

  @override
  Widget build(BuildContext context) {
    final controller = AuthProvider.of(context);
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Choose a society'),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            onPressed: controller.logout,
            icon: const Icon(Icons.logout_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const AuthBrandHeader(),
          const SizedBox(height: 20),
          for (final membership in memberships)
            Card(
              child: ListTile(
                title: Text(membership.societyName),
                subtitle: Text(
                  '${_roleName(membership.role)}'
                  '${membership.flatNumber == null ? '' : ' · Flat ${membership.flatNumber}'}'
                  '${membership.shopIds.isEmpty ? '' : ' · ${membership.shopIds.length} Shop${membership.shopIds.length == 1 ? '' : 's'}'}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  await controller.chooseMembership(membership);
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _StatusScaffold extends StatelessWidget {
  const _StatusScaffold({
    required this.title,
    required this.message,
    required this.userName,
    this.onSignOut,
  });

  final String title;
  final String message;
  final String userName;
  final Future<void> Function()? onSignOut;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(title),
        actions: [
          if (onSignOut != null)
            IconButton(
              tooltip: 'Sign out',
              onPressed: onSignOut,
              icon: const Icon(Icons.logout_outlined),
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AuthBrandHeader(),
                  const SizedBox(height: 28),
                  Icon(_statusIcon(title), color: AppColors.blue, size: 44),
                  const SizedBox(height: 16),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Hello $userName. $message',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (onSignOut != null)
                    OutlinedButton(
                      onPressed: onSignOut,
                      child: const Text('Sign out'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

IconData _statusIcon(String title) => title.contains('awaiting')
    ? Icons.hourglass_top_rounded
    : title == 'Signed in'
    ? Icons.verified_user_outlined
    : Icons.apartment_outlined;
