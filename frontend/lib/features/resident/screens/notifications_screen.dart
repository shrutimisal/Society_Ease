import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../shared/widgets/empty_state.dart';

class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: AppBar(
      backgroundColor: AppColors.surface,
      title: const Text('Notifications'),
    ),
    body: const EmptyStateView(
      icon: Icons.notifications_off_outlined,
      title: 'Notifications unavailable',
      message:
          'A live notifications service is not available yet. No sample notifications are shown.',
    ),
  );
}
