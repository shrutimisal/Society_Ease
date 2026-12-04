import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../widgets/auth_brand_header.dart';
import '../widgets/auth_text_field.dart';
import '../widgets/primary_button.dart';
import 'registration_screen.dart';

class SocietyJoinScreen extends StatefulWidget {
  const SocietyJoinScreen({super.key});

  @override
  State<SocietyJoinScreen> createState() => _SocietyJoinScreenState();
}

class _SocietyJoinScreenState extends State<SocietyJoinScreen> {
  final _formKey = GlobalKey<FormState>();
  final _codeController = TextEditingController();

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  String? _required(String? value) {
    if (value == null || value.trim().isEmpty) return 'This field is required';
    return null;
  }

  void _continue() {
    FocusScope.of(context).unfocus();
    if (_formKey.currentState?.validate() ?? false) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              RegistrationScreen(invitationToken: _codeController.text.trim()),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(),
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - 40).clamp(
                  0,
                  double.infinity,
                ),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const AuthBrandHeader(),
                        const SizedBox(height: 40),
                        const Text(
                          'Join your society',
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.5,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Enter the invitation token provided by your society committee. The server validates it and links your membership; access may require committee approval.',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 15,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 28),
                        AuthTextField(
                          controller: _codeController,
                          label: 'Society invitation token',
                          textInputAction: TextInputAction.done,
                          validator: _required,
                          onFieldSubmitted: (_) => _continue(),
                        ),
                        const SizedBox(height: 20),
                        PrimaryButton(
                          label: 'Continue to registration',
                          onPressed: _continue,
                        ),
                        const SizedBox(height: 20),
                        const Text(
                          'Need an invitation code? Contact your society committee.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
