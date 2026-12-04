import 'package:flutter/material.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/society_provider.dart';
import '../../auth/screens/role_selection_screen.dart';

class PrototypeBanner extends StatelessWidget {
  const PrototypeBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = SocietyProvider.of(context);
    final role = repo.currentRole;

    const badgeColor = AppColors.blue;

    final roleBadge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: badgeColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.science_outlined, size: 14, color: badgeColor),
          const SizedBox(width: 4),
          Text(
            'PROTOTYPE MODE',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: badgeColor,
            ),
          ),
        ],
      ),
    );
    final roleLabel = Text(
      'Active Role: ${role.title}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: AppColors.textPrimary,
      ),
    );
    final switchButton = TextButton.icon(
      onPressed: () {
        Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const RoleSelectionScreen()));
      },
      style: TextButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        foregroundColor: AppColors.blue,
      ),
      icon: const Icon(Icons.swap_horiz, size: 16),
      label: const Text(
        'Switch Role',
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border, width: 0.8)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 360) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                roleBadge,
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(child: roleLabel),
                    switchButton,
                  ],
                ),
              ],
            );
          }
          return Row(
            children: [
              roleBadge,
              const SizedBox(width: 8),
              Expanded(child: roleLabel),
              switchButton,
            ],
          );
        },
      ),
    );
  }
}
