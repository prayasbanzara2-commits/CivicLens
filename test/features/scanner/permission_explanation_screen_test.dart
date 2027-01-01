import 'package:civiclens/core/theme/app_theme.dart';
import 'package:civiclens/features/auth/models/app_user.dart';
import 'package:civiclens/features/home/presentation/scanner_home_screen.dart';
import 'package:civiclens/features/scanner/data/scanner_permission_service.dart';
import 'package:civiclens/features/scanner/presentation/permission_explanation_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakePermissionService implements ScannerPermissionService {
  _FakePermissionService({
    required this.currentSnapshot,
    required this.requestResult,
  });

  ScannerPermissionSnapshot currentSnapshot;
  ScannerPermissionSnapshot requestResult;
  int requestCallCount = 0;
  int openSettingsCallCount = 0;

  @override
  Future<ScannerPermissionSnapshot> checkPermissions() async => currentSnapshot;

  @override
  Future<ScannerPermissionSnapshot> requestCameraAndLocation() async {
    requestCallCount += 1;
    currentSnapshot = requestResult;
    return requestResult;
  }

  @override
  Future<bool> openSettings() async {
    openSettingsCallCount += 1;
    return true;
  }
}

const _sampleCommuter = AppUser(
  uid: 'commuter-1',
  fullName: 'Aarav Shrestha',
  email: 'aarav@civiclens.np',
  role: UserRole.user,
  rewardPoints: 120,
  accountStatus: 'active',
);

void main() {
  testWidgets(
      'shows explanation screen before triggering OS camera and location prompts',
      (tester) async {
    final service = _FakePermissionService(
      currentSnapshot: const ScannerPermissionSnapshot.initial(),
      requestResult: const ScannerPermissionSnapshot(
        camera: PermissionAccess.granted,
        location: PermissionAccess.granted,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: PermissionExplanationScreen(permissionService: service),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Before you start scanning'), findsOneWidget);
    expect(find.text('Camera access'), findsOneWidget);
    expect(find.text('Location (GPS) access'), findsOneWidget);
    expect(service.requestCallCount, 0);

    final grantButton = find.byKey(const Key('grant-permissions-button'));
    await tester.ensureVisible(grantButton);
    await tester.tap(grantButton);
    await tester.pumpAndSettle();

    expect(service.requestCallCount, 1);
  });

  testWidgets(
      'blocks scanning and links to app settings when a permission is denied',
      (tester) async {
    final service = _FakePermissionService(
      currentSnapshot: const ScannerPermissionSnapshot.initial(),
      requestResult: const ScannerPermissionSnapshot(
        camera: PermissionAccess.granted,
        location: PermissionAccess.denied,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: PermissionExplanationScreen(permissionService: service),
      ),
    );
    await tester.pumpAndSettle();

    final grantButton = find.byKey(const Key('grant-permissions-button'));
    await tester.ensureVisible(grantButton);
    await tester.tap(grantButton);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('permission-denial-card')), findsOneWidget);
    expect(find.textContaining('Location access is required'), findsOneWidget);

    final settingsButton = find.byKey(const Key('open-app-settings-button'));
    await tester.ensureVisible(settingsButton);
    await tester.tap(settingsButton);
    await tester.pumpAndSettle();

    expect(service.openSettingsCallCount, 1);
  });

  testWidgets(
      'scanner home opens explanation screen instead of scanning when permissions missing',
      (tester) async {
    final service = _FakePermissionService(
      currentSnapshot: const ScannerPermissionSnapshot.initial(),
      requestResult: const ScannerPermissionSnapshot(
        camera: PermissionAccess.granted,
        location: PermissionAccess.granted,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(
          body: ScannerHomeScreen(
            profile: _sampleCommuter,
            permissionService: service,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Review & Enable Permissions'), findsOneWidget);
    expect(service.requestCallCount, 0);

    await tester.tap(find.byKey(const Key('scanner-primary-button')));
    await tester.pumpAndSettle();

    // Explanation screen is shown first; OS prompt still has not fired yet.
    expect(find.text('Before you start scanning'), findsOneWidget);
    expect(service.requestCallCount, 0);

    final grantButton = find.byKey(const Key('grant-permissions-button'));
    await tester.ensureVisible(grantButton);
    await tester.tap(grantButton);
    await tester.pumpAndSettle();

    expect(service.requestCallCount, 1);
    expect(find.text('Start Scan'), findsOneWidget);
  });
}
