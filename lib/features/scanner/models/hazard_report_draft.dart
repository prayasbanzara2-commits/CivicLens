import 'package:cloud_firestore/cloud_firestore.dart';

import 'hazard_models.dart';

enum CaptureMediaType {
  photo,
  shortVideo,
  liveClip,
  uploadedVideo,
}

extension CaptureMediaTypeX on CaptureMediaType {
  String get label => switch (this) {
        CaptureMediaType.photo => 'Photo evidence',
        CaptureMediaType.shortVideo => 'Short video clip',
        CaptureMediaType.liveClip => 'Live scan clip',
        CaptureMediaType.uploadedVideo => 'Uploaded video frame',
      };

  String get firestoreKey => switch (this) {
        CaptureMediaType.photo => 'photo',
        CaptureMediaType.shortVideo => 'short_video',
        CaptureMediaType.liveClip => 'live_clip',
        CaptureMediaType.uploadedVideo => 'uploaded_video',
      };
}

enum CaptureMode {
  liveScan,
  externalUsb,
  uploadedVideo,
  snapMode,
}

extension CaptureModeX on CaptureMode {
  String get label => switch (this) {
        CaptureMode.liveScan => 'Live Scan',
        CaptureMode.externalUsb => 'USB/OTG Scan',
        CaptureMode.uploadedVideo => 'Dashcam Upload',
        CaptureMode.snapMode => 'Snap Mode',
      };

  String get firestoreKey => switch (this) {
        CaptureMode.liveScan => 'live_scan',
        CaptureMode.externalUsb => 'external_usb',
        CaptureMode.uploadedVideo => 'uploaded_video',
        CaptureMode.snapMode => 'snap_mode',
      };
}

class HazardReportDraft {
  const HazardReportDraft({
    required this.selectedHazardType,
    required this.mediaType,
    required this.captureMode,
    required this.capturedAt,
    this.mediaPath,
    this.clipDuration,
    this.suggestedHazardType,
    this.confidence,
    this.location,
  });

  final HazardType selectedHazardType;
  final CaptureMediaType mediaType;
  final CaptureMode captureMode;
  final DateTime capturedAt;
  final String? mediaPath;
  final Duration? clipDuration;
  final HazardType? suggestedHazardType;
  final double? confidence;
  final GeoTelemetry? location;

  int? get confidencePercent =>
      confidence != null ? (confidence! * 100).round().clamp(0, 100) : null;

  HazardReportDraft copyWith({
    HazardType? selectedHazardType,
    GeoTelemetry? location,
  }) {
    return HazardReportDraft(
      selectedHazardType: selectedHazardType ?? this.selectedHazardType,
      mediaType: mediaType,
      captureMode: captureMode,
      capturedAt: capturedAt,
      mediaPath: mediaPath,
      clipDuration: clipDuration,
      suggestedHazardType: suggestedHazardType,
      confidence: confidence,
      location: location ?? this.location,
    );
  }

  /// Serializes to the Firestore `hazard_reports` schema enforced by
  /// `firestore.rules` (`user_id == auth.uid`, `status == 'pending'`).
  Map<String, Object?> toFirestoreMap(String userId) {
    return {
      'user_id': userId,
      'status': 'pending',
      'hazard_type': selectedHazardType.firestoreKey,
      'hazard_label': selectedHazardType.label,
      'routed_to': selectedHazardType.routedAuthority,
      'capture_mode': captureMode.firestoreKey,
      'media_type': mediaType.firestoreKey,
      'media_path': mediaPath,
      'clip_duration_seconds': clipDuration?.inSeconds,
      'suggested_hazard_type': suggestedHazardType?.firestoreKey,
      'confidence': confidence,
      'latitude': location?.latitude,
      'longitude': location?.longitude,
      'accuracy_meters': location?.accuracyMeters,
      'captured_at': Timestamp.fromDate(capturedAt),
      'created_at': FieldValue.serverTimestamp(),
    };
  }
}
