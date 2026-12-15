import 'package:flutter/material.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../data/auth_provider.dart';
import '../widgets/auth_brand_header.dart';
import '../widgets/auth_text_field.dart';
import '../widgets/primary_button.dart';

class RegistrationScreen extends StatefulWidget {
  const RegistrationScreen({super.key, this.activationCode});

  final String? activationCode;

  @override
  State<RegistrationScreen> createState() => _RegistrationScreenState();
}

class _RegistrationScreenState extends State<RegistrationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _activationCodeController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  String? _errorMessage;
  bool _submitting = false;
  bool _obscurePassword = true;

  @override
  void initState() {
    super.initState();
    _activationCodeController.text = widget.activationCode ?? '';
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _activationCodeController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  String? _validateUsername(String? value) {
    final username = value?.trim() ?? '';
    if (!RegExp(r'^[A-Za-z0-9]+(?:-[A-Za-z0-9]+)*$').hasMatch(username)) {
      return 'Enter the assigned username from your society';
    }
    return null;
  }

  String? _validatePassword(String? value) {
    if (value == null ||
        !RegExp(r'^(?=.*[A-Za-z])(?=.*\d).{8,128}$').hasMatch(value)) {
      return 'Use 8–128 characters with at least one letter and number';
    }
    return null;
  }

  String? _validateActivationCode(String? value) {
    if (!RegExp(r'^SE-[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}$')
        .hasMatch((value ?? '').trim().toUpperCase())) {
      return 'Enter the valid society activation code provided to you';
    }
    return null;
  }

  String? _validatePasswordConfirmation(String? value) {
    if (value != _passwordController.text) {
      return 'Passwords do not match';
    }
    return null;
  }

  Future<void> _createAccount() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final controller = AuthProvider.of(context);
    setState(() {
      _errorMessage = null;
      _submitting = true;
    });
    try {
      await controller.register(
        username: _usernameController.text,
        activationCode: _activationCodeController.text,
        password: _passwordController.text,
        confirmPassword: _confirmPasswordController.text,
      );
      if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
    } on ApiException catch (error) {
      if (mounted) setState(() => _errorMessage = error.message);
    } on FormatException {
      if (mounted) {
        setState(
          () => _errorMessage =
              'The server returned an invalid response. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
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
                        const SizedBox(height: 32),
                        const Text(
                          'Create your account',
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.5,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Use the assigned username and society activation code provided privately by your society administrator.',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 15,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 24),
                        AuthTextField(
                          controller: _usernameController,
                          label: 'Assigned username',
                          hint: 'A-101-ABC',
                          textCapitalization: TextCapitalization.characters,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.username],
                          validator: _validateUsername,
                        ),
                        const SizedBox(height: 14),
                        AuthTextField(
                          controller: _activationCodeController,
                          label: 'Activation code',
                          hint: 'SE-7K9P-X4QM',
                          textCapitalization: TextCapitalization.characters,
                          textInputAction: TextInputAction.next,
                          validator: _validateActivationCode,
                        ),
                        const SizedBox(height: 14),
                        AuthTextField(
                          controller: _passwordController,
                          label: 'Password',
                          textInputAction: TextInputAction.done,
                          obscureText: _obscurePassword,
                          autofillHints: const [AutofillHints.newPassword],
                          validator: _validatePassword,
                          suffix: IconButton(
                            tooltip: _obscurePassword
                                ? 'Show password'
                                : 'Hide password',
                            onPressed: () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              color: AppColors.navyMuted,
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        AuthTextField(
                          controller: _confirmPasswordController,
                          label: 'Confirm password',
                          textInputAction: TextInputAction.done,
                          obscureText: true,
                          autofillHints: const [AutofillHints.newPassword],
                          validator: _validatePasswordConfirmation,
                          onFieldSubmitted: (_) => _createAccount(),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Contact details are preloaded but not verified. SMS/email OTP verification is not configured.',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 12,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 20),
                        PrimaryButton(
                          label: 'Create account',
                          loading: _submitting,
                          onPressed: _createAccount,
                        ),
                        if (_errorMessage != null) ...[
                          const SizedBox(height: 14),
                          _AuthErrorNotice(message: _errorMessage!),
                        ],
                        const SizedBox(height: 12),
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

class _AuthErrorNotice extends StatelessWidget {
  const _AuthErrorNotice({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.errorSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.25)),
      ),
      child: Text(
        message,
        style: const TextStyle(
          color: AppColors.error,
          fontSize: 13,
          height: 1.4,
        ),
      ),
    );
  }
}
