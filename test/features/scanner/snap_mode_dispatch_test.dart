import 'dart:typed_data';

import 'package:civiclens/core/theme/app_theme.dart';
import 'package:civiclens/features/scanner/data/hazard_detector.dart';
import 'package:civiclens/features/scanner/data/hazard_report_repository.dart';
import 'package:civiclens/features/scanner/data/location_telemetry_service.dart';
import 'package:civiclens/features/scanner/data/snap_capture_adapter.dart';
import 'package:civiclens/features/scanner/models/hazard_models.dart';
import 'package:civiclens/features/scanner/models/hazard_report_draft.dart';
import 'package:civiclens/features/scanner/presentation/snap_mode_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeSnapCaptureHandle implements SnapCaptureHandle {
  bool _recording = false;
  bool disposed = false;

  @override
  bool get isInitialized => !disposed;

  @override
  bool get isRecordingVideo => _recording;

  @override
  Widget buildPreview() => const ColoredBox(
        key: Key('fake-snap-preview'),
        color: Color(0xFF101828),
      );

  @override
  Future<CapturedMedia> capturePhoto() async {
    return CapturedMedia(
      path: '/tmp/snap_photo.jpg',
      mediaType: CaptureMediaType.photo,
      capturedAt: DateTime(2026, 11, 6, 12, 30),
      analysisBytes: Uint8List.fromList(
        List<int>.generate(1024, (i) => i.isEven ? 15 : 220),
      ),
    );
  }

  @override
  Future<void> startShortVideo() async {
    _recording = true;
  }

  @override
  Future<CapturedMedia> stopShortVideo(Duration recordedDuration) async {
    _recording = false;
    return CapturedMedia(
      path: '/tmp/snap_clip.mp4',
      mediaType: CaptureMediaType.shortVideo,
      capturedAt: DateTime(2026, 11, 6, 12, 35),
      duration: recordedDuration,
      analysisBytes: Uint8List.fromList(
        List<int>.generate(1024, (i) => i.isEven ? 14 : 218),
      ),
    );
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

class _FakeSnapCaptureFactory implements SnapCaptureFactory {
  final List<_FakeSnapCaptureHandle> handles = [];

  @override
  Future<SnapCaptureHandle> openSnapCamera() async {
    final handle = _FakeSnapCaptureHandle();
    handles.add(handle);
    return handle;
  }
}

class _FakeLocationService implements LocationTelemetryService {
  @override
  Future<GeoTelemetry?> getCurrentLocation() async => GeoTelemetry(
        latitude: 27.7172,
        longitude: 85.3240,
        accuracyMeters: 4,
        speedKmh: 0,
        timestamp: DateTime(2026, 11, 6, 12, 30),
      );

  @override
  Stream<GeoTelemetry> watchTelemetry() => const Stream.empty();
}

class _RecordingHazardReportRepository implements HazardReportRepository {
  final List<(String userId, HazardReportDraft draft)> submitted = [];

  @override
  Future<String> submitReport({
    required String userId,
    required HazardReportDraft draft,
  }) async {
    submitted.add((userId, draft));
    return 'report-${submitted.length}';
  }
}

void main() {
  testWidgets(
      'Snap Mode captures photo, suggests hazard, lets pedestrian pick type, attaches GPS, and dispatches via shared review flow',
      (tester) async {
    final factory = _FakeSnapCaptureFactory();
    final repo = _RecordingHazardReportRepository();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: SnapModeScreen(
          userId: 'pedestrian-1',
          snapCaptureFactory: factory,
          locationService: _FakeLocationService(),
          detector: EdgeHazardDetector(),
          reportRepository: repo,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('snap-camera-preview')), findsOneWidget);
    expect(find.text('GPS attached'), findsOneWidget);

    await tester.tap(find.byKey(const Key('snap-capture-button')));
    await tester.pumpAndSettle();

    // Photo summary, AI suggestion banner, and attached GPS coordinates appear.
    expect(find.byKey(const Key('snap-capture-summary')), findsOneWidget);
    expect(find.byKey(const Key('snap-ai-suggestion-banner')), findsOneWidget);
    expect(find.textContaining('27.7172° N, 85.3240° E'), findsOneWidget);

    // Pedestrian can choose a different hazard type manually.
    final signalChip = find.byKey(const Key('snap-hazard-damaged_signal'));
    await tester.ensureVisible(signalChip);
    await tester.tap(signalChip);
    await tester.pumpAndSettle();

    // Proceed into the shared Review & Dispatch flow.
    final reviewButton =
        find.byKey(const Key('snap-review-dispatch-button'));
    await tester.ensureVisible(reviewButton);
    await tester.tap(reviewButton);
    await tester.pumpAndSettle();

    expect(find.text('Review auto-dispatch'), findsOneWidget);
    expect(find.text('Routed to: Traffic Police'), findsOneWidget);
    expect(find.text('+10 Civic Points on Verification'), findsOneWidget);

    final dispatchButton = find.byKey(const Key('dispatch-report-button'));
    await tester.ensureVisible(dispatchButton);
    await tester.tap(dispatchButton);
    await tester.pumpAndSettle();

    expect(repo.submitted, hasLength(1));
    final (uid, draft) = repo.submitted.single;
    expect(uid, 'pedestrian-1');
    expect(draft.captureMode, CaptureMode.snapMode);
    expect(draft.mediaType, CaptureMediaType.photo);
    expect(draft.selectedHazardType, HazardType.damagedSignal);
    expect(draft.location, isNotNull);
    expect(draft.location!.latitude, closeTo(27.7172, 0.0001));
  });

  testWidgets('Snap Mode records short video clip and dispatches through review flow',
      (tester) async {
    final factory = _FakeSnapCaptureFactory();
    final repo = _RecordingHazardReportRepository();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: SnapModeScreen(
          userId: 'pedestrian-2',
          snapCaptureFactory: factory,
          locationService: _FakeLocationService(),
          detector: EdgeHazardDetector(),
          reportRepository: repo,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Switch to Short Video mode, start recording, advance 3 seconds, and stop.
    await tester.tap(find.byKey(const Key('snap-mode-video-tab')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('snap-capture-button')));
    await tester.pump();
    expect(find.byKey(const Key('snap-recording-badge')), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    await tester.tap(find.byKey(const Key('snap-capture-button')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Short video captured'), findsOneWidget);

    final reviewButton =
        find.byKey(const Key('snap-review-dispatch-button'));
    await tester.ensureVisible(reviewButton);
    await tester.tap(reviewButton);
    await tester.pumpAndSettle();

    final dispatchButton = find.byKey(const Key('dispatch-report-button'));
    await tester.ensureVisible(dispatchButton);
    await tester.tap(dispatchButton);
    await tester.pumpAndSettle();

    expect(repo.submitted, hasLength(1));
    final (_, draft) = repo.submitted.single;
    expect(draft.captureMode, CaptureMode.snapMode);
    expect(draft.mediaType, CaptureMediaType.shortVideo);
    expect(draft.clipDuration, const Duration(seconds: 3));
    expect(draft.location, isNotNull);
  });

  test('HazardReportDraft serializes Firestore fields required by security rules',
      () {
    final draft = HazardReportDraft(
      selectedHazardType: HazardType.uncoveredManhole,
      suggestedHazardType: HazardType.uncoveredManhole,
      confidence: 0.94,
      mediaType: CaptureMediaType.photo,
      captureMode: CaptureMode.snapMode,
      capturedAt: DateTime(2026, 11, 6, 12, 40),
      mediaPath: '/tmp/manhole.jpg',
      location: GeoTelemetry(
        latitude: 27.7172,
        longitude: 85.3240,
        accuracyMeters: 3,
        speedKmh: 0,
        timestamp: DateTime(2026, 11, 6, 12, 40),
      ),
    );

    final map = draft.toFirestoreMap('user-42');
    expect(map['user_id'], 'user-42');
    expect(map['status'], 'pending');
    expect(map['hazard_type'], 'uncovered_manhole');
    expect(map['routed_to'], 'Ward Road Office');
    expect(map['capture_mode'], 'snap_mode');
    expect(map['media_type'], 'photo');
    expect(map['latitude'], 27.7172);
    expect(map['longitude'], 85.3240);
  });
}
