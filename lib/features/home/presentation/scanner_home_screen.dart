import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../auth/models/app_user.dart';
import '../../scanner/data/camera_session_adapter.dart';
import '../../scanner/data/hazard_detector.dart';
import '../../scanner/data/hazard_report_repository.dart';
import '../../scanner/data/location_telemetry_service.dart';
import '../../scanner/data/scanner_permission_service.dart';
import '../../scanner/data/snap_capture_adapter.dart';
import '../../scanner/data/usb_camera_service.dart';
import '../../scanner/data/video_footage_scanner.dart';
import '../../scanner/models/hazard_models.dart';
import '../../scanner/models/hazard_report_draft.dart';
import '../../scanner/models/video_source.dart';
import '../../scanner/presentation/hazard_dispatch_review_screen.dart';
import '../../scanner/presentation/permission_explanation_screen.dart';
import '../../scanner/presentation/snap_mode_screen.dart';
import '../../scanner/presentation/video_upload_scan_screen.dart';
import '../../scanner/presentation/widgets/detection_overlay.dart';

enum _ScanState {
  idle,
  starting,
  scanning,
}

class ScannerHomeScreen extends StatefulWidget {
  const ScannerHomeScreen({
    super.key,
    required this.profile,
    this.permissionService,
    this.cameraFactory,
    this.locationService,
    this.detector,
    this.videoSourceService,
    this.snapCaptureFactory,
    this.reportRepository,
  });

  final AppUser profile;
  final ScannerPermissionService? permissionService;
  final CameraSessionFactory? cameraFactory;
  final LocationTelemetryService? locationService;
  final OnDeviceHazardDetector? detector;
  final VideoSourceService? videoSourceService;
  final SnapCaptureFactory? snapCaptureFactory;
  final HazardReportRepository? reportRepository;

  @override
  State<ScannerHomeScreen> createState() => _ScannerHomeScreenState();
}

class _ScannerHomeScreenState extends State<ScannerHomeScreen>
    with WidgetsBindingObserver {
  late final ScannerPermissionService _permissionService =
      widget.permissionService ?? DevicePermissionService();
  late final CameraSessionFactory _cameraFactory =
      widget.cameraFactory ?? DeviceCameraSessionFactory();
  late final LocationTelemetryService _locationService =
      widget.locationService ?? DeviceLocationTelemetryService();
  late final OnDeviceHazardDetector _detector =
      widget.detector ?? EdgeHazardDetector();
  late final VideoSourceService _videoSourceService =
      widget.videoSourceService ?? DeviceVideoSourceService();

  ScannerPermissionSnapshot _permissions =
      const ScannerPermissionSnapshot.initial();
  bool _isCheckingPermissions = true;

  List<VideoSource> _videoSources = const [VideoSource.defaultPhone];
  VideoSource _selectedSource = VideoSource.defaultPhone;
  StreamSubscription<VideoSourceEvent>? _sourceSub;
  StreamSubscription<String>? _cameraDisconnectSub;

  _ScanState _scanState = _ScanState.idle;
  CameraSessionHandle? _cameraSession;
  StreamSubscription<GeoTelemetry>? _telemetrySub;
  Timer? _elapsedTimer;

  GeoTelemetry? _telemetry;
  List<HazardDetection> _activeDetections = const [];
  double _currentFps = 0;
  Duration _elapsed = Duration.zero;
  bool _isAnalyzingFrame = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkPermissions();
    _initVideoSources();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sourceSub?.cancel();
    _releaseScanResources();
    _detector.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPermissions();
      _refreshVideoSources();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      if (_scanState != _ScanState.idle) {
        _stopScanning();
      }
    }
  }

  Future<void> _initVideoSources() async {
    await _refreshVideoSources();
    _sourceSub?.cancel();
    _sourceSub = _videoSourceService.watchSourceChanges().listen(
      _handleVideoSourceEvent,
    );
  }

  Future<void> _refreshVideoSources() async {
    final sources = await _videoSourceService.listSources();
    if (!mounted) return;
    final available =
        sources.isNotEmpty ? sources : const [VideoSource.defaultPhone];
    final stillPresent = available.any((s) => s.id == _selectedSource.id);
    setState(() {
      _videoSources = available;
      if (!stillPresent) {
        _selectedSource = available.first;
      }
    });
  }

  Future<void> _handleVideoSourceEvent(VideoSourceEvent event) async {
    if (!mounted) return;

    final updatedSources = event.sources.isNotEmpty
        ? event.sources
        : const [VideoSource.defaultPhone];
    final disconnected = event.disconnectedSource;
    final connected = event.connectedSource;

    final activeSourceDisconnected = disconnected != null &&
        (_selectedSource.id == disconnected.id ||
            (_selectedSource.isExternal &&
                !updatedSources.any((s) => s.id == _selectedSource.id)));

    if (activeSourceDisconnected && _scanState != _ScanState.idle) {
      await _handleExternalDisconnect(disconnected.name);
      if (!mounted) return;
      setState(() {
        _videoSources = updatedSources;
        _selectedSource = updatedSources.first;
      });
      return;
    }

    setState(() {
      _videoSources = updatedSources;
      if (!updatedSources.any((s) => s.id == _selectedSource.id)) {
        _selectedSource = updatedSources.first;
      }
    });

    if (connected != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('USB/OTG camera connected: ${connected.name}'),
          ),
        );
    } else if (disconnected != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'External camera (${disconnected.name}) disconnected. Switched back to phone camera.',
            ),
          ),
        );
    }
  }

  Future<void> _handleExternalDisconnect(String cameraName) async {
    await _releaseScanResources();
    if (!mounted) return;

    final notice =
        'External USB camera ($cameraName) was unplugged. Scanning stopped safely.';
    setState(() {
      _scanState = _ScanState.idle;
      _activeDetections = const [];
      _currentFps = 0;
      _elapsed = Duration.zero;
      _statusMessage = notice;
    });

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(notice),
        ),
      );
  }

  Future<void> _checkPermissions() async {
    final snapshot = await _permissionService.checkPermissions();
    if (!mounted) return;
    setState(() {
      _permissions = snapshot;
      _isCheckingPermissions = false;
    });
  }

  Future<bool> _ensurePermissionsGranted() async {
    final latest = await _permissionService.checkPermissions();
    if (!mounted) return false;
    setState(() => _permissions = latest);

    if (latest.allGranted) {
      return true;
    }

    final granted = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PermissionExplanationScreen(
          permissionService: _permissionService,
          initialSnapshot: latest,
        ),
      ),
    );

    await _checkPermissions();
    return granted == true && _permissions.allGranted;
  }

  Future<void> _handleStartScan() async {
    if (_scanState != _ScanState.idle) return;

    final hadPermissionsBeforeTap = _permissions.allGranted;
    final ready = await _ensurePermissionsGranted();
    if (!mounted) return;

    if (!ready) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Camera and Location permissions are both required before scanning.',
            ),
          ),
        );
      return;
    }

    // If the user just completed onboarding, let them mount the phone and tap
    // Start Scan when ready rather than opening the camera unexpectedly.
    if (!hadPermissionsBeforeTap) {
      return;
    }

    setState(() {
      _scanState = _ScanState.starting;
      _statusMessage = null;
      _activeDetections = const [];
      _elapsed = Duration.zero;
    });

    try {
      await _detector.initialize();
      final session = await _cameraFactory.openSource(_selectedSource);

      if (!mounted) {
        await session.dispose();
        return;
      }

      _cameraSession = session;
      _cameraDisconnectSub?.cancel();
      _cameraDisconnectSub = session.onUnexpectedDisconnect.listen((_) {
        if (!mounted || _scanState == _ScanState.idle) return;
        _handleExternalDisconnect(session.sourceName);
      });

      _startTelemetry();

      await session.startFrameStream(_handleCameraFrame);

      if (!mounted) {
        await _releaseScanResources();
        return;
      }

      _elapsedTimer?.cancel();
      _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _elapsed += const Duration(seconds: 1));
      });

      setState(() {
        _scanState = _ScanState.scanning;
        _currentFps = _detector.currentFps > 0 ? _detector.currentFps : 18.0;
      });
    } on CameraSessionException catch (e) {
      await _releaseScanResources();
      if (!mounted) return;
      setState(() {
        _scanState = _ScanState.idle;
        _statusMessage = e.message;
      });
    } catch (_) {
      await _releaseScanResources();
      if (!mounted) return;
      setState(() {
        _scanState = _ScanState.idle;
        _statusMessage = 'Could not start live scanning. Please try again.';
      });
    }
  }

  void _startTelemetry() {
    _telemetrySub?.cancel();
    _locationService.getCurrentLocation().then((initial) {
      if (!mounted || initial == null || _scanState == _ScanState.idle) return;
      setState(() => _telemetry = initial);
    });

    _telemetrySub = _locationService.watchTelemetry().listen((update) {
      if (!mounted || _scanState == _ScanState.idle) return;
      setState(() => _telemetry = update);
    });
  }

  Future<void> _handleCameraFrame(RawFrameSample frame) async {
    if (_isAnalyzingFrame || _scanState != _ScanState.scanning) {
      return;
    }

    _isAnalyzingFrame = true;
    try {
      final result = await _detector.analyzeFrame(
        frame,
        location: _telemetry,
      );
      if (!mounted || _scanState != _ScanState.scanning) return;

      setState(() {
        _activeDetections = result.detections;
        _currentFps = result.fps;
      });
    } finally {
      _isAnalyzingFrame = false;
    }
  }

  Future<void> _stopScanning() async {
    await _releaseScanResources();
    if (!mounted) return;

    setState(() {
      _scanState = _ScanState.idle;
      _activeDetections = const [];
      _currentFps = 0;
      _elapsed = Duration.zero;
    });
  }

  Future<void> _releaseScanResources() async {
    _elapsedTimer?.cancel();
    _elapsedTimer = null;

    await _cameraDisconnectSub?.cancel();
    _cameraDisconnectSub = null;

    await _telemetrySub?.cancel();
    _telemetrySub = null;

    final session = _cameraSession;
    _cameraSession = null;
    if (session != null) {
      await session.dispose();
    }

    _detector.reset();
  }

  Future<void> _openSnapMode() async {
    final ready = await _ensurePermissionsGranted();
    if (!mounted) return;
    if (!ready) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Camera and Location permissions are required to use Snap Mode.',
            ),
          ),
        );
      return;
    }

    final reportId = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => SnapModeScreen(
          userId: widget.profile.uid,
          snapCaptureFactory: widget.snapCaptureFactory,
          locationService: _locationService,
          reportRepository: widget.reportRepository,
        ),
      ),
    );
    if (!mounted || reportId == null || reportId.isEmpty) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Hazard report dispatched for local authority review.'),
        ),
      );
  }

  Future<void> _openDispatchReview(HazardReportDraft draft) async {
    final reportId = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => HazardDispatchReviewScreen(
          userId: widget.profile.uid,
          initialDraft: draft,
          reportRepository: widget.reportRepository,
        ),
      ),
    );
    if (!mounted || reportId == null || reportId.isEmpty) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Hazard report dispatched for local authority review.'),
        ),
      );
  }

  Future<void> _reviewLiveDetection(HazardDetection detection) async {
    final mode = _selectedSource.isExternal
        ? CaptureMode.externalUsb
        : CaptureMode.liveScan;
    await _stopScanning();
    if (!mounted) return;

    await _openDispatchReview(
      HazardReportDraft(
        selectedHazardType: detection.type,
        suggestedHazardType: detection.type,
        confidence: detection.confidence,
        mediaType: CaptureMediaType.liveClip,
        captureMode: mode,
        capturedAt: detection.detectedAt,
        location: detection.location ?? _telemetry,
      ),
    );
  }

  Future<void> _reviewUploadedVideoMatch(VideoHazardMatch match) async {
    await _openDispatchReview(
      HazardReportDraft(
        selectedHazardType: match.detection.type,
        suggestedHazardType: match.detection.type,
        confidence: match.detection.confidence,
        mediaType: CaptureMediaType.uploadedVideo,
        captureMode: CaptureMode.uploadedVideo,
        capturedAt: match.detection.detectedAt,
        mediaPath: match.videoPath,
        clipDuration: match.videoTimestamp,
        location: match.detection.location ?? _telemetry,
      ),
    );
  }

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    if (_scanState == _ScanState.scanning && _cameraSession != null) {
      return _buildLiveScannerView();
    }
    return _buildIdleView();
  }

  Widget _buildLiveScannerView() {
    final telemetry = _telemetry;
    final fpsLabel = _currentFps.round().clamp(1, 60);
    final isExternal = _selectedSource.isExternal;

    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          key: const Key('live-camera-preview'),
          child: _cameraSession!.buildPreview(),
        ),
        Positioned.fill(
          child: DetectionOverlay(detections: _activeDetections),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 220,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    AppColors.background.withValues(alpha: 0.85),
                    AppColors.background.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              children: [
                _ScannerHeader(rewardPoints: widget.profile.rewardPoints),
                const SizedBox(height: 12),
                Container(
                  key: const Key('detector-status-pill'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.background.withValues(alpha: 0.78),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: AppColors.success.withValues(alpha: 0.55),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          color: AppColors.success,
                          shape: BoxShape.circle,
                        ),
                        child: SizedBox(width: 8, height: 8),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'YOLOv8 Active · $fpsLabel FPS',
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(
                        Icons.memory_rounded,
                        size: 16,
                        color: AppColors.success,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _HudChip(
                          icon: Icons.videocam_outlined,
                          label: 'REC ${_formatDuration(_elapsed)}',
                          accent: AppColors.textPrimary,
                        ),
                        if (isExternal) ...[
                          const SizedBox(width: 8),
                          _HudChip(
                            key: const Key('external-usb-hud-badge'),
                            icon: Icons.usb_rounded,
                            label: 'USB/OTG',
                            accent: AppColors.primary,
                          ),
                        ],
                      ],
                    ),
                    _HudChip(
                      icon: Icons.my_location_rounded,
                      label: telemetry != null ? 'GPS locked' : 'GPS acquiring',
                      accent: telemetry != null
                          ? AppColors.success
                          : AppColors.primary,
                    ),
                  ],
                ),
                const Spacer(),
                if (_activeDetections.isNotEmpty) ...[
                  Align(
                    alignment: Alignment.centerRight,
                    child: ElevatedButton.icon(
                      key: const Key('live-review-dispatch-button'),
                      onPressed: () =>
                          _reviewLiveDetection(_activeDetections.first),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.onPrimary,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                      icon: const Icon(Icons.fact_check_outlined, size: 17),
                      label: Text(
                        'Review ${_activeDetections.first.type.shortLabel}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                _LiveControlCard(
                  telemetry: telemetry,
                  activeSourceName: _selectedSource.name,
                  onStopPressed: _stopScanning,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildIdleView() {
    final isStarting = _scanState == _ScanState.starting;
    final hasExternalCamera = _videoSources.any((s) => s.isExternal);

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _ScannerHeader(rewardPoints: widget.profile.rewardPoints),
            const SizedBox(height: 20),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: _permissions.allGranted
                          ? AppColors.success.withValues(alpha: 0.14)
                          : AppColors.primarySoft,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: _permissions.allGranted
                            ? AppColors.success
                            : AppColors.primary,
                      ),
                    ),
                    child: Icon(
                      _selectedSource.isExternal
                          ? Icons.usb_rounded
                          : _permissions.allGranted
                              ? Icons.videocam_rounded
                              : Icons.lock_outline_rounded,
                      color: _permissions.allGranted
                          ? AppColors.success
                          : AppColors.primary,
                      size: 28,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    _permissions.allGranted
                        ? 'Ready to scan the road'
                        : 'Enable permissions to start scanning',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _permissions.allGranted
                        ? 'Mount your phone or connect an external USB/OTG camera, then tap Start Scan.'
                        : 'CivicLens needs both Camera and GPS location access before live scanning can begin.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: _PermissionStatusChip(
                          icon: Icons.videocam_outlined,
                          label: 'Camera',
                          granted: _permissions.camera.isGranted,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _PermissionStatusChip(
                          icon: Icons.my_location_rounded,
                          label: 'Location GPS',
                          granted: _permissions.location.isGranted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _VideoSourceSelectorCard(
                    sources: _videoSources,
                    selected: _selectedSource,
                    hasExternalCamera: hasExternalCamera,
                    onSelected: (source) {
                      setState(() {
                        _selectedSource = source;
                        _statusMessage = null;
                      });
                    },
                    onRefresh: _refreshVideoSources,
                  ),
                  if (_statusMessage != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      key: const Key('scanner-status-banner'),
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.error.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: AppColors.error.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.info_outline_rounded,
                            color: AppColors.error,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _statusMessage!,
                              style: const TextStyle(
                                color: AppColors.error,
                                fontSize: 12,
                                height: 1.35,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 22),
                  SizedBox(
                    width: double.infinity,
                    height: 60,
                    child: ElevatedButton.icon(
                      key: const Key('start-scan-button'),
                      onPressed: (_isCheckingPermissions || isStarting)
                          ? null
                          : _handleStartScan,
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(double.infinity, 60),
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.onPrimary,
                        disabledBackgroundColor:
                            AppColors.primary.withValues(alpha: 0.45),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      icon: isStarting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: AppColors.onPrimary,
                              ),
                            )
                          : Icon(
                              _permissions.allGranted
                                  ? Icons.play_arrow_rounded
                                  : Icons.verified_user_outlined,
                              size: 24,
                            ),
                      label: Text(
                        isStarting
                            ? 'Starting Scanner...'
                            : _permissions.allGranted
                                ? 'Start Scan'
                                : 'Review & Enable Permissions',
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'AI runs on-device. Only hazards are uploaded.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textSubtle,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _SecondaryModeCard(
              key: const Key('snap-mode-entry-card'),
              icon: Icons.photo_camera_outlined,
              title: 'Snap Mode (Pedestrian)',
              subtitle: 'Take a quick photo or short video clip with GPS attached.',
              onTap: _openSnapMode,
            ),
            const SizedBox(height: 10),
            _SecondaryModeCard(
              key: const Key('upload-video-entry-card'),
              icon: Icons.video_library_outlined,
              title: 'Upload Dashcam / GoPro Footage',
              subtitle: 'Scan MP4 or MOV recordings from your gallery or storage.',
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => VideoUploadScanScreen(
                      locationService: _locationService,
                      onReviewMatch: _reviewUploadedVideoMatch,
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _SecondaryModeCard extends StatelessWidget {
  const _SecondaryModeCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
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
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppColors.surfaceRaised,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: AppColors.primary, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}

class _VideoSourceSelectorCard extends StatelessWidget {
  const _VideoSourceSelectorCard({
    required this.sources,
    required this.selected,
    required this.hasExternalCamera,
    required this.onSelected,
    required this.onRefresh,
  });

  final List<VideoSource> sources;
  final VideoSource selected;
  final bool hasExternalCamera;
  final ValueChanged<VideoSource> onSelected;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('video-source-selector'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'VIDEO SOURCE',
                  style: TextStyle(
                    color: AppColors.textSubtle,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              if (hasExternalCamera)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.success.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text(
                    'USB Detected',
                    style: TextStyle(
                      color: AppColors.success,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              const SizedBox(width: 6),
              InkWell(
                key: const Key('refresh-video-sources-button'),
                onTap: onRefresh,
                borderRadius: BorderRadius.circular(8),
                child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(
                    Icons.refresh_rounded,
                    size: 16,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final source in sources) ...[
            InkWell(
              key: Key('video-source-${source.id}'),
              onTap: () => onSelected(source),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: selected.id == source.id
                      ? AppColors.primarySoft
                      : AppColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: selected.id == source.id
                        ? AppColors.primary
                        : AppColors.border,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      source.isExternal
                          ? Icons.usb_rounded
                          : Icons.smartphone_rounded,
                      size: 18,
                      color: selected.id == source.id
                          ? AppColors.primary
                          : AppColors.textMuted,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            source.name,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            source.isExternal
                                ? 'External USB/OTG camera'
                                : 'Built-in phone camera',
                            style: const TextStyle(
                              color: AppColors.textSubtle,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      selected.id == source.id
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 18,
                      color: selected.id == source.id
                          ? AppColors.primary
                          : AppColors.textSubtle,
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (!hasExternalCamera)
            const Text(
              'Plug in a USB/OTG camera to list it here automatically.',
              style: TextStyle(
                color: AppColors.textSubtle,
                fontSize: 11,
              ),
            ),
        ],
      ),
    );
  }
}

class _LiveControlCard extends StatelessWidget {
  const _LiveControlCard({
    required this.telemetry,
    required this.activeSourceName,
    required this.onStopPressed,
  });

  final GeoTelemetry? telemetry;
  final String activeSourceName;
  final VoidCallback onStopPressed;

  static const Color _stopRed = Color(0xFFD14D4D);

  @override
  Widget build(BuildContext context) {
    final speedText = telemetry != null ? '${telemetry!.speedKmh.round()}' : '--';
    final accuracyText = telemetry != null
        ? 'GPS ACCURACY ${telemetry!.formattedAccuracy}'
        : 'ACQUIRING GPS';
    final coordsText = telemetry != null
        ? telemetry!.formattedCoordinates
        : 'Waiting for satellite fix...';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'CURRENT SPEED',
                      style: TextStyle(
                        color: AppColors.textSubtle,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          speedText,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Text(
                          'km/h',
                          style: TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Container(
                width: 1,
                height: 42,
                color: AppColors.border,
              ),
              const SizedBox(width: 14),
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.my_location_rounded,
                          size: 12,
                          color: telemetry != null
                              ? AppColors.success
                              : AppColors.primary,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            accuracyText,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: telemetry != null
                                  ? AppColors.success
                                  : AppColors.primary,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      coordsText,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Source: $activeSourceName',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textSubtle,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 58,
            child: ElevatedButton.icon(
              key: const Key('stop-scan-button'),
              onPressed: onStopPressed,
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(double.infinity, 58),
                backgroundColor: _stopRed,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                textStyle: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              icon: const Icon(Icons.stop_rounded, size: 22),
              label: const Text('Stop Scan'),
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'AI runs on-device. Only hazards are uploaded.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.textSubtle,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}

class _HudChip extends StatelessWidget {
  const _HudChip({
    super.key,
    required this.icon,
    required this.label,
    required this.accent,
  });

  final IconData icon;
  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.background.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: accent),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: accent,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _ScannerHeader extends StatelessWidget {
  const _ScannerHeader({required this.rewardPoints});

  final int rewardPoints;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'CivicLens',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                ),
              ),
              SizedBox(height: 2),
              Text(
                'ROAD INTELLIGENCE · LIVE SCAN',
                style: TextStyle(
                  color: AppColors.textSubtle,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.6,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: AppColors.surface.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.star_rounded,
                size: 16,
                color: AppColors.primary,
              ),
              const SizedBox(width: 5),
              Text(
                '$rewardPoints Civic Pts',
                style: const TextStyle(
                  color: AppColors.primary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PermissionStatusChip extends StatelessWidget {
  const _PermissionStatusChip({
    required this.icon,
    required this.label,
    required this.granted,
  });

  final IconData icon;
  final String label;
  final bool granted;

  @override
  Widget build(BuildContext context) {
    final tint = granted ? AppColors.success : AppColors.textMuted;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: granted
              ? AppColors.success.withValues(alpha: 0.45)
              : AppColors.border,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 16, color: tint),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: granted ? AppColors.textPrimary : AppColors.textMuted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 4),
          Icon(
            granted ? Icons.check_circle_rounded : Icons.circle_outlined,
            size: 15,
            color: tint,
          ),
        ],
      ),
    );
  }
}
