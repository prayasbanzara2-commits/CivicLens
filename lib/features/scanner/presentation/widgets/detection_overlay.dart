import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../models/hazard_models.dart';

/// Draws amber detection boxes and confidence badges over the camera preview.
class DetectionOverlay extends StatelessWidget {
  const DetectionOverlay({
    super.key,
    required this.detections,
  });

  final List<HazardDetection> detections;

  @override
  Widget build(BuildContext context) {
    if (detections.isEmpty) {
      return const SizedBox.shrink();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;

        return Stack(
          children: [
            for (final detection in detections)
              _DetectionBox(
                detection: detection,
                canvasWidth: width,
                canvasHeight: height,
              ),
          ],
        );
      },
    );
  }
}

class _DetectionBox extends StatelessWidget {
  const _DetectionBox({
    required this.detection,
    required this.canvasWidth,
    required this.canvasHeight,
  });

  final HazardDetection detection;
  final double canvasWidth;
  final double canvasHeight;

  @override
  Widget build(BuildContext context) {
    final rect = detection.boundingBox;
    final left = (rect.left * canvasWidth).clamp(8.0, canvasWidth - 40.0);
    final top = (rect.top * canvasHeight).clamp(32.0, canvasHeight - 40.0);
    final boxWidth =
        (rect.width * canvasWidth).clamp(64.0, canvasWidth - left - 8.0);
    final boxHeight =
        (rect.height * canvasHeight).clamp(48.0, canvasHeight - top - 8.0);

    return Positioned(
      left: left,
      top: top - 28,
      width: boxWidth,
      height: boxHeight + 28,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.primary,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              detection.badgeText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.onPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: AppColors.primary, width: 1.8),
              ),
              child: const Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                  ),
                  child: SizedBox(width: 8, height: 8),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
