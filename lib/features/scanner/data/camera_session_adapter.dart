import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../models/hazard_models.dart';
import '../models/video_source.dart';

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

  /// Emits when an active camera feed drops unexpectedly (for example, when an
  /// external USB/OTG camera is unplugged mid-scan).
  Stream<String> get onUnexpectedDisconnect;

  Widget buildPreview();

  Future<void> startFrameStream(void Function(RawFrameSample frame) onFrame);

  Future<void> stopFrameStream();

  Future<void> dispose();
}

abstract class CameraSessionFactory {
  Future<CameraSessionHandle> openSource(VideoSource source);

  Future<CameraSessionHandle> openPhoneCamera() =>
      openSource(VideoSource.defaultPhone);
}

class DeviceCameraSessionFactory implements CameraSessionFactory {
  @override
  Future<CameraSessionHandle> openPhoneCamera() =>
      openSource(VideoSource.defaultPhone);

  @override
  Future<CameraSessionHandle> openSource(VideoSource source) async {
    if (source.cameraDescription != null) {
      return openCameraDescription(
        source.cameraDescription!,
        sourceId: source.id,
        sourceName: source.name,
      );
    }

    final cameras = await availableCameras();
    if (cameras.isEmpty) {
      throw const CameraSessionException(
        'No camera was found on this device.',
      );
    }

    CameraDescription? resolved;
    if (source.isExternal) {
      for (final cam in cameras) {
        if (cam.lensDirection == CameraLensDirection.external) {
          resolved = cam;
          break;
        }
      }
      if (resolved == null) {
        throw CameraSessionException(
          '${source.name} is connected over USB, but Android has not exposed a UVC video stream for it yet. Reconnect the cable or check OTG permissions.',
        );
      }
    } else {
      resolved = cameras.firstWhere(
        (camera) => camera.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
    }

    return openCameraDescription(
      resolved,
      sourceId: source.id,
      sourceName: source.name,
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
  }) : _controller = controller {
    _controller.addListener(_handleControllerUpdate);
  }

  final CameraController _controller;
  final StreamController<String> _disconnectController =
      StreamController<String>.broadcast();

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
  Stream<String> get onUnexpectedDisconnect => _disconnectController.stream;

  void _handleControllerUpdate() {
    if (_isDisposed) return;
    final error = _controller.value.errorDescription;
    if (error != null && error.isNotEmpty && !_disconnectController.isClosed) {
      _disconnectController.add(error);
    }
  }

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
    _controller.removeListener(_handleControllerUpdate);
    await stopFrameStream();
    _isDisposed = true;
    await _disconnectController.close();
    await _controller.dispose();
  }
}
