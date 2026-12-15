import 'package:flutter/material.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/demo_mode.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/society_provider.dart';
import '../../prototype/resident/screens/demo_resident_shell.dart';
import '../../secretary/screens/secretary_shell.dart';
import '../../treasurer/screens/treasurer_shell.dart';
import '../data/auth_provider.dart';
import 'login_screen.dart';

class RoleSelectionScreen extends StatelessWidget {
  const RoleSelectionScreen({super.key});

  bool _isAllowed(BuildContext context) {
    if (SocietyProvider.maybeOf(context) == null) return false;
    if (!DemoMode.enabled && AuthProvider.maybeOf(context) != null) {
      return false;
    }
    return true;
  }

  void _selectRole(BuildContext context, UserRole role) {
    if (!_isAllowed(context)) return;
    final repo = SocietyProvider.read(context);
    repo.setRole(role);

    Widget targetShell;
    switch (role) {
      case UserRole.resident:
        targetShell = const DemoResidentShell();
        break;
      case UserRole.treasurer:
        targetShell = const TreasurerShell();
        break;
      case UserRole.secretary:
        targetShell = const SecretaryShell();
        break;
    }

    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => targetShell),
      (route) => false,
    );
  }

  void _logout(BuildContext context) {
    final navigator = Navigator.of(context);
    if (!DemoMode.enabled &&
        AuthProvider.maybeOf(context) != null &&
        navigator.canPop()) {
      navigator.pop();
      return;
    }
    navigator.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_isAllowed(context)) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppColors.surface,
          elevation: 0,
          title: const Text('Demo Mode Unavailable'),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.lock_outline,
                  size: 40,
                  color: AppColors.navy,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Demo role selection is disabled in authenticated builds and cannot bypass sign-in.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: () => _logout(context),
                  child: const Text('Return to Sign In'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final repo = SocietyProvider.of(context);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: const Text(
          'Select Role (Prototype)',
          style: TextStyle(
            color: AppColors.navy,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Log out',
            icon: const Icon(Icons.logout, color: AppColors.navyMuted),
            onPressed: () => _logout(context),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.blueSoft,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppColors.blue.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.info_outline,
                          color: AppColors.navy,
                          size: 22,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Prototype Role Switching',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                  color: AppColors.navy,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'This development-only shortcut bypasses backend sign-in and opens sample in-memory data. It never authenticates you or changes a society membership. Enable it explicitly with ENABLE_DEMO_MODE=true in a debug build.',
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.4,
                                  color: AppColors.textPrimary.withValues(
                                    alpha: 0.85,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'Available Roles',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Resident Card
                  _RoleCard(
                    role: UserRole.resident,
                    icon: Icons.home_outlined,
                    accentColor: AppColors.blue,
                    title: 'Resident',
                    userName: 'Rahul Sharma (Flat A-402)',
                    tag: 'Personal Access',
                    description:
                        'Pay maintenance dues, choose online/offline payment methods, submit offline UTR references, view transaction history, download confirmed receipts, and view society notifications.',
                    badgeText: repo.residentOutstandingDues > 0
                        ? 'Dues: ₹${repo.residentOutstandingDues.round()}'
                        : 'No Dues',
                    onSelect: () => _selectRole(context, UserRole.resident),
                  ),
                  const SizedBox(height: 16),

                  // Treasurer Card
                  _RoleCard(
                    role: UserRole.treasurer,
                    icon: Icons.account_balance_outlined,
                    accentColor: AppColors.blue,
                    title: 'Treasurer',
                    userName: 'Vikram Mehta (Flat B-101)',
                    tag: 'Financial Management',
                    description:
                        'Manage society finances across all 140 flats, verify offline payments (Approve or Reject with mandatory reason), generate monthly billing cycles, view collection reports and transaction ledger.',
                    badgeText:
                        '${repo.pendingVerificationCount} Pending Verifications',
                    onSelect: () => _selectRole(context, UserRole.treasurer),
                  ),
                  const SizedBox(height: 16),

                  // Secretary Card
                  _RoleCard(
                    role: UserRole.secretary,
                    icon: Icons.shield_outlined,
                    accentColor: AppColors.blue,
                    title: 'Secretary',
                    userName: 'Anita Desai (Flat C-303)',
                    tag: 'Rate Configuration',
                    description:
                        'Review collection statistics, flat-wise dues, reports and audit history, and edit maintenance and parking rates. Payment verification remains with the Treasurer.',
                    badgeText: 'Rate Configuration Access',
                    onSelect: () => _selectRole(context, UserRole.secretary),
                  ),

                  const SizedBox(height: 32),
                  OutlinedButton.icon(
                    onPressed: () => _logout(context),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.navy,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      side: const BorderSide(color: AppColors.border),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.arrow_back, size: 18),
                    label: const Text(
                      'Back to Login',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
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

class _RoleCard extends StatelessWidget {
  final UserRole role;
  final IconData icon;
  final Color accentColor;
  final String title;
  final String userName;
  final String tag;
  final String description;
  final String badgeText;
  final VoidCallback onSelect;

  const _RoleCard({
    required this.role,
    required this.icon,
    required this.accentColor,
    required this.title,
    required this.userName,
    required this.tag,
    required this.description,
    required this.badgeText,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onSelect,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: accentColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(icon, color: accentColor, size: 28),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                title,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.navy,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: accentColor.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    tag,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: accentColor,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            userName,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  description,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textPrimary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.fieldFill,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Text(
                        badgeText,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.navy,
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Text(
                          'Open $title',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: accentColor,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.arrow_forward_rounded,
                          size: 16,
                          color: accentColor,
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
