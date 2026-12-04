import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/constants/demo_mode.dart';
import 'core/network/api_client.dart';
import 'core/storage/session_storage.dart';
import 'core/theme/app_theme.dart';
import 'data/society_provider.dart';
import 'data/society_repository.dart';
import 'features/auth/data/auth_controller.dart';
import 'features/auth/data/auth_provider.dart';
import 'features/auth/data/auth_repository.dart';
import 'features/auth/screens/auth_router.dart';
import 'features/auth/screens/splash_screen.dart';
import 'features/finance/data/finance_provider.dart';
import 'features/finance/data/finance_repository.dart';

class SocietyEaseApp extends StatefulWidget {
  const SocietyEaseApp({super.key});

  @override
  State<SocietyEaseApp> createState() => _SocietyEaseAppState();
}

class _SocietyEaseAppState extends State<SocietyEaseApp> {
  SocietyRepository? _repository;
  ApiClient? _apiClient;
  AuthController? _authController;
  FinanceRepository? _financeRepository;

  @override
  void initState() {
    super.initState();
    if (DemoMode.enabled) {
      _repository = SocietyRepository();
    } else {
      final sessionStorage = SecureSessionStorage();
      _apiClient = ApiClient(sessionStorage: sessionStorage);
      _financeRepository = FinanceRepository(apiClient: _apiClient!);
      _authController = AuthController(
        repository: AuthRepository(
          apiClient: _apiClient!,
          sessionStorage: sessionStorage,
        ),
      );
      unawaited(_authController!.restoreSession());
    }
  }

  @override
  void dispose() {
    _authController?.dispose();
    _apiClient?.dispose();
    _repository?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = MaterialApp(
      title: 'Society Ease',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: DemoMode.enabled ? const SplashScreen() : const AuthRouter(),
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: AppTheme.systemUiOverlayStyle,
        child: child ?? const SizedBox.shrink(),
      ),
    );
    final repository = _repository;
    if (repository != null) {
      return SocietyProvider(repository: repository, child: app);
    }
    return FinanceRepositoryProvider(
      repository: _financeRepository!,
      child: AuthProvider(controller: _authController!, child: app),
    );
  }
}
