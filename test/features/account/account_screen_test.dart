import 'package:civiclens/core/theme/app_theme.dart';
import 'package:civiclens/features/account/presentation/account_screen.dart';
import 'package:civiclens/features/auth/models/app_user.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _sampleUser = AppUser(
  uid: 'user-1',
  fullName: 'Aarav Shrestha',
  email: 'aarav@civiclens.np',
  role: UserRole.user,
  rewardPoints: 85,
  accountStatus: 'active',
);

Widget _wrapScreen() {
  return MaterialApp(
    theme: AppTheme.dark,
    home: const Scaffold(
      body: AccountScreen(profile: _sampleUser),
    ),
  );
}

void main() {
  testWidgets('shows profile details and points', (tester) async {
    await tester.pumpWidget(_wrapScreen());

    expect(find.text('Aarav Shrestha'), findsOneWidget);
    expect(find.text('aarav@civiclens.np'), findsOneWidget);
    expect(find.text('85 pts'), findsOneWidget);
    expect(find.text('Edit full name'), findsOneWidget);
    expect(find.text('Log out'), findsOneWidget);
    expect(find.text('Delete account'), findsOneWidget);
  });

  testWidgets('delete account opens confirmation dialog with password field',
      (tester) async {
    await tester.pumpWidget(_wrapScreen());

    final deleteButton = find.byKey(const Key('delete-account-button'));
    await tester.ensureVisible(deleteButton);
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();

    expect(find.text('Delete account?'), findsOneWidget);
    expect(find.byKey(const Key('delete-password-field')), findsOneWidget);
    expect(find.byKey(const Key('confirm-delete-button')), findsOneWidget);
  });
}
