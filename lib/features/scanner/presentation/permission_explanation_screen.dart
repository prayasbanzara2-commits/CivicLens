import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../data/scanner_permission_service.dart';

/// Pre-permission explanation flow shown before triggering Android/iOS
/// runtime prompts for Camera and Location access.
class PermissionExplanationScreen extends StatefulWidget {
  const PermissionExplanationScreen({
    super.key,
    required this.permissionService,
    this.initialSnapshot,
  });

  final ScannerPermissionService permissionService;
  final ScannerPermissionSnapshot? initialSnapshot;

  @override
  State<PermissionExplanationScreen> createState() =>
      _PermissionExplanationScreenState();
}

class _PermissionExplanationScreenState
    extends State<PermissionExplanationScreen> with WidgetsBindingObserver {
  late ScannerPermissionSnapshot _snapshot =
      widget.initialSnapshot ?? const ScannerPermissionSnapshot.initial();
  bool _isChecking = false;
  bool _isRequesting = false;
  bool _hasPromptedUser = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.initialSnapshot == null) {
      _refreshStatus();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshStatus(closeIfGranted: true);
    }
  }

  Future<void> _refreshStatus({bool closeIfGranted = false}) async {
    setState(() => _isChecking = true);
    try {
      final latest = await widget.permissionService.checkPermissions();
      if (!mounted) return;

      final merged = _mergeAfterRefresh(latest);
      setState(() => _snapshot = merged);

      if (closeIfGranted && merged.allGranted) {
        Navigator.of(context).pop(true);
      }
    } finally {
      if (mounted) {
        setState(() => _isChecking = false);
      }
    }
  }

  ScannerPermissionSnapshot _mergeAfterRefresh(
    ScannerPermissionSnapshot latest,
  ) {
    if (!_hasPromptedUser) {
      return latest;
    }

    PermissionAccess resolve(PermissionAccess incoming, PermissionAccess prev) {
      if (incoming.isGranted || incoming.isPermanentlyDenied) {
        return incoming;
      }
      return prev.isDenied ? prev : PermissionAccess.denied;
    }

    return ScannerPermissionSnapshot(
      camera: resolve(latest.camera, _snapshot.camera),
      location: resolve(latest.location, _snapshot.location),
    );
  }

  Future<void> _handleRequestPermissions() async {
    if (_isRequesting) return;

    setState(() {
      _isRequesting = true;
      _hasPromptedUser = true;
    });

    try {
      final updated =
          await widget.permissionService.requestCameraAndLocation();
      if (!mounted) return;

      setState(() => _snapshot = updated);

      if (updated.allGranted) {
        Navigator.of(context).pop(true);
      }
    } finally {
      if (mounted) {
        setState(() => _isRequesting = false);
      }
    }
  }

  Future<void> _handleOpenSettings() async {
    final opened = await widget.permissionService.openSettings();
    if (!mounted) return;

    if (!opened) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Open your phone settings and allow Camera and Location for CivicLens.',
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final showDenialCard = _snapshot.hasDenial && !_snapshot.allGranted;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        title: const Text(
          'Scanner Permissions',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: AppColors.primarySoft,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.primary),
                    ),
                    child: const Icon(
                      Icons.verified_user_outlined,
                      color: AppColors.primary,
                      size: 26,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Before you start scanning',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'CivicLens needs both Camera and Location access before '
                    'live scanning can begin. Here is how each permission is used:',
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 14,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 20),
                  _PermissionDetailCard(
                    icon: Icons.videocam_outlined,
                    title: 'Camera access',
                    description:
                        'Scans the road ahead on-device to spot potholes, uncovered '
                        'manholes, and damaged signals while you ride.',
                    status: _snapshot.camera,
                  ),
                  const SizedBox(height: 12),
                  _PermissionDetailCard(
                    icon: Icons.my_location_rounded,
                    title: 'Location (GPS) access',
                    description:
                        'Attaches an accurate GPS pin and road coordinates so each '
                        'hazard report reaches the right local ward office.',
                    status: _snapshot.location,
                  ),
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.shield_outlined,
                          size: 18,
                          color: AppColors.success,
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'AI runs on-device. Faces and number plates are blurred '
                            'before upload, and your full journey stays private.',
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 12,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (showDenialCard) ...[
                    const SizedBox(height: 16),
                    _DenialImpactCard(
                      impactMessage: _snapshot.impactSummary,
                      permanentlyDenied: _snapshot.hasPermanentDenial,
                      onOpenSettings: _handleOpenSettings,
                    ),
                  ],
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: ElevatedButton.icon(
                      key: const Key('grant-permissions-button'),
                      onPressed: (_isRequesting || _isChecking)
                          ? null
                          : _snapshot.hasPermanentDenial
                              ? _handleOpenSettings
                              : _handleRequestPermissions,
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
                      icon: _isRequesting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.onPrimary,
                              ),
                            )
                          : Icon(
                              _snapshot.hasPermanentDenial
                                  ? Icons.settings_outlined
                                  : Icons.check_circle_outline_rounded,
                              size: 20,
                            ),
                      label: Text(
                        _snapshot.hasPermanentDenial
                            ? 'Open Phone Settings'
                            : showDenialCard
                                ? 'Try Granting Permissions Again'
                                : 'Allow Camera & Location',
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: TextButton(
                      key: const Key('not-now-permissions-button'),
                      onPressed: () => Navigator.of(context).pop(false),
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.textMuted,
                      ),
                      child: const Text('Not now'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PermissionDetailCard extends StatelessWidget {
  const _PermissionDetailCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.status,
  });

  final IconData icon;
  final String title;
  final String description;
  final PermissionAccess status;

  @override
  Widget build(BuildContext context) {
    final (badgeLabel, badgeColor) = switch (status) {
      PermissionAccess.granted => ('Granted', AppColors.success),
      PermissionAccess.denied => ('Denied', AppColors.error),
      PermissionAccess.permanentlyDenied => ('Blocked', AppColors.error),
      PermissionAccess.notRequested => ('Required', AppColors.primary),
    };

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: status.isDenied ? AppColors.error : AppColors.border,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.surfaceRaised,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: AppColors.primary, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: badgeColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: badgeColor.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        badgeLabel,
                        style: TextStyle(
                          color: badgeColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  description,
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
    );
  }
}

class _DenialImpactCard extends StatelessWidget {
  const _DenialImpactCard({
    required this.impactMessage,
    required this.permanentlyDenied,
    required this.onOpenSettings,
  });

  final String impactMessage;
  final bool permanentlyDenied;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('permission-denial-card'),
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                color: AppColors.error,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  permanentlyDenied
                      ? 'Permissions disabled in phone settings'
                      : 'Permissions needed to scan',
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            impactMessage,
            style: const TextStyle(
              color: AppColors.textMuted,
              fontSize: 13,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const Key('open-app-settings-button'),
            onPressed: onOpenSettings,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.textPrimary,
              side: const BorderSide(color: AppColors.error),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.open_in_new_rounded, size: 16),
            label: const Text('Open App Settings'),
          ),
        ],
      ),
    );
  }
}
