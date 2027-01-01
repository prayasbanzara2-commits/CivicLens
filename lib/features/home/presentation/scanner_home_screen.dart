import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../auth/models/app_user.dart';
import '../../scanner/data/scanner_permission_service.dart';
import '../../scanner/presentation/permission_explanation_screen.dart';

class ScannerHomeScreen extends StatefulWidget {
  const ScannerHomeScreen({
    super.key,
    required this.profile,
    this.permissionService,
  });

  final AppUser profile;
  final ScannerPermissionService? permissionService;

  @override
  State<ScannerHomeScreen> createState() => _ScannerHomeScreenState();
}

class _ScannerHomeScreenState extends State<ScannerHomeScreen>
    with WidgetsBindingObserver {
  late final ScannerPermissionService _permissionService =
      widget.permissionService ?? DevicePermissionService();

  ScannerPermissionSnapshot _permissions =
      const ScannerPermissionSnapshot.initial();
  bool _isCheckingPermissions = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkPermissions();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPermissions();
    }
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

  Future<void> _handleStartPressed() async {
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

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Permissions ready. Live scanner is unlocked.'),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _ScannerHeader(rewardPoints: widget.profile.rewardPoints),
            const SizedBox(height: 20),
            Expanded(
              child: Center(
                child: Container(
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
                        width: 58,
                        height: 58,
                        decoration: BoxDecoration(
                          color: _permissions.allGranted
                              ? AppColors.success.withValues(alpha: 0.14)
                              : AppColors.primarySoft,
                          borderRadius: BorderRadius.circular(15),
                          border: Border.all(
                            color: _permissions.allGranted
                                ? AppColors.success
                                : AppColors.primary,
                          ),
                        ),
                        child: Icon(
                          _permissions.allGranted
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
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _permissions.allGranted
                            ? 'Camera and GPS location are active. You are ready to detect road hazards on-device.'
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
                      const SizedBox(height: 22),
                      SizedBox(
                        width: double.infinity,
                        height: 58,
                        child: ElevatedButton.icon(
                          key: const Key('scanner-primary-button'),
                          onPressed: _isCheckingPermissions
                              ? null
                              : _handleStartPressed,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: AppColors.onPrimary,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            textStyle: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          icon: Icon(
                            _permissions.allGranted
                                ? Icons.play_arrow_rounded
                                : Icons.verified_user_outlined,
                            size: 22,
                          ),
                          label: Text(
                            _permissions.allGranted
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
              ),
            ),
          ],
        ),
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
            color: AppColors.surface,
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
