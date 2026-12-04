import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../data/auth_models.dart';
import '../data/auth_provider.dart';
import '../widgets/auth_brand_header.dart';
import 'splash_screen.dart';
import 'welcome_screen.dart';
import '../../finance/screens/finance_role_shell.dart';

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

    return FinanceRoleShell(
      membership: selectedMembership,
      user: controller.session!.user,
    );
  }
}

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
        ? 'Your account is ready. Ask your society committee for an invitation before accessing society information.'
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
                  '${membership.role[0].toUpperCase()}${membership.role.substring(1)}'
                  '${membership.flatNumber == null ? '' : ' · ${membership.flatNumber}'}',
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
