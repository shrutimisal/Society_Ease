class SocietyNotificationModel {
  final String id;
  final String title;
  final String message;
  final DateTime timestamp;
  final String category; // 'billing', 'payment', 'verification', 'general'
  bool isRead;
  final String? relatedId; // billId, submissionId, etc.
  final String targetRole; // 'resident', 'treasurer', 'secretary', 'all'

  SocietyNotificationModel({
    required this.id,
    required this.title,
    required this.message,
    required this.timestamp,
    required this.category,
    this.isRead = false,
    this.relatedId,
    this.targetRole = 'all',
  });
}
