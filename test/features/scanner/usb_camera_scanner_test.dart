import 'dart:async';
import 'dart:typed_data';

import 'package:civiclens/core/theme/app_theme.dart';
import 'package:civiclens/features/auth/models/app_user.dart';
import 'package:civiclens/features/home/presentation/scanner_home_screen.dart';
import 'package:civiclens/features/scanner/data/camera_session_adapter.dart';
import 'package:civiclens/features/scanner/data/hazard_detector.dart';
import 'package:civiclens/features/scanner/data/location_telemetry_service.dart';
import 'package:civiclens/features/scanner/data/scanner_permission_service.dart';
import 'package:civiclens/features/scanner/data/usb_camera_service.dart';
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

class _FakeSourceCameraHandle implements CameraSessionHandle {
  _FakeSourceCameraHandle({required this.source});

  final VideoSource source;
  final _disconnectController = StreamController<String>.broadcast();
  bool streaming = false;
  bool disposed = false;
  void Function(RawFrameSample frame)? _onFrame;

  @override
  String get sourceId => source.id;

  @override
  String get sourceName => source.name;

  @override
  bool get isInitialized => !disposed;

  @override
  bool get isDisposed => disposed;

  @override
  Stream<String> get onUnexpectedDisconnect => _disconnectController.stream;

  @override
  Widget buildPreview() => ColoredBox(
        key: Key('preview-${source.id}'),
        color: const Color(0xFF0E1729),
      );

  @override
  Future<void> startFrameStream(
    void Function(RawFrameSample frame) onFrame,
  ) async {
    streaming = true;
    _onFrame = onFrame;
  }

  void pushFrame(RawFrameSample frame) => _onFrame?.call(frame);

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

class _FakeSourceCameraFactory extends CameraSessionFactory {
  final List<_FakeSourceCameraHandle> handles = [];

  @override
  Future<CameraSessionHandle> openSource(VideoSource source) async {
    final handle = _FakeSourceCameraHandle(source: source);
    handles.add(handle);
    return handle;
  }
}

class _FakeVideoSourceService implements VideoSourceService {
  _FakeVideoSourceService(this._sources);

  List<VideoSource> _sources;
  final _events = StreamController<VideoSourceEvent>.broadcast();

  void unplug(VideoSource external) {
    _sources = _sources.where((s) => s.id != external.id).toList();
    _events.add(
      VideoSourceEvent(
        sources: _sources,
        disconnectedSource: external,
      ),
    );
  }

  @override
  Future<List<VideoSource>> listSources() async => _sources;

  @override
  Stream<VideoSourceEvent> watchSourceChanges() => _events.stream;
}

class _StubLocationService implements LocationTelemetryService {
  @override
  Future<GeoTelemetry?> getCurrentLocation() async => GeoTelemetry(
        latitude: 27.7172,
        longitude: 85.3240,
        accuracyMeters: 4,
        speedKmh: 28,
        timestamp: DateTime(2026, 11, 6, 10, 0),
      );

  @override
  Stream<GeoTelemetry> watchTelemetry() => const Stream.empty();
}

const _sampleCommuter = AppUser(
  uid: 'commuter-8',
  fullName: 'Aarav Shrestha',
  email: 'aarav@civiclens.np',
  role: UserRole.user,
  rewardPoints: 140,
  accountStatus: 'active',
);

const _usbCamera = VideoSource(
  id: 'usb-046d-085c-1',
  name: 'Logitech RoadCam C922',
  kind: VideoSourceKind.externalUsb,
  vendorId: 0x046d,
  productId: 0x085c,
);

void main() {
  testWidgets(
      'lists connected USB/OTG camera, runs same detector pipeline, and stops safely when unplugged',
      (tester) async {
    final sourceService = _FakeVideoSourceService([
      VideoSource.defaultPhone,
      _usbCamera,
    ]);
    final cameraFactory = _FakeSourceCameraFactory();
    final detector = EdgeHazardDetector();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(
          body: ScannerHomeScreen(
            profile: _sampleCommuter,
            permissionService: _GrantedPermissionService(),
            cameraFactory: cameraFactory,
            locationService: _StubLocationService(),
            detector: detector,
            videoSourceService: sourceService,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // External USB/OTG camera is detected and listed as a selectable video source.
    expect(find.text('USB Detected'), findsOneWidget);
    expect(find.text('Logitech RoadCam C922'), findsOneWidget);

    final usbTile = find.byKey(Key('video-source-${_usbCamera.id}'));
    await tester.ensureVisible(usbTile);
    await tester.tap(usbTile);
    await tester.pumpAndSettle();

    final startButton = find.byKey(const Key('start-scan-button'));
    await tester.ensureVisible(startButton);
    await tester.tap(startButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const Key('external-usb-hud-badge')), findsOneWidget);
    expect(cameraFactory.handles, hasLength(1));
    expect(cameraFactory.handles.single.sourceId, _usbCamera.id);

    // Push a high-contrast hazard frame from the USB feed through the shared detector.
    final bytes = Uint8List.fromList(
      List<int>.generate(1024, (i) => i.isEven ? 16 : 215),
    );
    cameraFactory.handles.single.pushFrame(
      RawFrameSample(
        width: 32,
        height: 32,
        bytes: bytes,
        timestamp: DateTime(2026, 11, 6, 10, 0, 5),
        sourceId: _usbCamera.id,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.textContaining('%'), findsOneWidget);

    // Unplug the USB/OTG camera mid-scan and verify safe stop + user notification.
    sourceService.unplug(_usbCamera);
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pumpAndSettle();

    expect(cameraFactory.handles.single.disposed, isTrue);
    expect(find.byKey(const Key('live-camera-preview')), findsNothing);
    expect(find.byKey(const Key('scanner-status-banner')), findsOneWidget);
    expect(
      find.textContaining('was unplugged. Scanning stopped safely.'),
      findsWidgets,
    );
  });
}
