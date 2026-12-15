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
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.blueSoft,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.blue.withValues(alpha: .25)),
          ),
          child: const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, color: AppColors.navy),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Society announcements and payment reminders will appear here when a live notifications service is available.',
                  style: TextStyle(color: AppColors.navy, height: 1.4),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        const EmptyStateView(
          icon: Icons.notifications_off_outlined,
          title: 'Notifications unavailable',
          message:
              'No sample notifications are shown in the authenticated application.',
        ),
      ],
    ),
  );
}
