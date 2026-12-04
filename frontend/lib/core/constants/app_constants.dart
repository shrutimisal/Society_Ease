enum UserRole {
  resident,
  treasurer,
  secretary,
}

extension UserRoleExtension on UserRole {
  String get title {
    switch (this) {
      case UserRole.resident:
        return 'Resident';
      case UserRole.treasurer:
        return 'Treasurer';
      case UserRole.secretary:
        return 'Secretary';
    }
  }

  String get description {
    switch (this) {
      case UserRole.resident:
        return 'View maintenance bills, make online/offline payments, download receipts.';
      case UserRole.treasurer:
        return 'Manage society bills, approve/reject offline payments, view collection stats.';
      case UserRole.secretary:
        return 'High-level financial overview, dues tracking, audit reports (Read-only).';
    }
  }

  String get defaultUser {
    switch (this) {
      case UserRole.resident:
        return 'Rahul Sharma (Flat A-402)';
      case UserRole.treasurer:
        return 'Vikram Mehta (Flat B-101)';
      case UserRole.secretary:
        return 'Anita Desai (Flat C-303)';
    }
  }
}
