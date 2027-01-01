import 'package:camera/camera.dart';

enum VideoSourceKind {
  phoneBack,
  phoneFront,
  externalUsb,
}

class VideoSource {
  const VideoSource({
    required this.id,
    required this.name,
    required this.kind,
    this.cameraDescription,
    this.vendorId,
    this.productId,
  });

  static const VideoSource defaultPhone = VideoSource(
    id: 'phone-back-default',
    name: 'Phone Rear Camera',
    kind: VideoSourceKind.phoneBack,
  );

  final String id;
  final String name;
  final VideoSourceKind kind;
  final CameraDescription? cameraDescription;
  final int? vendorId;
  final int? productId;

  bool get isExternal => kind == VideoSourceKind.externalUsb;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is VideoSource &&
            id == other.id &&
            name == other.name &&
            kind == other.kind;
  }

  @override
  int get hashCode => Object.hash(id, name, kind);
}

class VideoSourceEvent {
  const VideoSourceEvent({
    required this.sources,
    this.connectedSource,
    this.disconnectedSource,
  });

  final List<VideoSource> sources;
  final VideoSource? connectedSource;
  final VideoSource? disconnectedSource;
}
