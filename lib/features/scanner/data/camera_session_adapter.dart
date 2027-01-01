import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../models/hazard_models.dart';

class CameraSessionException implements Exception {
  const CameraSessionException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract class CameraSessionHandle {
  String get sourceId;

  String get sourceName;

  bool get isInitialized;

  bool get isDisposed;

  Widget buildPreview();

  Future<void> startFrameStream(void Function(RawFrameSample frame) onFrame);

  Future<void> stopFrameStream();

  Future<void> dispose();
}

abstract class CameraSessionFactory {
  Future<CameraSessionHandle> openPhoneCamera();
}

class DeviceCameraSessionFactory implements CameraSessionFactory {
  @override
  Future<CameraSessionHandle> openPhoneCamera() async {
    final cameras = await availableCameras();
    if (cameras.isEmpty) {
      throw const CameraSessionException(
        'No camera was found on this device.',
      );
    }

    final preferred = cameras.firstWhere(
      (camera) => camera.lensDirection == CameraLensDirection.back,
      orElse: () => cameras.first,
    );

    return openCameraDescription(
      preferred,
      sourceId: 'phone-${preferred.name}',
      sourceName: preferred.lensDirection == CameraLensDirection.front
          ? 'Phone Front Camera'
          : 'Phone Camera',
    );
  }

  Future<CameraSessionHandle> openCameraDescription(
    CameraDescription description, {
    required String sourceId,
    required String sourceName,
  }) async {
    final controller = CameraController(
      description,
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.yuv420,
    );

    try {
      await controller.initialize().timeout(
        const Duration(milliseconds: 2500),
      );
    } on TimeoutException {
      await controller.dispose();
      throw const CameraSessionException(
        'Camera took too long to start. Please try again.',
      );
    } on CameraException catch (e) {
      await controller.dispose();
      throw CameraSessionException(
        e.description ?? 'Could not open the camera.',
      );
    } catch (_) {
      await controller.dispose();
      throw const CameraSessionException(
        'Could not start the camera preview.',
      );
    }

    return _DeviceCameraSessionHandle(
      controller: controller,
      sourceId: sourceId,
      sourceName: sourceName,
    );
  }
}

class _DeviceCameraSessionHandle implements CameraSessionHandle {
  _DeviceCameraSessionHandle({
    required CameraController controller,
    required this.sourceId,
    required this.sourceName,
  }) : _controller = controller;

  final CameraController _controller;

  @override
  final String sourceId;

  @override
  final String sourceName;

  bool _isDisposed = false;
  bool _isProcessingFrame = false;
  DateTime _lastSentAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  bool get isInitialized => !_isDisposed && _controller.value.isInitialized;

  @override
  bool get isDisposed => _isDisposed;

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
  Future<void> startFrameStream(
    void Function(RawFrameSample frame) onFrame,
  ) async {
    if (!isInitialized || _controller.value.isStreamingImages) {
      return;
    }

    await _controller.startImageStream((CameraImage image) {
      if (_isDisposed || _isProcessingFrame) {
        return;
      }

      final now = DateTime.now();
      // Cap frame delivery to ~12-18 FPS to keep UI smooth and battery low.
      if (now.difference(_lastSentAt).inMilliseconds < 65) {
        return;
      }

      if (image.planes.isEmpty) {
        return;
      }

      _isProcessingFrame = true;
      _lastSentAt = now;
      try {
        onFrame(
          RawFrameSample(
            width: image.width,
            height: image.height,
            bytes: image.planes.first.bytes,
            timestamp: now,
            sourceId: sourceId,
          ),
        );
      } finally {
        _isProcessingFrame = false;
      }
    });
  }

  @override
  Future<void> stopFrameStream() async {
    if (_isDisposed || !_controller.value.isStreamingImages) {
      return;
    }
    try {
      await _controller.stopImageStream();
    } catch (_) {
      // Ignore if camera already stopped streaming natively.
    }
  }

  @override
  Future<void> dispose() async {
    if (_isDisposed) {
      return;
    }
    await stopFrameStream();
    _isDisposed = true;
    await _controller.dispose();
  }
}
