import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

class PermissionCheckResult {
  const PermissionCheckResult({
    required this.granted,
    required this.backgroundGranted,
    this.message,
    this.permanentlyDenied = false,
  });

  final bool granted;
  final bool backgroundGranted;
  final String? message;
  final bool permanentlyDenied;
}

/// Manages runtime location & notification permissions and live/background
/// GPS tracking via Android's foreground location service.
class LocationTrackingService {
  LocationTrackingService._();
  static final LocationTrackingService instance = LocationTrackingService._();

  StreamSubscription<Position>? _positionSubscription;
  bool _isTracking = false;

  bool get isTracking => _isTracking;

  /// Requests fine location, notification (Android 13+), and background
  /// location permissions in the Android-recommended sequence.
  Future<PermissionCheckResult> requestTrackingPermissions() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return const PermissionCheckResult(
        granted: false,
        backgroundGranted: false,
        message: 'Location services (GPS) are turned off. Please enable GPS.',
      );
    }

    // Step 1: Request foreground ("While using the app") location first.
    var whenInUse = await Permission.locationWhenInUse.status;
    if (!whenInUse.isGranted) {
      whenInUse = await Permission.locationWhenInUse.request();
    }

    if (whenInUse.isPermanentlyDenied) {
      return const PermissionCheckResult(
        granted: false,
        backgroundGranted: false,
        permanentlyDenied: true,
        message: 'Location permission is permanently denied. Enable it in App Settings.',
      );
    }

    if (!whenInUse.isGranted) {
      return const PermissionCheckResult(
        granted: false,
        backgroundGranted: false,
        message: 'Location permission is required to unveil terrain.',
      );
    }

    // Step 2: Request POST_NOTIFICATIONS on Android 13+ so the foreground
    // service notification can be shown cleanly.
    if (defaultTargetPlatform == TargetPlatform.android) {
      final notifStatus = await Permission.notification.status;
      if (!notifStatus.isGranted && !notifStatus.isPermanentlyDenied) {
        await Permission.notification.request();
      }
    }

    // Step 3: Request background ("Allow all the time") location.
    // Foreground service still operates with While-In-Use if started in
    // foreground, but Allow-All-The-Time ensures uninterrupted lock-screen tracking.
    var background = await Permission.locationAlways.status;
    if (!background.isGranted && !background.isPermanentlyDenied) {
      background = await Permission.locationAlways.request();
    }

    return PermissionCheckResult(
      granted: true,
      backgroundGranted: background.isGranted,
      message: background.isGranted ? null : 'Live tracking active. Grant "Allow all the time" in Settings for best lock-screen reliability.',
    );
  }

  /// Gets the current GPS fix for recentering the map.
  Future<Position?> getCurrentPosition() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return null;

    var status = await Permission.locationWhenInUse.status;
    if (!status.isGranted) {
      status = await Permission.locationWhenInUse.request();
    }
    if (!status.isGranted) return null;

    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );
    } catch (_) {
      return Geolocator.getLastKnownPosition();
    }
  }

  /// Starts live GPS tracking with an Android Foreground Location Service
  /// so recording continues with the screen locked or app backgrounded.
  Future<PermissionCheckResult> startTracking({
    required void Function(Position position) onPosition,
    required void Function(String error) onError,
  }) async {
    if (_isTracking) {
      return const PermissionCheckResult(
        granted: true,
        backgroundGranted: true,
      );
    }

    final permResult = await requestTrackingPermissions();
    if (!permResult.granted) {
      return permResult;
    }

    final LocationSettings settings;
    if (defaultTargetPlatform == TargetPlatform.android) {
      settings = AndroidSettings(
        accuracy: LocationAccuracy.high,
        forceLocationManager: false,
        distanceFilter: 25,
        intervalDuration: const Duration(seconds: 15),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'TerraUnveil — Exploring',
          notificationText: 'Unveiling fog of war in real time',
          notificationChannelName: 'TerraUnveil Live GPS Tracking',
          enableWakeLock: false,
          setOngoing: true,
        ),
      );
    } else {
      settings = const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 25,
      );
    }

    _isTracking = true;
    _positionSubscription =
        Geolocator.getPositionStream(locationSettings: settings).listen(
          (position) {
            // Reject wildly inaccurate indoor/cell-tower jumps (> 65m accuracy).
            if (position.accuracy > 65.0) return;
            onPosition(position);
          },
          onError: (Object err) {
            onError(err.toString());
          },
          cancelOnError: false,
        );

    return permResult;
  }

  /// Stops live tracking and dismisses the foreground service notification.
  Future<void> stopTracking() async {
    _isTracking = false;
    final sub = _positionSubscription;
    _positionSubscription = null;
    await sub?.cancel();
  }
}
