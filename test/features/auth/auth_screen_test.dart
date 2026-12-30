import 'package:civiclens/core/theme/app_theme.dart';
import 'package:civiclens/features/auth/presentation/auth_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrapScreen() {
  return MaterialApp(
    theme: AppTheme.dark,
    home: const AuthScreen(),
  );
}

void main() {
  testWidgets('renders login tab and Google button by default', (tester) async {
    await tester.pumpWidget(_wrapScreen());

    expect(find.text('CivicLens'), findsOneWidget);
    expect(find.text('Continue as'), findsOneWidget);
    expect(find.text('Forgot password?'), findsOneWidget);
    expect(find.text('Sign in with Google'), findsOneWidget);
    expect(find.text('Full name'), findsNothing);
    expect(find.text('Confirm password'), findsNothing);
  });

  testWidgets('switching to Create account shows registration fields',
      (tester) async {
    await tester.pumpWidget(_wrapScreen());

    final registerTab = find.byKey(const Key('tab-register'));
    await tester.ensureVisible(registerTab);
    await tester.tap(registerTab);
    await tester.pumpAndSettle();

    expect(find.text('Full name'), findsOneWidget);
    expect(find.text('Confirm password'), findsOneWidget);
    expect(find.text('Continue as'), findsNothing);
    expect(find.text('Forgot password?'), findsNothing);
  });

  testWidgets('submitting empty login form shows validation errors',
      (tester) async {
    await tester.pumpWidget(_wrapScreen());

    final submitButton = find.byKey(const Key('submit-button'));
    await tester.ensureVisible(submitButton);
    await tester.tap(submitButton);
    await tester.pumpAndSettle();

    expect(find.text('Enter your email'), findsOneWidget);
    expect(find.text('Enter your password'), findsOneWidget);
  });

  testWidgets('submitting empty registration form shows validation errors',
      (tester) async {
    await tester.pumpWidget(_wrapScreen());

    final registerTab = find.byKey(const Key('tab-register'));
    await tester.ensureVisible(registerTab);
    await tester.tap(registerTab);
    await tester.pumpAndSettle();

    final submitButton = find.byKey(const Key('submit-button'));
    await tester.ensureVisible(submitButton);
    await tester.tap(submitButton);
    await tester.pumpAndSettle();

    expect(find.text('Enter your full name'), findsOneWidget);
    expect(find.text('Enter your email'), findsOneWidget);
    expect(find.text('Enter a password'), findsOneWidget);
    expect(find.text('Confirm your password'), findsOneWidget);
  });
}
