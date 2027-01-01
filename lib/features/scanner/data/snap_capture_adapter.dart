import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../models/hazard_report_draft.dart';

class SnapCaptureException implements Exception {
  const SnapCaptureException(this.message);

  final String message;

  @override
  String toString() => message;
}

class CapturedMedia {
  const CapturedMedia({
    required this.path,
    required this.mediaType,
    required this.capturedAt,
    this.duration,
    this.analysisBytes,
  });

  final String path;
  final CaptureMediaType mediaType;
  final DateTime capturedAt;
  final Duration? duration;
  final Uint8List? analysisBytes;
}

abstract class SnapCaptureHandle {
  bool get isInitialized;

  bool get isRecordingVideo;

  Widget buildPreview();

  Future<CapturedMedia> capturePhoto();

  Future<void> startShortVideo();

  Future<CapturedMedia> stopShortVideo(Duration recordedDuration);

  Future<void> dispose();
}

abstract class SnapCaptureFactory {
  Future<SnapCaptureHandle> openSnapCamera();
}

class DeviceSnapCaptureFactory implements SnapCaptureFactory {
  @override
  Future<SnapCaptureHandle> openSnapCamera() async {
    final cameras = await availableCameras();
    if (cameras.isEmpty) {
      throw const SnapCaptureException('No camera available for Snap Mode.');
    }

    final preferred = cameras.firstWhere(
      (camera) => camera.lensDirection == CameraLensDirection.back,
      orElse: () => cameras.first,
    );

    final controller = CameraController(
      preferred,
      ResolutionPreset.high,
      enableAudio: false,
    );

    try {
      await controller.initialize();
    } on CameraException catch (e) {
      await controller.dispose();
      throw SnapCaptureException(
        e.description ?? 'Could not initialize camera for Snap Mode.',
      );
    } catch (_) {
      await controller.dispose();
      throw const SnapCaptureException(
        'Could not start Snap Mode camera.',
      );
    }

    return _DeviceSnapCaptureHandle(controller);
  }
}

class _DeviceSnapCaptureHandle implements SnapCaptureHandle {
  _DeviceSnapCaptureHandle(this._controller);

  final CameraController _controller;
  bool _isDisposed = false;

  @override
  bool get isInitialized => !_isDisposed && _controller.value.isInitialized;

  @override
  bool get isRecordingVideo =>
      isInitialized && _controller.value.isRecordingVideo;

  @override
  Widget buildPreview() {
    if (!isInitialized) {
      return const ColoredBox(color: Colors.black);
    }
    return FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: _controller.value.previewSize?.height ?? 720,
        height: _controller.value.previewSize?.width ?? 1280,
        child: CameraPreview(_controller),
      ),
    );
  }

  @override
  Future<CapturedMedia> capturePhoto() async {
    if (!isInitialized) {
      throw const SnapCaptureException('Camera is not ready yet.');
    }
    try {
      final file = await _controller.takePicture();
      final sample = _readAnalysisSample(file.path);
      return CapturedMedia(
        path: file.path,
        mediaType: CaptureMediaType.photo,
        capturedAt: DateTime.now(),
        analysisBytes: sample,
      );
    } on CameraException catch (e) {
      throw SnapCaptureException(
        e.description ?? 'Could not capture photo.',
      );
    }
  }

  @override
  Future<void> startShortVideo() async {
    if (!isInitialized || isRecordingVideo) return;
    try {
      await _controller.startVideoRecording();
    } on CameraException catch (e) {
      throw SnapCaptureException(
        e.description ?? 'Could not start recording video.',
      );
    }
  }

  @override
  Future<CapturedMedia> stopShortVideo(Duration recordedDuration) async {
    if (!isInitialized || !isRecordingVideo) {
      throw const SnapCaptureException('No active recording to stop.');
    }
    try {
      final file = await _controller.stopVideoRecording();
      final sample = _readAnalysisSample(file.path);
      return CapturedMedia(
        path: file.path,
        mediaType: CaptureMediaType.shortVideo,
        capturedAt: DateTime.now(),
        duration: recordedDuration,
        analysisBytes: sample,
      );
    } on CameraException catch (e) {
      throw SnapCaptureException(
        e.description ?? 'Could not save the recorded clip.',
      );
    }
  }

  Uint8List? _readAnalysisSample(String path) {
    try {
      final file = File(path);
      if (!file.existsSync()) return null;
      final length = file.lengthSync();
      if (length == 0) return null;
      final raf = file.openSync();
      try {
        final offset = (length * 0.25).floor();
        raf.setPositionSync(offset);
        return Uint8List.fromList(
          raf.readSync(math.min(2048, length - offset)),
        );
      } finally {
        raf.closeSync();
      }
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    await _controller.dispose();
  }
}
