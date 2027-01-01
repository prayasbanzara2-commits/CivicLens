import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../data/location_telemetry_service.dart';
import '../data/video_footage_scanner.dart';
import '../models/hazard_models.dart';

class VideoUploadScanScreen extends StatefulWidget {
  const VideoUploadScanScreen({
    super.key,
    this.filePicker,
    this.scanner,
    this.locationService,
    this.onReviewMatch,
  });

  final VideoFilePicker? filePicker;
  final VideoFootageScanner? scanner;
  final LocationTelemetryService? locationService;
  final ValueChanged<VideoHazardMatch>? onReviewMatch;

  @override
  State<VideoUploadScanScreen> createState() => _VideoUploadScanScreenState();
}

class _VideoUploadScanScreenState extends State<VideoUploadScanScreen> {
  late final VideoFilePicker _filePicker =
      widget.filePicker ?? DeviceVideoFilePicker();
  late final VideoFootageScanner _scanner =
      widget.scanner ?? VideoFootageScanner();
  late final LocationTelemetryService _locationService =
      widget.locationService ?? DeviceLocationTelemetryService();

  StreamSubscription<VideoScanProgress>? _scanSub;
  PickedVideoFile? _selectedFile;
  VideoScanProgress? _progress;
  bool _isScanning = false;
  String? _errorMessage;

  @override
  void dispose() {
    _scanSub?.cancel();
    super.dispose();
  }

  Future<void> _handlePickAndScan() async {
    if (_isScanning) return;

    setState(() => _errorMessage = null);

    PickedVideoFile? picked;
    try {
      picked = await _filePicker.pickVideo();
    } on VideoScanException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
      return;
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage =
            'Could not open the file picker. Please check storage permissions and try again.';
      });
      return;
    }

    if (picked == null || !mounted) {
      return;
    }

    setState(() {
      _selectedFile = picked;
      _progress = null;
      _isScanning = true;
      _errorMessage = null;
    });

    final fallbackLocation = await _locationService.getCurrentLocation();
    if (!mounted) return;

    await _scanSub?.cancel();
    _scanSub = _scanner
        .scanVideo(picked, fallbackLocation: fallbackLocation)
        .listen(
      (update) {
        if (!mounted) return;
        setState(() {
          _progress = update;
          if (update.isComplete) {
            _isScanning = false;
          }
        });
      },
      onError: (Object error) {
        if (!mounted) return;
        final message = error is VideoScanException
            ? error.message
            : 'Unable to scan this video file. It may be corrupt or unsupported.';
        setState(() {
          _isScanning = false;
          _errorMessage = message;
        });
      },
      onDone: () {
        if (!mounted) return;
        if (_isScanning) {
          setState(() => _isScanning = false);
        }
      },
    );
  }

  Future<void> _cancelScan() async {
    await _scanSub?.cancel();
    _scanSub = null;
    if (!mounted) return;
    setState(() {
      _isScanning = false;
    });
  }

  String _formatDuration(Duration duration) {
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final progress = _progress;
    final matches = progress?.matches ?? const <VideoHazardMatch>[];

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        title: const Text(
          'Scan Dashcam Footage',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Upload MP4 or MOV footage',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Import a ride recording from your dashcam, GoPro, or phone gallery. '
                    'CivicLens runs the on-device detector across your video.',
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      children: [
                        Container(
                          width: 54,
                          height: 54,
                          decoration: BoxDecoration(
                            color: AppColors.primarySoft,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppColors.primary),
                          ),
                          child: const Icon(
                            Icons.video_library_outlined,
                            color: AppColors.primary,
                            size: 26,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          _selectedFile != null
                              ? _selectedFile!.name
                              : 'No video selected yet',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _selectedFile != null
                              ? '${_selectedFile!.formattedSize} · ${_selectedFile!.extension.toUpperCase()}'
                              : 'Supports MP4 and MOV files from gallery or storage',
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 18),
                        SizedBox(
                          width: double.infinity,
                          height: 54,
                          child: ElevatedButton.icon(
                            key: const Key('pick-video-button'),
                            onPressed: _isScanning ? null : _handlePickAndScan,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: AppColors.onPrimary,
                              disabledBackgroundColor:
                                  AppColors.primary.withValues(alpha: 0.45),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              textStyle: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            icon: const Icon(Icons.upload_file_rounded, size: 20),
                            label: Text(
                              _selectedFile == null
                                  ? 'Choose MP4 / MOV Video'
                                  : 'Choose Another Video',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_errorMessage != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      key: const Key('video-scan-error-card'),
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.error.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: AppColors.error.withValues(alpha: 0.6),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            color: AppColors.error,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Unable to scan video',
                                  style: TextStyle(
                                    color: AppColors.textPrimary,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  _errorMessage!,
                                  style: const TextStyle(
                                    color: AppColors.textMuted,
                                    fontSize: 13,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (progress != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      key: const Key('video-scan-progress-card'),
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: progress.isComplete
                              ? AppColors.success.withValues(alpha: 0.5)
                              : AppColors.border,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                progress.isComplete
                                    ? Icons.check_circle_rounded
                                    : Icons.memory_rounded,
                                size: 18,
                                color: progress.isComplete
                                    ? AppColors.success
                                    : AppColors.primary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  progress.isComplete
                                      ? 'Scan complete'
                                      : 'Scanning footage on-device...',
                                  style: const TextStyle(
                                    color: AppColors.textPrimary,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text(
                                '${progress.percent}%',
                                style: const TextStyle(
                                  color: AppColors.primary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: LinearProgressIndicator(
                              key: const Key('video-scan-progress-bar'),
                              value: progress.progress,
                              minHeight: 8,
                              backgroundColor: AppColors.background,
                              color: progress.isComplete
                                  ? AppColors.success
                                  : AppColors.primary,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '${_formatDuration(progress.currentTimestamp)} / '
                                '${_formatDuration(progress.metadata.duration)}',
                                style: const TextStyle(
                                  color: AppColors.textMuted,
                                  fontSize: 12,
                                ),
                              ),
                              Text(
                                '${matches.length} ${matches.length == 1 ? 'hazard' : 'hazards'} detected',
                                style: const TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          if (_isScanning) ...[
                            const SizedBox(height: 12),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                key: const Key('cancel-video-scan-button'),
                                onPressed: _cancelScan,
                                style: TextButton.styleFrom(
                                  foregroundColor: AppColors.error,
                                ),
                                child: const Text('Cancel Scan'),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (progress != null && progress.isComplete) ...[
                    const SizedBox(height: 18),
                    const Text(
                      'Detected hazards',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (matches.isEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: const Text(
                          'No road hazards crossed the detection confidence threshold in this clip.',
                          style: TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 13,
                          ),
                        ),
                      )
                    else
                      for (final match in matches)
                        _DetectedVideoHazardCard(
                          match: match,
                          timestampText: _formatDuration(match.videoTimestamp),
                          onReview: widget.onReviewMatch != null
                              ? () => widget.onReviewMatch!(match)
                              : null,
                        ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DetectedVideoHazardCard extends StatelessWidget {
  const _DetectedVideoHazardCard({
    required this.match,
    required this.timestampText,
    this.onReview,
  });

  final VideoHazardMatch match;
  final String timestampText;
  final VoidCallback? onReview;

  @override
  Widget build(BuildContext context) {
    final detection = match.detection;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.primary),
            ),
            child: const Icon(
              Icons.warning_amber_rounded,
              color: AppColors.primary,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  detection.type.label,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'At $timestampText · ${detection.confidencePercent}% confidence · '
                  '${detection.type.routedAuthority}',
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          if (onReview != null)
            TextButton(
              onPressed: onReview,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.primary,
              ),
              child: const Text('Review'),
            ),
        ],
      ),
    );
  }
}
