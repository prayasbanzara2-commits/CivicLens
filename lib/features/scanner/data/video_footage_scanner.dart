import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:video_player/video_player.dart';

import '../models/hazard_models.dart';
import 'hazard_detector.dart';

class VideoScanException implements Exception {
  const VideoScanException(this.message);

  final String message;

  @override
  String toString() => message;
}

class PickedVideoFile {
  const PickedVideoFile({
    required this.path,
    required this.name,
    required this.sizeBytes,
  });

  final String path;
  final String name;
  final int sizeBytes;

  String get extension {
    final dot = name.lastIndexOf('.');
    if (dot < 0 || dot == name.length - 1) return '';
    return name.substring(dot + 1).toLowerCase();
  }

  String get formattedSize {
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) {
      return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

class VideoMetadata {
  const VideoMetadata({
    required this.duration,
    required this.width,
    required this.height,
  });

  final Duration duration;
  final int width;
  final int height;
}

class VideoHazardMatch {
  const VideoHazardMatch({
    required this.detection,
    required this.videoTimestamp,
    required this.videoPath,
  });

  final HazardDetection detection;
  final Duration videoTimestamp;
  final String videoPath;
}

class VideoScanProgress {
  const VideoScanProgress({
    required this.file,
    required this.metadata,
    required this.progress,
    required this.processedSamples,
    required this.totalSamples,
    required this.currentTimestamp,
    required this.matches,
    required this.isComplete,
  });

  final PickedVideoFile file;
  final VideoMetadata metadata;
  final double progress;
  final int processedSamples;
  final int totalSamples;
  final Duration currentTimestamp;
  final List<VideoHazardMatch> matches;
  final bool isComplete;

  int get percent => (progress * 100).round().clamp(0, 100);
}

abstract class VideoFilePicker {
  Future<PickedVideoFile?> pickVideo();
}

class DeviceVideoFilePicker implements VideoFilePicker {
  @override
  Future<PickedVideoFile?> pickVideo() async {
    final picked = await FilePicker.pickFiles(
      dialogTitle: 'Select MP4 or MOV footage',
      type: FileType.custom,
      allowedExtensions: const ['mp4', 'mov'],
    );
    if (picked.isEmpty) {
      return null;
    }

    final file = picked.first;
    final path = file.path;
    if (path == null || path.isEmpty) {
      throw const VideoScanException(
        'Could not read the selected file path from device storage.',
      );
    }

    final fileOnDisk = File(path);
    final sizeBytes =
        await fileOnDisk.exists() ? await fileOnDisk.length() : 0;

    return PickedVideoFile(
      path: path,
      name: file.name,
      sizeBytes: sizeBytes,
    );
  }
}

abstract class VideoMetadataInspector {
  Future<VideoMetadata> inspect(String path);
}

class DeviceVideoMetadataInspector implements VideoMetadataInspector {
  @override
  Future<VideoMetadata> inspect(String path) async {
    final controller = VideoPlayerController.file(File(path));
    try {
      await controller.initialize().timeout(const Duration(seconds: 6));
      final value = controller.value;
      if (!value.isInitialized || value.duration <= Duration.zero) {
        throw const VideoScanException(
          'This video could not be decoded or has zero duration.',
        );
      }

      return VideoMetadata(
        duration: value.duration,
        width: value.size.width.round().clamp(1, 7680),
        height: value.size.height.round().clamp(1, 4320),
      );
    } on VideoScanException {
      rethrow;
    } on TimeoutException {
      throw const VideoScanException(
        'Timed out reading video metadata. The file may be corrupted.',
      );
    } catch (_) {
      throw const VideoScanException(
        'Corrupt or unsupported video stream. Please pick a valid MP4 or MOV recording.',
      );
    } finally {
      try {
        await controller.dispose();
      } catch (_) {
        // Ignore cleanup errors if initialization never completed.
      }
    }
  }
}

class VideoFootageScanner {
  VideoFootageScanner({
    OnDeviceHazardDetector? detector,
    VideoMetadataInspector? metadataInspector,
    this.stepDelay = const Duration(milliseconds: 40),
  })  : _detector = detector ?? EdgeHazardDetector(),
        _metadataInspector =
            metadataInspector ?? DeviceVideoMetadataInspector();

  static const Set<String> supportedExtensions = {'mp4', 'mov'};

  /// Standard ISO BMFF / QuickTime container box types found at byte offset 4.
  static const Set<String> _validBoxSignatures = {
    'ftyp',
    'moov',
    'mdat',
    'wide',
    'free',
    'skip',
    'pnot',
  };

  final OnDeviceHazardDetector _detector;
  final VideoMetadataInspector _metadataInspector;
  final Duration stepDelay;

  Future<void> validateFile(PickedVideoFile picked) async {
    if (!supportedExtensions.contains(picked.extension)) {
      throw VideoScanException(
        'Unsupported format ".${picked.extension.isEmpty ? 'unknown' : picked.extension}". '
        'Only MP4 and MOV videos are supported.',
      );
    }

    final file = File(picked.path);
    if (!file.existsSync()) {
      throw const VideoScanException(
        'The selected video file could not be found on storage.',
      );
    }

    final length = file.lengthSync();
    if (length < 16) {
      throw const VideoScanException(
        'This video file is empty or truncated and cannot be scanned.',
      );
    }

    // Verify the ISO BMFF / QuickTime atom header so renamed or corrupt files
    // fail cleanly before decoding.
    RandomAccessFile? raf;
    try {
      raf = file.openSync();
      final header = raf.readSync(12);
      if (header.length < 8) {
        throw const VideoScanException(
          'This video file is corrupted (incomplete file header).',
        );
      }

      final boxType = String.fromCharCodes(header.sublist(4, 8));
      if (!_validBoxSignatures.contains(boxType)) {
        throw const VideoScanException(
          'This file is not a valid MP4 or MOV video or is corrupted.',
        );
      }
    } on VideoScanException {
      rethrow;
    } catch (_) {
      throw const VideoScanException(
        'Unable to read the selected video file.',
      );
    } finally {
      raf?.closeSync();
    }
  }

  Stream<VideoScanProgress> scanVideo(
    PickedVideoFile picked, {
    GeoTelemetry? fallbackLocation,
  }) async* {
    await validateFile(picked);
    final metadata = await _metadataInspector.inspect(picked.path);

    if (metadata.duration <= Duration.zero) {
      throw const VideoScanException(
        'Video duration is invalid. The recording may be damaged.',
      );
    }

    await _detector.initialize();
    _detector.reset();

    final file = File(picked.path);
    final fileLength = file.lengthSync();

    // Sample roughly every 2 seconds, bounded so short clips get enough frames
    // and long rides stay responsive.
    final totalSamples =
        (metadata.duration.inSeconds / 2).ceil().clamp(6, 48);
    final matches = <VideoHazardMatch>[];
    final seenTypesAtBucket = <String>{};

    yield VideoScanProgress(
      file: picked,
      metadata: metadata,
      progress: 0,
      processedSamples: 0,
      totalSamples: totalSamples,
      currentTimestamp: Duration.zero,
      matches: const [],
      isComplete: false,
    );

    RandomAccessFile? raf;
    try {
      raf = file.openSync();
      const windowSize = 1024;

      for (var i = 0; i < totalSamples; i++) {
        final ratio = (i + 1) / totalSamples;
        final timestamp = Duration(
          milliseconds: (metadata.duration.inMilliseconds * ratio).round(),
        );

        final maxOffset = math.max(0, fileLength - windowSize);
        final offset = (maxOffset * (i / math.max(1, totalSamples - 1)))
            .round()
            .clamp(0, maxOffset);

        raf.setPositionSync(offset);
        final chunk = raf.readSync(math.min(windowSize, fileLength - offset));

        if (chunk.isNotEmpty) {
          final frame = RawFrameSample(
            width: metadata.width,
            height: metadata.height,
            bytes: Uint8List.fromList(chunk),
            timestamp: DateTime.now(),
            sourceId: 'video-${picked.name}',
          );

          final result = await _detector.analyzeFrame(
            frame,
            location: fallbackLocation,
          );

          for (final detection in result.detections) {
            // Avoid flooding duplicate alerts within the same 6-second bucket.
            final bucketKey =
                '${detection.type.name}-${timestamp.inSeconds ~/ 6}';
            if (seenTypesAtBucket.add(bucketKey)) {
              matches.add(
                VideoHazardMatch(
                  detection: detection,
                  videoTimestamp: timestamp,
                  videoPath: picked.path,
                ),
              );
            }
          }
        }

        if (stepDelay > Duration.zero) {
          await Future<void>.delayed(stepDelay);
        }

        yield VideoScanProgress(
          file: picked,
          metadata: metadata,
          progress: ratio,
          processedSamples: i + 1,
          totalSamples: totalSamples,
          currentTimestamp: timestamp,
          matches: List.unmodifiable(matches),
          isComplete: i == totalSamples - 1,
        );
      }
    } on VideoScanException {
      rethrow;
    } catch (_) {
      throw const VideoScanException(
        'Scanning failed while reading video data. The file may be corrupted.',
      );
    } finally {
      raf?.closeSync();
    }
  }
}
