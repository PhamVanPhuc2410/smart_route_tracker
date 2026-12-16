import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../models/geo_point.dart';

enum LocationPermissionStatus {
  granted,
  serviceDisabled,
  denied,
  deniedForever,
}

class LocationService {
  Future<LocationPermissionStatus> ensurePermission() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return LocationPermissionStatus.serviceDisabled;
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        return LocationPermissionStatus.denied;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      return LocationPermissionStatus.deniedForever;
    }

    return LocationPermissionStatus.granted;
  }

  Future<GeoPoint?> getLastKnownLocation() async {
    try {
      final last = await Geolocator.getLastKnownPosition();
      return last != null ? _fromPosition(last) : null;
    } catch (_) {
      return null;
    }
  }

  Future<GeoPoint?> getCurrentLocation({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final status = await ensurePermission();
    if (status != LocationPermissionStatus.granted) {
      return null;
    }

    try {
      final LocationSettings settings;
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        settings = AndroidSettings(
          accuracy: LocationAccuracy.bestForNavigation,
          timeLimit: timeout,
        );
      } else {
        settings = LocationSettings(
          accuracy: LocationAccuracy.bestForNavigation,
          timeLimit: timeout,
        );
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: settings,
      );
      return _fromPosition(pos);
    } catch (_) {
      final last = await Geolocator.getLastKnownPosition();
      return last != null ? _fromPosition(last) : null;
    }
  }

  // Luồng GPS realtime liên tục mỗi 1 giây (distanceFilter = 0) để tọa độ và tốc độ
  // luôn cập nhật mượt theo thời gian thực trên điện thoại thật.
  Stream<GeoPoint> positionStream({bool foregroundService = false}) {
    final LocationSettings settings;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      settings = AndroidSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 0,
        intervalDuration: const Duration(seconds: 1),
        foregroundNotificationConfig: foregroundService
            ? const ForegroundNotificationConfig(
                notificationTitle: 'Đang định vị GPS trực tiếp',
                notificationText:
                    'Cập nhật vị trí thời gian thực và tự động lưu hành trình.',
                notificationChannelName: 'Theo dõi GPS',
                enableWakeLock: true,
                setOngoing: true,
              )
            : null,
      );
    } else {
      settings = const LocationSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 0,
      );
    }
    return Geolocator.getPositionStream(
      locationSettings: settings,
    ).map(_fromPosition);
  }

  Stream<bool> serviceStatusStream() {
    return Geolocator.getServiceStatusStream().map(
      (status) => status == ServiceStatus.enabled,
    );
  }

  double distanceBetween(GeoPoint a, GeoPoint b) {
    return Geolocator.distanceBetween(
      a.latitude,
      a.longitude,
      b.latitude,
      b.longitude,
    );
  }

  Future<void> openLocationSettings() => Geolocator.openLocationSettings();

  Future<void> openAppSettings() => Geolocator.openAppSettings();

  GeoPoint _fromPosition(Position pos) {
    final cleanSpeed = pos.speed.isFinite && pos.speed > 0 ? pos.speed : 0.0;
    final cleanHeading = pos.heading.isFinite && pos.heading >= 0
        ? pos.heading
        : 0.0;
    final cleanAccuracy = pos.accuracy.isFinite && pos.accuracy >= 0
        ? pos.accuracy
        : 0.0;
    return GeoPoint(
      latitude: pos.latitude,
      longitude: pos.longitude,
      accuracy: cleanAccuracy,
      speedMs: cleanSpeed,
      altitude: pos.altitude.isFinite ? pos.altitude : 0.0,
      heading: cleanHeading,
      timestamp: pos.timestamp,
    );
  }
}
