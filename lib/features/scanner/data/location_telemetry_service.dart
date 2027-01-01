import 'dart:async';

import 'package:geolocator/geolocator.dart';

import '../models/hazard_models.dart';

abstract class LocationTelemetryService {
  Stream<GeoTelemetry> watchTelemetry();

  Future<GeoTelemetry?> getCurrentLocation();
}

class DeviceLocationTelemetryService implements LocationTelemetryService {
  @override
  Stream<GeoTelemetry> watchTelemetry() {
    const settings = LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 2,
    );

    return Geolocator.getPositionStream(locationSettings: settings)
        .map(_toTelemetry)
        .handleError((_) {});
  }

  @override
  Future<GeoTelemetry?> getCurrentLocation() async {
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 5),
        ),
      );
      return _toTelemetry(position);
    } catch (_) {
      return null;
    }
  }

  GeoTelemetry _toTelemetry(Position position) {
    final metersPerSecond = position.speed.isFinite && position.speed > 0
        ? position.speed
        : 0.0;
    return GeoTelemetry(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracyMeters: position.accuracy.isFinite ? position.accuracy : 0.0,
      speedKmh: metersPerSecond * 3.6,
      timestamp: position.timestamp,
    );
  }
}
