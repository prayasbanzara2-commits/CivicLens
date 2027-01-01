import 'dart:math' as math;
import 'dart:ui';

import '../models/hazard_models.dart';

abstract class OnDeviceHazardDetector {
  bool get isReady;

  double get currentFps;

  Future<void> initialize();

  Future<DetectionFrameResult> analyzeFrame(
    RawFrameSample frame, {
    GeoTelemetry? location,
  });

  void reset();

  void dispose();
}

/// Lightweight on-device road-surface detector designed around the same
/// frame contract as a TFLite YOLOv8-Nano interpreter so the model backend
/// can be swapped without touching scanner controllers or UI.
class EdgeHazardDetector implements OnDeviceHazardDetector {
  EdgeHazardDetector({
    this.confidenceThreshold = 0.75,
  });

  final double confidenceThreshold;

  bool _isReady = false;
  double _currentFps = 0;
  DateTime? _lastFrameAt;
  int _detectionCounter = 0;

  @override
  bool get isReady => _isReady;

  @override
  double get currentFps => _currentFps;

  @override
  Future<void> initialize() async {
    _isReady = true;
  }

  @override
  Future<DetectionFrameResult> analyzeFrame(
    RawFrameSample frame, {
    GeoTelemetry? location,
  }) async {
    if (!_isReady) {
      await initialize();
    }

    final now = frame.timestamp;
    if (_lastFrameAt != null) {
      final elapsedMs = now.difference(_lastFrameAt!).inMilliseconds;
      if (elapsedMs > 0) {
        final instantFps = (1000 / elapsedMs).clamp(1.0, 60.0);
        _currentFps = _currentFps == 0
            ? instantFps
            : (_currentFps * 0.7) + (instantFps * 0.3);
      }
    } else {
      _currentFps = 18.0;
    }
    _lastFrameAt = now;

    final detections = _inspectRoadRegion(frame, location);
    return DetectionFrameResult(
      detections: detections,
      fps: _currentFps,
      processedAt: now,
    );
  }

  List<HazardDetection> _inspectRoadRegion(
    RawFrameSample frame,
    GeoTelemetry? location,
  ) {
    final bytes = frame.bytes;
    if (bytes.length < 32) {
      return const [];
    }

    // Sample the lower-center band where the road surface normally sits.
    // Force an odd stride so periodic textures never alias to a single phase.
    final start = (bytes.length * 0.35).floor();
    final end = (bytes.length * 0.85).floor();
    final rawStride = math.max(1, ((end - start) / 256).floor());
    final stride = rawStride.isEven ? rawStride + 1 : rawStride;

    var sum = 0.0;
    var count = 0;
    var darkPixels = 0;
    var brightTransitions = 0;
    int? previous;

    for (var i = start; i < end; i += stride) {
      final value = bytes[i];
      sum += value;
      count += 1;
      if (value < 55) {
        darkPixels += 1;
      }
      if (previous != null && (value - previous).abs() > 48) {
        brightTransitions += 1;
      }
      previous = value;
    }

    if (count == 0) {
      return const [];
    }

    final mean = sum / count;
    var varianceSum = 0.0;
    for (var i = start; i < end; i += stride) {
      final diff = bytes[i] - mean;
      varianceSum += diff * diff;
    }
    final stdDev = math.sqrt(varianceSum / count);
    final darkRatio = darkPixels / count;
    final edgeRatio = brightTransitions / count;

    // Combine texture variance, edge transitions, and dark depression ratio.
    final rawScore =
        (stdDev / 90.0) * 0.55 + (edgeRatio * 1.4) * 0.3 + darkRatio * 0.35;
    final confidence = rawScore.clamp(0.0, 0.98);

    if (confidence < confidenceThreshold) {
      return const [];
    }

    final hazardType = _classifySignature(
      darkRatio: darkRatio,
      edgeRatio: edgeRatio,
      meanLuma: mean,
    );

    _detectionCounter += 1;
    return [
      HazardDetection(
        id: 'det-${nowMillis(frame.timestamp)}-$_detectionCounter',
        type: hazardType,
        confidence: confidence,
        boundingBox: const Rect.fromLTWH(0.28, 0.48, 0.46, 0.22),
        detectedAt: frame.timestamp,
        location: location,
        sourceLabel: frame.sourceId,
      ),
    ];
  }

  HazardType _classifySignature({
    required double darkRatio,
    required double edgeRatio,
    required double meanLuma,
  }) {
    if (darkRatio > 0.42 && meanLuma < 85) {
      return HazardType.uncoveredManhole;
    }
    if (edgeRatio > 0.35 && meanLuma > 130) {
      return HazardType.roadCrack;
    }
    return HazardType.pothole;
  }

  int nowMillis(DateTime dt) => dt.millisecondsSinceEpoch;

  @override
  void reset() {
    _lastFrameAt = null;
    _currentFps = 0;
  }

  @override
  void dispose() {
    _isReady = false;
    reset();
  }
}
