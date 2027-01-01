import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';

import '../models/video_source.dart';

abstract class VideoSourceService {
  Future<List<VideoSource>> listSources();

  Stream<VideoSourceEvent> watchSourceChanges();
}

class DeviceVideoSourceService implements VideoSourceService {
  static const MethodChannel _methodChannel =
      MethodChannel('com.civiclens/usb_camera');
  static const EventChannel _eventChannel =
      EventChannel('com.civiclens/usb_camera_events');

  @override
  Future<List<VideoSource>> listSources() async {
    final phoneSources = <VideoSource>[];
    final externalFromCameraApi = <CameraDescription>[];

    try {
      final cameras = await availableCameras();
      for (final cam in cameras) {
        if (cam.lensDirection == CameraLensDirection.external) {
          externalFromCameraApi.add(cam);
        } else if (cam.lensDirection == CameraLensDirection.back) {
          phoneSources.insert(
            0,
            VideoSource(
              id: 'phone-${cam.name}',
              name: 'Phone Rear Camera',
              kind: VideoSourceKind.phoneBack,
              cameraDescription: cam,
            ),
          );
        }
      }
    } catch (_) {
      // Fall back to default phone source if camera listing is unavailable.
    }

    if (phoneSources.isEmpty) {
      phoneSources.add(VideoSource.defaultPhone);
    }

    final usbExternals = await _fetchNativeUsbCameras(externalFromCameraApi);
    if (usbExternals.isNotEmpty) {
      return [...phoneSources, ...usbExternals];
    }

    // If Android Camera2 reports an external camera without UsbManager metadata,
    // still list it as a selectable USB/OTG source.
    final fallbackExternals = [
      for (var i = 0; i < externalFromCameraApi.length; i++)
        VideoSource(
          id: 'ext-${externalFromCameraApi[i].name}',
          name: externalFromCameraApi.length == 1
              ? 'USB/OTG External Camera'
              : 'USB/OTG Camera ${i + 1}',
          kind: VideoSourceKind.externalUsb,
          cameraDescription: externalFromCameraApi[i],
        ),
    ];

    return [...phoneSources, ...fallbackExternals];
  }

  @override
  Stream<VideoSourceEvent> watchSourceChanges() {
    late final StreamController<VideoSourceEvent> controller;
    StreamSubscription<dynamic>? nativeSub;

    controller = StreamController<VideoSourceEvent>.broadcast(
      onListen: () {
        try {
          nativeSub = _eventChannel.receiveBroadcastStream().listen(
            (dynamic rawEvent) async {
              if (rawEvent is! Map) return;
              final type = rawEvent['type'] as String?;
              final rawDevice = rawEvent['device'];
              final changed = rawDevice is Map
                  ? _parseNativeDevice(rawDevice, null)
                  : null;
              final updatedSources = await listSources();

              if (!controller.isClosed) {
                controller.add(
                  VideoSourceEvent(
                    sources: updatedSources,
                    connectedSource: type == 'attached' ? changed : null,
                    disconnectedSource: type == 'detached' ? changed : null,
                  ),
                );
              }
            },
            onError: (_) {
              // Ignore platform channel unavailability on iOS/desktop/tests.
            },
          );
        } on MissingPluginException {
          // Non-Android platforms do not register the USB event channel.
        }
      },
      onCancel: () async {
        await nativeSub?.cancel();
        nativeSub = null;
      },
    );

    return controller.stream;
  }

  Future<List<VideoSource>> _fetchNativeUsbCameras(
    List<CameraDescription> externalCameras,
  ) async {
    try {
      final rawList = await _methodChannel.invokeListMethod<dynamic>(
        'listExternalCameras',
      );
      if (rawList == null || rawList.isEmpty) {
        return const [];
      }

      final result = <VideoSource>[];
      for (var i = 0; i < rawList.length; i++) {
        final item = rawList[i];
        if (item is Map) {
          final matchedCamera =
              i < externalCameras.length ? externalCameras[i] : null;
          result.add(_parseNativeDevice(item, matchedCamera));
        }
      }
      return result;
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  VideoSource _parseNativeDevice(
    Map<dynamic, dynamic> raw,
    CameraDescription? matchedDescription,
  ) {
    final id = (raw['id'] as String?) ?? 'usb-external';
    final name = (raw['name'] as String?)?.trim();
    return VideoSource(
      id: id,
      name: (name != null && name.isNotEmpty) ? name : 'USB/OTG Camera',
      kind: VideoSourceKind.externalUsb,
      cameraDescription: matchedDescription,
      vendorId: raw['vendorId'] as int?,
      productId: raw['productId'] as int?,
    );
  }
}
