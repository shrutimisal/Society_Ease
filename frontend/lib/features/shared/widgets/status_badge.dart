import 'package:flutter/material.dart';

class StatusBadge extends StatelessWidget {
  final String status;
  final bool isLarge;

  const StatusBadge({
    super.key,
    required this.status,
    this.isLarge = false,
  });

  @override
  Widget build(BuildContext context) {
    Color bg;
    Color fg;
    String label;
    IconData? icon;

    final normStatus = status.toLowerCase().replaceAll(' ', '_');

    switch (normStatus) {
      case 'paid':
      case 'approved':
      case 'completed':
        bg = const Color(0xFFE8F5E9);
        fg = const Color(0xFF2E7D32);
        label = normStatus == 'approved'
            ? 'Approved'
            : (normStatus == 'completed' ? 'Completed' : 'Paid');
        icon = Icons.check_circle_outline;
        break;
      case 'unpaid':
        bg = const Color(0xFFFFF3E0);
        fg = const Color(0xFFE65100);
        label = 'Unpaid';
        icon = Icons.schedule;
        break;
      case 'pending_verification':
      case 'pending':
        bg = const Color(0xFFE3F2FD);
        fg = const Color(0xFF1565C0);
        label = 'Pending Verification';
        icon = Icons.hourglass_top_outlined;
        break;
      case 'overdue':
        bg = const Color(0xFFFFEBEE);
        fg = const Color(0xFFC62828);
        label = 'Overdue';
        icon = Icons.error_outline;
        break;
      case 'rejected':
        bg = const Color(0xFFFFEBEE);
        fg = const Color(0xFFC62828);
        label = 'Rejected';
        icon = Icons.cancel_outlined;
        break;
      default:
        bg = const Color(0xFFECEFF1);
        fg = const Color(0xFF455A64);
        label = status;
    }

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isLarge ? 12 : 8,
        vertical: isLarge ? 6 : 3,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(isLarge ? 20 : 12),
        border: Border.all(color: fg.withValues(alpha: 0.25), width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: isLarge ? 14 : 12, color: fg),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: isLarge ? 12 : 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }
}
