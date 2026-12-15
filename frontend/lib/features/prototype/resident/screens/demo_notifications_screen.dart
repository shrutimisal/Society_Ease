import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../data/models/notification_model.dart';
import '../../../../data/society_provider.dart';
import '../../../shared/widgets/empty_state.dart';

class DemoNotificationsScreen extends StatelessWidget {
  const DemoNotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = SocietyProvider.of(context);
    final notifications = repo.notifications;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: const Text(
          'Notifications & Notices',
          style: TextStyle(
            color: AppColors.navy,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          if (notifications.any((n) => !n.isRead))
            TextButton(
              onPressed: () => repo.markAllNotificationsRead(),
              child: const Text('Mark all as read'),
            ),
        ],
      ),
      body: notifications.isEmpty
          ? const EmptyStateView(
              icon: Icons.notifications_none,
              title: 'No Notifications',
              message: 'Notices from society and bill alerts will appear here.',
            )
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: notifications.length,
              itemBuilder: (context, index) {
                final item = notifications[index];
                return _NotificationItemCard(
                  item: item,
                  onTap: () => repo.markNotificationRead(item.id),
                );
              },
            ),
    );
  }
}

class _NotificationItemCard extends StatelessWidget {
  final SocietyNotificationModel item;
  final VoidCallback onTap;

  const _NotificationItemCard({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    IconData icon;
    Color iconColor;
    Color iconBg;

    switch (item.category) {
      case 'billing':
        icon = Icons.receipt_long;
        iconColor = AppColors.navy;
        iconBg = AppColors.blueSoft;
        break;
      case 'payment':
        icon = Icons.check_circle_outline;
        iconColor = AppColors.success;
        iconBg = AppColors.successSoft;
        break;
      case 'verification':
        icon = Icons.verified_user_outlined;
        iconColor = const Color(0xFF1565C0);
        iconBg = const Color(0xFFE3F2FD);
        break;
      default:
        icon = Icons.campaign_outlined;
        iconColor = AppColors.textSecondary;
        iconBg = AppColors.fieldFill;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: item.isRead ? AppColors.surface : const Color(0xFFF0F5FA),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: item.isRead
              ? AppColors.border
              : AppColors.blue.withValues(alpha: 0.4),
          width: item.isRead ? 1.0 : 1.2,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: iconBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: iconColor, size: 20),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              item.title,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: item.isRead
                                    ? FontWeight.w600
                                    : FontWeight.w700,
                                color: AppColors.navy,
                              ),
                            ),
                          ),
                          if (!item.isRead)
                            Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                color: AppColors.blue,
                                shape: BoxShape.circle,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        item.message,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textPrimary,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        AppFormatters.formatDateTime(item.timestamp),
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
