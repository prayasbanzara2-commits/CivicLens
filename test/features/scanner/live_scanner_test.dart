import 'dart:async';
import 'dart:typed_data';

import 'package:civiclens/core/theme/app_theme.dart';
import 'package:civiclens/features/auth/models/app_user.dart';
import 'package:civiclens/features/home/presentation/scanner_home_screen.dart';
import 'package:civiclens/features/scanner/data/camera_session_adapter.dart';
import 'package:civiclens/features/scanner/data/hazard_detector.dart';
import 'package:civiclens/features/scanner/data/location_telemetry_service.dart';
import 'package:civiclens/features/scanner/data/scanner_permission_service.dart';
import 'package:civiclens/features/scanner/models/hazard_models.dart';
import 'package:civiclens/features/scanner/models/video_source.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _GrantedPermissionService implements ScannerPermissionService {
  @override
  Future<ScannerPermissionSnapshot> checkPermissions() async =>
      const ScannerPermissionSnapshot(
        camera: PermissionAccess.granted,
        location: PermissionAccess.granted,
      );

  @override
  Future<ScannerPermissionSnapshot> requestCameraAndLocation() =>
      checkPermissions();

  @override
  Future<bool> openSettings() async => true;
}

class _FakeCameraHandle implements CameraSessionHandle {
  final _disconnectController = StreamController<String>.broadcast();
  bool streaming = false;
  bool disposed = false;
  void Function(RawFrameSample frame)? _onFrame;

  @override
  String get sourceId => 'phone-back';

  @override
  String get sourceName => 'Phone Camera';

  @override
  bool get isInitialized => !disposed;

  @override
  bool get isDisposed => disposed;

  @override
  Stream<String> get onUnexpectedDisconnect => _disconnectController.stream;

  @override
  Widget buildPreview() => const ColoredBox(
        key: Key('fake-camera-surface'),
        color: Color(0xFF101828),
      );

  @override
  Future<void> startFrameStream(
    void Function(RawFrameSample frame) onFrame,
  ) async {
    streaming = true;
    _onFrame = onFrame;
  }

  void pushFrame(RawFrameSample frame) {
    _onFrame?.call(frame);
  }

  @override
  Future<void> stopFrameStream() async {
    streaming = false;
    _onFrame = null;
  }

  @override
  Future<void> dispose() async {
    await stopFrameStream();
    disposed = true;
    await _disconnectController.close();
  }
}

class _FakeCameraFactory extends CameraSessionFactory {
  final List<_FakeCameraHandle> createdHandles = [];

  @override
  Future<CameraSessionHandle> openSource(VideoSource source) async {
    final handle = _FakeCameraHandle();
    createdHandles.add(handle);
    return handle;
  }
}

class _FakeLocationService implements LocationTelemetryService {
  final _controller = StreamController<GeoTelemetry>.broadcast();

  void emit(GeoTelemetry telemetry) => _controller.add(telemetry);

  @override
  Future<GeoTelemetry?> getCurrentLocation() async => GeoTelemetry(
        latitude: 27.7172,
        longitude: 85.3240,
        accuracyMeters: 3,
        speedKmh: 24,
        timestamp: DateTime(2026, 11, 6, 9, 41),
      );

  @override
  Stream<GeoTelemetry> watchTelemetry() => _controller.stream;
}

const _sampleCommuter = AppUser(
  uid: 'commuter-7',
  fullName: 'Aarav Shrestha',
  email: 'aarav@civiclens.np',
  role: UserRole.user,
  rewardPoints: 120,
  accountStatus: 'active',
);

RawFrameSample _highContrastRoadFrame() {
  // Alternating dark and bright pixels simulate a rough pothole depression.
  final bytes = Uint8List.fromList(
    List<int>.generate(1024, (i) => i.isEven ? 18 : 210),
  );
  return RawFrameSample(
    width: 32,
    height: 32,
    bytes: bytes,
    timestamp: DateTime(2026, 11, 6, 9, 41, 10),
    sourceId: 'phone-back',
  );
}

void main() {
  testWidgets('Start Scan button is at least 56 dp tall', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(
          body: ScannerHomeScreen(
            profile: _sampleCommuter,
            permissionService: _GrantedPermissionService(),
            cameraFactory: _FakeCameraFactory(),
            locationService: _FakeLocationService(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final startButton = find.byKey(const Key('start-scan-button'));
    expect(startButton, findsOneWidget);
    expect(tester.getSize(startButton).height, greaterThanOrEqualTo(56));
  });

  testWidgets(
      'tapping Start Scan opens preview and starts detection within 3s, Stop releases camera',
      (tester) async {
    final cameraFactory = _FakeCameraFactory();
    final locationService = _FakeLocationService();
    final detector = EdgeHazardDetector();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(
          body: ScannerHomeScreen(
            profile: _sampleCommuter,
            permissionService: _GrantedPermissionService(),
            cameraFactory: cameraFactory,
            locationService: locationService,
            detector: detector,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final watch = Stopwatch()..start();
    await tester.tap(find.byKey(const Key('start-scan-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    watch.stop();

    expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
    expect(find.byKey(const Key('live-camera-preview')), findsOneWidget);
    expect(find.byKey(const Key('detector-status-pill')), findsOneWidget);
    expect(find.textContaining('YOLOv8 Active'), findsOneWidget);
    expect(cameraFactory.createdHandles, hasLength(1));
    expect(cameraFactory.createdHandles.single.streaming, isTrue);

    // Push a road hazard frame and verify bounding-box badge appears.
    cameraFactory.createdHandles.single.pushFrame(_highContrastRoadFrame());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.textContaining('%'), findsOneWidget);

    // Tap Stop Scan and confirm camera hardware is released.
    final stopButton = find.byKey(const Key('stop-scan-button'));
    expect(stopButton, findsOneWidget);
    await tester.tap(stopButton);
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pump();

    expect(cameraFactory.createdHandles.single.disposed, isTrue);
    expect(find.byKey(const Key('live-camera-preview')), findsNothing);
    expect(find.byKey(const Key('start-scan-button')), findsOneWidget);
  });

  test('EdgeHazardDetector flags high-contrast road hazard and ignores flat road',
      () async {
    final detector = EdgeHazardDetector();
    await detector.initialize();

    final flatFrame = RawFrameSample(
      width: 32,
      height: 32,
      bytes: Uint8List.fromList(List<int>.filled(1024, 128)),
      timestamp: DateTime(2026, 11, 6, 9, 41, 1),
      sourceId: 'phone-back',
    );
    final flatResult = await detector.analyzeFrame(flatFrame);
    expect(flatResult.detections, isEmpty);

    final hazardResult = await detector.analyzeFrame(_highContrastRoadFrame());
    expect(hazardResult.detections, isNotEmpty);
    expect(hazardResult.detections.first.confidence, greaterThanOrEqualTo(0.75));
  });
}
