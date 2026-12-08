import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/core/network/api_client.dart';
import 'package:frontend/core/storage/session_storage.dart';
import 'package:frontend/core/theme/app_theme.dart';
import 'package:frontend/features/auth/data/auth_controller.dart';
import 'package:frontend/features/auth/data/auth_provider.dart';
import 'package:frontend/features/auth/data/auth_repository.dart';
import 'package:frontend/features/auth/screens/forgot_password_screen.dart';
import 'package:frontend/features/auth/screens/login_screen.dart';
import 'package:frontend/features/auth/screens/registration_screen.dart';
import 'package:frontend/features/auth/screens/society_join_screen.dart';
import 'package:frontend/features/auth/screens/splash_screen.dart';
import 'package:frontend/features/auth/screens/welcome_screen.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _MemorySessionStorage implements SessionStorage {
  @override
  Future<void> deleteMembershipId() async {}
  @override
  Future<void> deleteDashboardSelection() async {}

  @override
  Future<void> deleteToken() async {}

  @override
  Future<String?> readMembershipId() async => null;
  @override
  Future<String?> readDashboardSelection() async => null;

  @override
  Future<String?> readToken() async => null;

  @override
  Future<void> writeMembershipId(String membershipId) async {}
  @override
  Future<void> writeDashboardSelection(String selection) async {}

  @override
  Future<void> writeToken(String token) async {}
}

class _TestAuth {
  _TestAuth() {
    apiClient = ApiClient(
      sessionStorage: _MemorySessionStorage(),
      baseUrl: 'https://api.example.test/api/v1',
      client: MockClient(
        (_) async => http.Response(
          '{"success":false,"message":"Invalid username or password"}',
          401,
        ),
      ),
    );
    controller = AuthController(
      repository: AuthRepository(
        apiClient: apiClient,
        sessionStorage: _MemorySessionStorage(),
      ),
    );
  }

  late final ApiClient apiClient;
  late final AuthController controller;

  void dispose() {
    controller.dispose();
    apiClient.close();
  }
}

void main() {
  test('theme defines Inter typography and light system bars', () {
    final theme = AppTheme.light;
    expect(theme.textTheme.bodyMedium?.fontFamily, 'Inter');
    expect(theme.textTheme.headlineLarge?.fontSize, 24);
    expect(theme.textTheme.headlineMedium?.fontSize, 22);
    expect(theme.textTheme.bodyMedium?.fontSize, 14);
    expect(theme.textTheme.displaySmall?.fontSize, 30);
    expect(
      AppTheme.systemUiOverlayStyle.statusBarIconBrightness,
      Brightness.dark,
    );
    expect(
      AppTheme.systemUiOverlayStyle.systemNavigationBarIconBrightness,
      Brightness.dark,
    );
  });

  Future<void> openLogin(WidgetTester tester, _TestAuth auth) async {
    await tester.pumpWidget(
      AuthProvider(
        controller: auth.controller,
        child: MaterialApp(theme: AppTheme.light, home: const LoginScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('splash opens welcome and the welcome screen opens login', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const SplashScreen()),
    );
    await tester.pump();

    expect(find.text('Society Ease'), findsOneWidget);
    expect(find.text('Your Society, Simplified.'), findsOneWidget);
    expect(find.text('Welcome Back'), findsNothing);

    await tester.pump(SplashScreen.holdDuration);
    await tester.pumpAndSettle();

    expect(find.text('Your Society, Simplified.'), findsNothing);
    expect(find.text('Welcome to Society Ease'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Society Ease'), findsOneWidget);

    await tester.ensureVisible(find.text('Sign in'));
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome Back'), findsOneWidget);
  });

  testWidgets('demo role selection is hidden unless explicitly enabled', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const WelcomeScreen()),
    );
    expect(find.text('Explore demo roles'), findsNothing);
  });

  testWidgets('login requires assigned username and password', (tester) async {
    final auth = _TestAuth();
    addTearDown(auth.dispose);
    await openLogin(tester, auth);

    await tester.tap(find.text('Log in'));
    await tester.pump();

    expect(find.text('Username is required'), findsOneWidget);
    expect(find.text('Password is required'), findsOneWidget);
  });

  testWidgets('login rejects an invalid username', (tester) async {
    final auth = _TestAuth();
    addTearDown(auth.dispose);
    await openLogin(tester, auth);

    await tester.enterText(find.byType(TextFormField).at(0), 'not a username');
    await tester.enterText(find.byType(TextFormField).at(1), 'secret');
    await tester.tap(find.text('Log in'));
    await tester.pump();

    expect(
      find.text('Enter the assigned username from your invitation'),
      findsOneWidget,
    );
  });

  testWidgets('password visibility toggles', (tester) async {
    final auth = _TestAuth();
    addTearDown(auth.dispose);
    await openLogin(tester, auth);

    TextField passwordField() {
      return tester.widget<TextField>(find.byType(TextField).at(1));
    }

    expect(passwordField().obscureText, isTrue);

    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(passwordField().obscureText, isFalse);

    await tester.tap(find.byTooltip('Hide password'));
    await tester.pump();
    expect(passwordField().obscureText, isTrue);
  });

  testWidgets('server rejects invalid login credentials visibly', (
    tester,
  ) async {
    final auth = _TestAuth();
    addTearDown(auth.dispose);
    await openLogin(tester, auth);

    await tester.enterText(find.byType(TextFormField).at(0), 'A-101-ABC');
    await tester.enterText(find.byType(TextFormField).at(1), 'secret');
    await tester.tap(find.text('Log in'));
    await tester.pump();

    await tester.pumpAndSettle();
    expect(find.text('Invalid username or password'), findsOneWidget);
    expect(find.text('Welcome Back'), findsOneWidget);
  });

  testWidgets('login lays out on a small screen with the keyboard open', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(320, 480));
    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);

    final auth = _TestAuth();
    addTearDown(auth.dispose);
    await openLogin(tester, auth);

    expect(find.text('Welcome Back'), findsOneWidget);
    expect(find.text('Log in'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('forgot password clearly reports the unavailable backend flow', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const ForgotPasswordScreen()),
    );
    expect(find.text('Reset your password'), findsOneWidget);
    expect(
      find.textContaining('does not provide a secure password-reset endpoint'),
      findsOneWidget,
    );
  });

  testWidgets('resident invitation code is carried into registration', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const SocietyJoinScreen()),
    );
    expect(find.text('Join your society'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'SE-7K9P-X4QM');
    await tester.tap(find.text('Continue to registration'));
    await tester.pumpAndSettle();
    expect(find.text('Create your account'), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(find.byType(TextFormField).at(1))
          .controller
          ?.text,
      'SE-7K9P-X4QM',
    );
  });

  testWidgets('auth entry screens fit common phone widths', (tester) async {
    const sizes = [Size(320, 568), Size(360, 800), Size(430, 932)];
    addTearDown(() => tester.binding.setSurfaceSize(null));

    for (final size in sizes) {
      await tester.binding.setSurfaceSize(size);
      for (final screen in [
        const LoginScreen(),
        const WelcomeScreen(),
        const RegistrationScreen(),
        const ForgotPasswordScreen(),
        const SocietyJoinScreen(),
      ]) {
        await tester.pumpWidget(
          MaterialApp(theme: AppTheme.light, home: screen),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$screen at $size');
      }
    }
  });
}
