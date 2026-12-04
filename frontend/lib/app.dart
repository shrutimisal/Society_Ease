import 'package:flutter/material.dart';

import 'core/theme/app_theme.dart';
import 'data/society_provider.dart';
import 'data/society_repository.dart';
import 'features/auth/screens/splash_screen.dart';

class SocietyEaseApp extends StatefulWidget {
  const SocietyEaseApp({super.key});

  @override
  State<SocietyEaseApp> createState() => _SocietyEaseAppState();
}

class _SocietyEaseAppState extends State<SocietyEaseApp> {
  late final SocietyRepository _repository;

  @override
  void initState() {
    super.initState();
    _repository = SocietyRepository();
  }

  @override
  void dispose() {
    _repository.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SocietyProvider(
      repository: _repository,
      child: MaterialApp(
        title: 'Society Ease',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        home: const SplashScreen(),
      ),
    );
  }
}
