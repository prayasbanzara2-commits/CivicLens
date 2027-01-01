import 'dart:io';
import 'dart:typed_data';

import 'package:civiclens/core/theme/app_theme.dart';
import 'package:civiclens/features/scanner/data/hazard_detector.dart';
import 'package:civiclens/features/scanner/data/location_telemetry_service.dart';
import 'package:civiclens/features/scanner/data/video_footage_scanner.dart';
import 'package:civiclens/features/scanner/models/hazard_models.dart';
import 'package:civiclens/features/scanner/presentation/video_upload_scan_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubFilePicker implements VideoFilePicker {
  _StubFilePicker(this.fileToReturn);

  PickedVideoFile? fileToReturn;

  @override
  Future<PickedVideoFile?> pickVideo() async => fileToReturn;
}

class _StubMetadataInspector implements VideoMetadataInspector {
  _StubMetadataInspector({this.errorToThrow});

  final Object? errorToThrow;

  @override
  Future<VideoMetadata> inspect(String path) async {
    if (errorToThrow != null) {
      throw errorToThrow!;
    }
    return const VideoMetadata(
      duration: Duration(seconds: 18),
      width: 1920,
      height: 1080,
    );
  }
}

class _StubLocationService implements LocationTelemetryService {
  @override
  Future<GeoTelemetry?> getCurrentLocation() async => GeoTelemetry(
        latitude: 27.7172,
        longitude: 85.3240,
        accuracyMeters: 4,
        speedKmh: 0,
        timestamp: DateTime(2026, 11, 6, 11, 0),
      );

  @override
  Stream<GeoTelemetry> watchTelemetry() => const Stream.empty();
}

PickedVideoFile _createSampleVideoFile(
  Directory dir, {
  required String name,
  required bool validHeader,
  bool highContrastPayload = true,
}) {
  final file = File('${dir.path}/$name');
  final bytes = BytesBuilder();
  if (validHeader) {
    // Minimal ISO BMFF ftyp box header (size=20, type='ftyp', brand='isom').
    bytes.add([0x00, 0x00, 0x00, 0x14, 0x66, 0x74, 0x79, 0x70]);
    bytes.add([0x69, 0x73, 0x6F, 0x6D, 0x00, 0x00, 0x02, 0x00]);
  } else {
    bytes.add('NOT_A_REAL_VIDEO_CONTAINER_PAYLOAD'.codeUnits);
  }

  final payload = Uint8List.fromList(
    List<int>.generate(
      4096,
      (i) => highContrastPayload ? (i.isEven ? 14 : 225) : 120,
    ),
  );
  bytes.add(payload);

  final data = bytes.toBytes();
  file.writeAsBytesSync(data, flush: true);
  return PickedVideoFile(path: file.path, name: name, sizeBytes: data.length);
}

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('civiclens_video_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('accepts MP4 and MOV videos and emits scanning progress to completion',
      () async {
    final mp4 = _createSampleVideoFile(
      tempDir,
      name: 'dashcam_trip.mp4',
      validHeader: true,
    );
    final mov = _createSampleVideoFile(
      tempDir,
      name: 'gopro_clip.mov',
      validHeader: true,
    );

    final scanner = VideoFootageScanner(
      detector: EdgeHazardDetector(),
      metadataInspector: _StubMetadataInspector(),
      stepDelay: Duration.zero,
    );

    final mp4Updates = await scanner.scanVideo(mp4).toList();
    expect(mp4Updates.first.progress, 0);
    expect(mp4Updates.last.isComplete, isTrue);
    expect(mp4Updates.last.percent, 100);
    expect(mp4Updates.last.matches, isNotEmpty);

    final movUpdates = await scanner.scanVideo(mov).toList();
    expect(movUpdates.last.isComplete, isTrue);
    expect(movUpdates.last.percent, 100);
  });

  test('rejects unsupported file extensions and corrupt video containers safely',
      () async {
    final unsupported = _createSampleVideoFile(
      tempDir,
      name: 'clip.avi',
      validHeader: true,
    );
    final corrupt = _createSampleVideoFile(
      tempDir,
      name: 'broken.mp4',
      validHeader: false,
    );

    final scanner = VideoFootageScanner(
      detector: EdgeHazardDetector(),
      metadataInspector: _StubMetadataInspector(),
      stepDelay: Duration.zero,
    );

    await expectLater(
      scanner.scanVideo(unsupported).toList(),
      throwsA(
        isA<VideoScanException>().having(
          (e) => e.message,
          'message',
          contains('Only MP4 and MOV videos are supported'),
        ),
      ),
    );

    await expectLater(
      scanner.scanVideo(corrupt).toList(),
      throwsA(
        isA<VideoScanException>().having(
          (e) => e.message,
          'message',
          contains('not a valid MP4 or MOV video'),
        ),
      ),
    );

    final validHeaderCorruptStream = _createSampleVideoFile(
      tempDir,
      name: 'damaged_stream.mp4',
      validHeader: true,
    );
    final failingInspectorScanner = VideoFootageScanner(
      detector: EdgeHazardDetector(),
      metadataInspector: _StubMetadataInspector(
        errorToThrow: const VideoScanException(
          'Corrupt or unsupported video stream.',
        ),
      ),
      stepDelay: Duration.zero,
    );
    await expectLater(
      failingInspectorScanner.scanVideo(validHeaderCorruptStream).toList(),
      throwsA(isA<VideoScanException>()),
    );
  });

  testWidgets('shows scan progress and results for a valid MP4 upload',
      (tester) async {
    final mp4 = _createSampleVideoFile(
      tempDir,
      name: 'balaju_commute.mp4',
      validHeader: true,
    );

    final scanner = VideoFootageScanner(
      detector: EdgeHazardDetector(),
      metadataInspector: _StubMetadataInspector(),
      stepDelay: Duration.zero,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: VideoUploadScanScreen(
          filePicker: _StubFilePicker(mp4),
          scanner: scanner,
          locationService: _StubLocationService(),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('pick-video-button')));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('video-scan-progress-bar')), findsOneWidget);
    expect(find.text('Scan complete'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);
    expect(find.text('balaju_commute.mp4'), findsOneWidget);
  });

  testWidgets('shows non-crashing error card for corrupt MP4 files',
      (tester) async {
    final corrupt = _createSampleVideoFile(
      tempDir,
      name: 'corrupt_dashcam.mp4',
      validHeader: false,
    );

    final scanner = VideoFootageScanner(
      detector: EdgeHazardDetector(),
      metadataInspector: _StubMetadataInspector(),
      stepDelay: Duration.zero,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: VideoUploadScanScreen(
          filePicker: _StubFilePicker(corrupt),
          scanner: scanner,
          locationService: _StubLocationService(),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('pick-video-button')));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('video-scan-error-card')), findsOneWidget);
    expect(find.text('Unable to scan video'), findsOneWidget);
    expect(
      find.textContaining('not a valid MP4 or MOV video'),
      findsOneWidget,
    );
  });
}
