import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../data/hazard_detector.dart';
import '../data/hazard_report_repository.dart';
import '../data/location_telemetry_service.dart';
import '../data/snap_capture_adapter.dart';
import '../models/hazard_models.dart';
import '../models/hazard_report_draft.dart';
import 'hazard_dispatch_review_screen.dart';

enum _SnapFormat {
  photo,
  shortVideo,
}

/// Pedestrian Snap Mode for capturing a quick photo or short video clip of a
/// road hazard without needing a vehicle mount.
class SnapModeScreen extends StatefulWidget {
  const SnapModeScreen({
    super.key,
    required this.userId,
    this.snapCaptureFactory,
    this.locationService,
    this.detector,
    this.reportRepository,
  });

  final String userId;
  final SnapCaptureFactory? snapCaptureFactory;
  final LocationTelemetryService? locationService;
  final OnDeviceHazardDetector? detector;
  final HazardReportRepository? reportRepository;

  static const int maxClipSeconds = 15;

  @override
  State<SnapModeScreen> createState() => _SnapModeScreenState();
}

class _SnapModeScreenState extends State<SnapModeScreen> {
  late final SnapCaptureFactory _captureFactory =
      widget.snapCaptureFactory ?? DeviceSnapCaptureFactory();
  late final LocationTelemetryService _locationService =
      widget.locationService ?? DeviceLocationTelemetryService();
  late final OnDeviceHazardDetector _detector =
      widget.detector ?? EdgeHazardDetector();

  SnapCaptureHandle? _cameraHandle;
  bool _isInitializingCamera = true;
  String? _cameraError;

  _SnapFormat _format = _SnapFormat.photo;
  bool _isCapturing = false;
  bool _isRecording = false;
  Duration _recordingElapsed = Duration.zero;
  Timer? _recordingTimer;

  GeoTelemetry? _location;
  bool _isFetchingLocation = false;

  CapturedMedia? _captured;
  HazardType? _suggestedType;
  double? _suggestedConfidence;
  HazardType _selectedHazardType = HazardType.pothole;

  @override
  void initState() {
    super.initState();
    _initCamera();
    _refreshLocation();
  }

  @override
  void dispose() {
    _recordingTimer?.cancel();
    _cameraHandle?.dispose();
    _detector.dispose();
    super.dispose();
  }

  Future<void> _initCamera() async {
    setState(() {
      _isInitializingCamera = true;
      _cameraError = null;
    });

    try {
      await _detector.initialize();
      final handle = await _captureFactory.openSnapCamera();
      if (!mounted) {
        await handle.dispose();
        return;
      }
      setState(() {
        _cameraHandle = handle;
        _isInitializingCamera = false;
      });
    } on SnapCaptureException catch (e) {
      if (!mounted) return;
      setState(() {
        _isInitializingCamera = false;
        _cameraError = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isInitializingCamera = false;
        _cameraError = 'Could not open camera for Snap Mode.';
      });
    }
  }

  Future<void> _refreshLocation() async {
    if (_isFetchingLocation) return;
    setState(() => _isFetchingLocation = true);
    try {
      final gps = await _locationService.getCurrentLocation();
      if (!mounted) return;
      setState(() => _location = gps);
    } finally {
      if (mounted) {
        setState(() => _isFetchingLocation = false);
      }
    }
  }

  Future<void> _handleCapturePressed() async {
    final handle = _cameraHandle;
    if (handle == null || _isCapturing) return;

    if (_format == _SnapFormat.photo) {
      await _takePhoto(handle);
    } else if (_isRecording) {
      await _stopVideo(handle);
    } else {
      await _startVideo(handle);
    }
  }

  Future<void> _takePhoto(SnapCaptureHandle handle) async {
    setState(() {
      _isCapturing = true;
      _cameraError = null;
    });

    try {
      final media = await handle.capturePhoto();
      await _processCapturedMedia(media);
    } on SnapCaptureException catch (e) {
      if (!mounted) return;
      setState(() => _cameraError = e.message);
    } finally {
      if (mounted) {
        setState(() => _isCapturing = false);
      }
    }
  }

  Future<void> _startVideo(SnapCaptureHandle handle) async {
    setState(() => _cameraError = null);
    try {
      await handle.startShortVideo();
      if (!mounted) return;

      _recordingTimer?.cancel();
      setState(() {
        _isRecording = true;
        _recordingElapsed = Duration.zero;
      });

      _recordingTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        final next = _recordingElapsed + const Duration(seconds: 1);
        setState(() => _recordingElapsed = next);
        if (next.inSeconds >= SnapModeScreen.maxClipSeconds) {
          _stopVideo(handle);
        }
      });
    } on SnapCaptureException catch (e) {
      if (!mounted) return;
      setState(() => _cameraError = e.message);
    }
  }

  Future<void> _stopVideo(SnapCaptureHandle handle) async {
    _recordingTimer?.cancel();
    _recordingTimer = null;

    setState(() => _isCapturing = true);
    try {
      final duration = _recordingElapsed == Duration.zero
          ? const Duration(seconds: 1)
          : _recordingElapsed;
      final media = await handle.stopShortVideo(duration);
      if (!mounted) return;
      setState(() => _isRecording = false);
      await _processCapturedMedia(media);
    } on SnapCaptureException catch (e) {
      if (!mounted) return;
      setState(() {
        _isRecording = false;
        _cameraError = e.message;
      });
    } finally {
      if (mounted) {
        setState(() => _isCapturing = false);
      }
    }
  }

  Future<void> _processCapturedMedia(CapturedMedia media) async {
    HazardType? suggested;
    double? confidence;

    final bytes = media.analysisBytes;
    if (bytes != null && bytes.isNotEmpty) {
      final result = await _detector.analyzeFrame(
        RawFrameSample(
          width: 640,
          height: 480,
          bytes: bytes,
          timestamp: media.capturedAt,
          sourceId: 'snap-mode',
        ),
        location: _location,
      );
      if (result.detections.isNotEmpty) {
        suggested = result.detections.first.type;
        confidence = result.detections.first.confidence;
      }
    }

    if (_location == null) {
      await _refreshLocation();
    }

    if (!mounted) return;
    setState(() {
      _captured = media;
      _suggestedType = suggested;
      _suggestedConfidence = confidence;
      if (suggested != null) {
        _selectedHazardType = suggested;
      }
    });
  }

  Future<void> _openReviewAndDispatch() async {
    final media = _captured;
    if (media == null) return;

    final draft = HazardReportDraft(
      selectedHazardType: _selectedHazardType,
      mediaType: media.mediaType,
      captureMode: CaptureMode.snapMode,
      capturedAt: media.capturedAt,
      mediaPath: media.path,
      clipDuration: media.duration,
      suggestedHazardType: _suggestedType,
      confidence: _suggestedConfidence,
      location: _location,
    );

    final reportId = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => HazardDispatchReviewScreen(
          userId: widget.userId,
          initialDraft: draft,
          reportRepository: widget.reportRepository,
        ),
      ),
    );

    if (!mounted) return;
    if (reportId != null && reportId.isNotEmpty) {
      Navigator.of(context).pop(reportId);
    }
  }

  void _retake() {
    setState(() {
      _captured = null;
      _suggestedType = null;
      _suggestedConfidence = null;
      _recordingElapsed = Duration.zero;
    });
  }

  String _formatSeconds(Duration d) {
    final mins = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        title: const Text(
          'Snap Mode',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: InkWell(
                key: const Key('snap-gps-badge'),
                onTap: _refreshLocation,
                borderRadius: BorderRadius.circular(18),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: _location != null
                          ? AppColors.success.withValues(alpha: 0.5)
                          : AppColors.primary.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.my_location_rounded,
                        size: 14,
                        color: _location != null
                            ? AppColors.success
                            : AppColors.primary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        _location != null ? 'GPS attached' : 'Locating...',
                        style: TextStyle(
                          color: _location != null
                              ? AppColors.success
                              : AppColors.primary,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: _captured != null
            ? _buildPostCaptureStep(_captured!)
            : _buildViewfinderStep(),
      ),
    );
  }

  Widget _buildViewfinderStep() {
    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (_isInitializingCamera)
                    const ColoredBox(
                      color: AppColors.surface,
                      child: Center(
                        child: CircularProgressIndicator(
                          color: AppColors.primary,
                        ),
                      ),
                    )
                  else if (_cameraError != null)
                    ColoredBox(
                      color: AppColors.surface,
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.videocam_off_outlined,
                                color: AppColors.error,
                                size: 36,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                _cameraError!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: AppColors.textMuted,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 12),
                              OutlinedButton(
                                onPressed: _initCamera,
                                child: const Text('Retry Camera'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else
                    Positioned.fill(
                      key: const Key('snap-camera-preview'),
                      child: _cameraHandle!.buildPreview(),
                    ),
                  if (_isRecording)
                    Positioned(
                      top: 14,
                      left: 14,
                      child: Container(
                        key: const Key('snap-recording-badge'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD14D4D),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Text(
                          'REC ${_formatSeconds(_recordingElapsed)} / 00:${SnapModeScreen.maxClipSeconds}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _FormatTogglePill(
                    key: const Key('snap-mode-photo-tab'),
                    label: 'Photo',
                    selected: _format == _SnapFormat.photo,
                    onTap: _isRecording
                        ? null
                        : () => setState(() => _format = _SnapFormat.photo),
                  ),
                  const SizedBox(width: 10),
                  _FormatTogglePill(
                    key: const Key('snap-mode-video-tab'),
                    label: 'Short Video (15s)',
                    selected: _format == _SnapFormat.shortVideo,
                    onTap: _isRecording
                        ? null
                        : () =>
                            setState(() => _format = _SnapFormat.shortVideo),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 58,
                child: ElevatedButton.icon(
                  key: const Key('snap-capture-button'),
                  onPressed: (_isInitializingCamera ||
                          _cameraHandle == null ||
                          _isCapturing)
                      ? null
                      : _handleCapturePressed,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _isRecording
                        ? const Color(0xFFD14D4D)
                        : AppColors.primary,
                    foregroundColor:
                        _isRecording ? Colors.white : AppColors.onPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  icon: Icon(
                    _format == _SnapFormat.photo
                        ? Icons.camera_alt_rounded
                        : _isRecording
                            ? Icons.stop_rounded
                            : Icons.fiber_manual_record_rounded,
                    size: 22,
                  ),
                  label: Text(
                    _format == _SnapFormat.photo
                        ? 'Capture Hazard Photo'
                        : _isRecording
                            ? 'Stop Clip (${_formatSeconds(_recordingElapsed)})'
                            : 'Record Short Clip',
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _location != null
                    ? 'GPS ready: ${_location!.formattedCoordinates} (${_location!.formattedAccuracy})'
                    : 'Acquiring GPS pin to attach to your report...',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.textSubtle,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPostCaptureStep(CapturedMedia media) {
    final isVideo = media.mediaType == CaptureMediaType.shortVideo;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                key: const Key('snap-capture-summary'),
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: AppColors.primarySoft,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.primary),
                      ),
                      child: Icon(
                        isVideo
                            ? Icons.videocam_rounded
                            : Icons.photo_camera_rounded,
                        color: AppColors.primary,
                        size: 26,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isVideo
                                ? 'Short video captured (${_formatSeconds(media.duration ?? const Duration(seconds: 1))})'
                                : 'Hazard photo captured',
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _location != null
                                ? 'GPS: ${_location!.formattedCoordinates} · ${_location!.formattedAccuracy}'
                                : 'GPS location not locked yet',
                            style: const TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      key: const Key('snap-retake-button'),
                      onPressed: _retake,
                      child: const Text('Retake'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              if (_suggestedType != null) ...[
                Container(
                  key: const Key('snap-ai-suggestion-banner'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.55),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.auto_awesome_rounded,
                        color: AppColors.primary,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Model suggested: ${_suggestedType!.label}'
                          '${_suggestedConfidence != null ? ' (${(_suggestedConfidence! * 100).round()}%)' : ''}',
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],
              const Text(
                'Select hazard type',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Confirm the suggested category or choose the hazard you spotted.',
                style: TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final type in HazardType.values)
                    ChoiceChip(
                      key: Key('snap-hazard-${type.firestoreKey}'),
                      label: Text(type.label),
                      selected: _selectedHazardType == type,
                      selectedColor: AppColors.primarySoft,
                      backgroundColor: AppColors.surface,
                      side: BorderSide(
                        color: _selectedHazardType == type
                            ? AppColors.primary
                            : AppColors.border,
                      ),
                      labelStyle: TextStyle(
                        color: _selectedHazardType == type
                            ? AppColors.primary
                            : AppColors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                      onSelected: (_) {
                        setState(() => _selectedHazardType = type);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                height: 56,
                child: ElevatedButton.icon(
                  key: const Key('snap-review-dispatch-button'),
                  onPressed: _openReviewAndDispatch,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.onPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  icon: const Icon(Icons.fact_check_outlined, size: 20),
                  label: const Text('Review & Dispatch'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FormatTogglePill extends StatelessWidget {
  const _FormatTogglePill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.primarySoft : AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? AppColors.primary : AppColors.textMuted,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
