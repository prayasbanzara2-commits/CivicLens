import 'package:permission_handler/permission_handler.dart';

enum PermissionAccess {
  notRequested,
  granted,
  denied,
  permanentlyDenied,
}

extension PermissionAccessX on PermissionAccess {
  bool get isGranted => this == PermissionAccess.granted;
  bool get isDenied =>
      this == PermissionAccess.denied ||
      this == PermissionAccess.permanentlyDenied;
  bool get isPermanentlyDenied => this == PermissionAccess.permanentlyDenied;
}

class ScannerPermissionSnapshot {
  const ScannerPermissionSnapshot({
    required this.camera,
    required this.location,
  });

  const ScannerPermissionSnapshot.initial()
      : camera = PermissionAccess.notRequested,
        location = PermissionAccess.notRequested;

  final PermissionAccess camera;
  final PermissionAccess location;

  bool get allGranted => camera.isGranted && location.isGranted;

  bool get hasDenial => camera.isDenied || location.isDenied;

  bool get hasPermanentDenial =>
      camera.isPermanentlyDenied || location.isPermanentlyDenied;

  List<String> get missingPermissions {
    final missing = <String>[];
    if (!camera.isGranted) {
      missing.add('Camera');
    }
    if (!location.isGranted) {
      missing.add('Location');
    }
    return missing;
  }

  String get impactSummary {
    if (!camera.isGranted && !location.isGranted) {
      return 'Scanning is paused until both Camera and Location are enabled. '
          'Without the camera, CivicLens cannot detect hazards on the road; '
          'without GPS location, reports cannot be pinned or routed to your local ward office.';
    }
    if (!camera.isGranted) {
      return 'Camera access is required to scan the road for hazards. '
          'Enable Camera permission in app settings to start scanning.';
    }
    if (!location.isGranted) {
      return 'Location access is required to attach an accurate GPS pin and route '
          'each hazard report to the right ward office. Enable Location permission to start scanning.';
    }
    return '';
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is ScannerPermissionSnapshot &&
            camera == other.camera &&
            location == other.location;
  }

  @override
  int get hashCode => Object.hash(camera, location);
}

abstract class ScannerPermissionService {
  Future<ScannerPermissionSnapshot> checkPermissions();

  Future<ScannerPermissionSnapshot> requestCameraAndLocation();

  Future<bool> openSettings();
}

class DevicePermissionService implements ScannerPermissionService {
  @override
  Future<ScannerPermissionSnapshot> checkPermissions() async {
    final cameraStatus = await Permission.camera.status;
    final locationStatus = await Permission.locationWhenInUse.status;

    return ScannerPermissionSnapshot(
      camera: _mapStatus(cameraStatus, treatDeniedAsNotRequested: true),
      location: _mapStatus(locationStatus, treatDeniedAsNotRequested: true),
    );
  }

  @override
  Future<ScannerPermissionSnapshot> requestCameraAndLocation() async {
    final cameraStatus = await Permission.camera.request();
    final locationStatus = await Permission.locationWhenInUse.request();

    return ScannerPermissionSnapshot(
      camera: _mapStatus(cameraStatus, treatDeniedAsNotRequested: false),
      location: _mapStatus(locationStatus, treatDeniedAsNotRequested: false),
    );
  }

  @override
  Future<bool> openSettings() => openAppSettings();

  PermissionAccess _mapStatus(
    PermissionStatus status, {
    required bool treatDeniedAsNotRequested,
  }) {
    if (status.isGranted || status.isLimited) {
      return PermissionAccess.granted;
    }
    if (status.isPermanentlyDenied || status.isRestricted) {
      return PermissionAccess.permanentlyDenied;
    }
    return treatDeniedAsNotRequested
        ? PermissionAccess.notRequested
        : PermissionAccess.denied;
  }
}
