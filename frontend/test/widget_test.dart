import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/app.dart';
import 'package:frontend/features/auth/screens/login_screen.dart';
import 'package:frontend/features/auth/screens/splash_screen.dart';

void main() {
  Future<void> openLogin(WidgetTester tester) async {
    await tester.pumpWidget(const SocietyEaseApp());
    await tester.pump(SplashScreen.holdDuration);
    await tester.pumpAndSettle();
  }

  testWidgets('splash shows branding then opens login', (tester) async {
    await tester.pumpWidget(const SocietyEaseApp());
    await tester.pump();

    expect(find.text('Society Ease'), findsOneWidget);
    expect(find.text('Your Society, Simplified.'), findsOneWidget);
    expect(find.text('Welcome Back'), findsNothing);

    await tester.pump(SplashScreen.holdDuration);
    await tester.pumpAndSettle();

    expect(find.text('Your Society, Simplified.'), findsNothing);
    expect(find.text('Welcome Back'), findsOneWidget);
    expect(find.text('Sign in to manage your society.'), findsOneWidget);
    expect(find.text('Society Ease'), findsOneWidget);
  });

  testWidgets('login requires email and password', (tester) async {
    await openLogin(tester);

    await tester.tap(find.text('Log in'));
    await tester.pump();

    expect(find.text('Email is required'), findsOneWidget);
    expect(find.text('Password is required'), findsOneWidget);
    expect(find.text(LoginScreen.prototypeMessage), findsNothing);
  });

  testWidgets('login rejects an invalid email', (tester) async {
    await openLogin(tester);

    await tester.enterText(find.byType(TextFormField).at(0), 'not-an-email');
    await tester.enterText(find.byType(TextFormField).at(1), 'secret');
    await tester.tap(find.text('Log in'));
    await tester.pump();

    expect(find.text('Enter a valid email address'), findsOneWidget);
    expect(find.text(LoginScreen.prototypeMessage), findsNothing);
  });

  testWidgets('password visibility toggles', (tester) async {
    await openLogin(tester);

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

  testWidgets('valid input shows a prototype response, not a signed-in state', (
    tester,
  ) async {
    await openLogin(tester);

    await tester.enterText(
      find.byType(TextFormField).at(0),
      'resident@society.com',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'secret');
    await tester.tap(find.text('Log in'));
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('signed in'), findsNothing);

    await tester.pump(LoginScreen.feedbackDelay);
    await tester.pump();

    expect(find.text(LoginScreen.prototypeMessage), findsOneWidget);
    expect(find.textContaining('not been signed in'), findsOneWidget);
    expect(find.textContaining('Welcome to'), findsNothing);
  });

  testWidgets('login lays out on a small screen with the keyboard open', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(320, 480));
    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);

    await openLogin(tester);

    expect(find.text('Welcome Back'), findsOneWidget);
    expect(find.text('Log in'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('forgot password shows coming soon', (tester) async {
    await openLogin(tester);

    await tester.tap(find.text('Forgot password?'));
    await tester.pump();

    expect(find.text(LoginScreen.comingSoonMessage), findsOneWidget);
  });
}
