import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../data/society_provider.dart';
import '../../auth/screens/login_screen.dart';
import '../../auth/screens/role_selection_screen.dart';

class ResidentProfileScreen extends StatefulWidget {
  const ResidentProfileScreen({super.key});

  @override
  State<ResidentProfileScreen> createState() => _ResidentProfileScreenState();
}

class _ResidentProfileScreenState extends State<ResidentProfileScreen> {
  bool _notificationsEnabled = true;
  bool _smsReminders = true;

  void _logout(BuildContext context) {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = SocietyProvider.of(context);
    final flat = repo.currentResidentFlat;
    final soc = repo.society;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: const Text(
          'Resident Profile & Settings',
          style: TextStyle(
            color: AppColors.navy,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Member Card
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                children: [
                  CircleAvatar(
                    radius: 36,
                    backgroundColor: AppColors.blueSoft,
                    child: Text(
                      flat?.residentName.substring(0, 2).toUpperCase() ?? 'RS',
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    flat?.residentName ?? 'Rahul Sharma',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.blueSoft,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'Flat ${flat?.flatNumber ?? "A-402"} · ${flat?.occupancyStatus ?? "Owner Occupied"}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.navy,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Divider(color: AppColors.border),
                  const SizedBox(height: 12),
                  _InfoRow(
                    label: 'Wing / Tower',
                    value:
                        'Wing ${flat?.wing ?? "A"} (Floor ${flat?.floor ?? 4})',
                  ),
                  const SizedBox(height: 8),
                  _InfoRow(
                    label: 'Apartment Type',
                    value:
                        '${flat?.type ?? "2BHK"} (${flat?.carpetAreaSqFt ?? 850} sq.ft carpet)',
                  ),
                  const SizedBox(height: 8),
                  _InfoRow(
                    label: 'Parking Slot',
                    value: flat?.parkingSlot ?? 'P-A42',
                  ),
                  const SizedBox(height: 8),
                  _InfoRow(
                    label: 'Mobile Number',
                    value: flat?.contactPhone ?? '+91 98201 44521',
                  ),
                  const SizedBox(height: 8),
                  _InfoRow(
                    label: 'Registered Email',
                    value: flat?.contactEmail ?? 'rahul.sharma@example.com',
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Society Details Card
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Housing Society Details',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _InfoRow(label: 'Society Name', value: soc.name),
                  const SizedBox(height: 8),
                  _InfoRow(
                    label: 'Registration No',
                    value: soc.registrationNumber,
                  ),
                  const SizedBox(height: 8),
                  _InfoRow(label: 'Address', value: soc.address),
                  const SizedBox(height: 8),
                  _InfoRow(label: 'Treasurer', value: soc.treasurerName),
                  const SizedBox(height: 8),
                  _InfoRow(label: 'Secretary', value: soc.secretaryName),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Notification Preferences
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Preferences & Alerts',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Push Notifications for Bills & Notices',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    value: _notificationsEnabled,
                    activeTrackColor: AppColors.navy,
                    onChanged: (val) =>
                        setState(() => _notificationsEnabled = val),
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'SMS Due Date Reminders',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    value: _smsReminders,
                    activeTrackColor: AppColors.navy,
                    onChanged: (val) => setState(() => _smsReminders = val),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            // Role Switcher Button
            OutlinedButton.icon(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const RoleSelectionScreen(),
                  ),
                );
              },
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.blue,
                side: const BorderSide(color: AppColors.blue),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.swap_horiz, size: 20),
              label: const Text(
                'Switch Role (Prototype Role Selector)',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),

            const SizedBox(height: 12),

            // Logout Button
            ElevatedButton.icon(
              onPressed: () => _logout(context),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.error,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.logout, size: 18),
              label: const Text(
                'Log Out to Login Screen',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 2,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        Expanded(
          flex: 3,
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.navy,
            ),
          ),
        ),
      ],
    );
  }
}
