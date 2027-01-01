import 'dart:typed_data';
import 'dart:ui';

enum HazardType {
  pothole,
  uncoveredManhole,
  damagedSignal,
  roadCrack,
  debris,
  waterlogging,
}

extension HazardTypeX on HazardType {
  String get label => switch (this) {
        HazardType.pothole => 'Pothole',
        HazardType.uncoveredManhole => 'Uncovered Manhole',
        HazardType.damagedSignal => 'Damaged Traffic Signal',
        HazardType.roadCrack => 'Road Crack',
        HazardType.debris => 'Road Debris',
        HazardType.waterlogging => 'Waterlogging',
      };

  String get shortLabel => switch (this) {
        HazardType.pothole => 'Pothole',
        HazardType.uncoveredManhole => 'Manhole',
        HazardType.damagedSignal => 'Signal',
        HazardType.roadCrack => 'Crack',
        HazardType.debris => 'Debris',
        HazardType.waterlogging => 'Waterlogging',
      };

  String get routedAuthority => switch (this) {
        HazardType.damagedSignal => 'Traffic Police',
        HazardType.debris || HazardType.waterlogging => 'Ward Sanitation Office',
        HazardType.pothole ||
        HazardType.uncoveredManhole ||
        HazardType.roadCrack =>
          'Ward Road Office',
      };

  String get firestoreKey => switch (this) {
        HazardType.pothole => 'pothole',
        HazardType.uncoveredManhole => 'uncovered_manhole',
        HazardType.damagedSignal => 'damaged_signal',
        HazardType.roadCrack => 'road_crack',
        HazardType.debris => 'debris',
        HazardType.waterlogging => 'waterlogging',
      };
}

class GeoTelemetry {
  const GeoTelemetry({
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    required this.speedKmh,
    required this.timestamp,
  });

  final double latitude;
  final double longitude;
  final double accuracyMeters;
  final double speedKmh;
  final DateTime timestamp;

  String get formattedCoordinates {
    final latDir = latitude >= 0 ? 'N' : 'S';
    final lonDir = longitude >= 0 ? 'E' : 'W';
    return '${latitude.abs().toStringAsFixed(4)}° $latDir, '
        '${longitude.abs().toStringAsFixed(4)}° $lonDir';
  }

  String get formattedAccuracy => '±${accuracyMeters.round()} M';
}

class HazardDetection {
  const HazardDetection({
    required this.id,
    required this.type,
    required this.confidence,
    required this.boundingBox,
    required this.detectedAt,
    this.location,
    this.sourceLabel,
  });

  final String id;
  final HazardType type;
  final double confidence;

  /// Normalized bounding box where coordinates are in `[0.0, 1.0]`.
  final Rect boundingBox;
  final DateTime detectedAt;
  final GeoTelemetry? location;
  final String? sourceLabel;

  int get confidencePercent => (confidence * 100).round().clamp(0, 100);

  String get badgeText => '${type.label} ($confidencePercent%)';
}

class RawFrameSample {
  const RawFrameSample({
    required this.width,
    required this.height,
    required this.bytes,
    required this.timestamp,
    required this.sourceId,
  });

  final int width;
  final int height;
  final Uint8List bytes;
  final DateTime timestamp;
  final String sourceId;
}

class DetectionFrameResult {
  const DetectionFrameResult({
    required this.detections,
    required this.fps,
    required this.processedAt,
  });

  final List<HazardDetection> detections;
  final double fps;
  final DateTime processedAt;
}
