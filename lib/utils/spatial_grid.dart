import 'dart:math' as math;

import '../models/explored_cell.dart';

/// Spatial grid utility for snapping, deduplicating, and measuring GPS points.
///
/// Uses a ~27.8m latitude grid (`0.00025` degrees) so tens of thousands of raw
/// GPS samples collapse into a compact set of unique explored cells without
/// losing visual fidelity for the 75m fog reveal radius.
class SpatialGrid {
  SpatialGrid._();

  /// Grid step in decimal degrees (~27.83m north-south).
  static const double cellSizeDeg = 0.00025;

  /// Default fog reveal radius in meters.
  static const double defaultRevealRadiusMeters = 75.0;

  /// Approximate north-south height of one grid cell in kilometers.
  static const double _cellHeightKm = 111.32 * cellSizeDeg;

  /// Returns true if [lat] and [lng] are valid, non-null-island coordinates.
  static bool isValidCoordinate(double lat, double lng) {
    if (lat.isNaN || lng.isNaN || lat.isInfinite || lng.isInfinite) {
      return false;
    }
    if (lat < -85.0511 || lat > 85.0511 || lng < -180.0 || lng > 180.0) {
      return false;
    }
    // Filter out (0, 0) uninitialized GPS fixes.
    if (lat.abs() < 1e-6 && lng.abs() < 1e-6) {
      return false;
    }
    return true;
  }

  /// Snaps raw coordinates to the nearest grid cell and returns an [ExploredCell].
  static ExploredCell snap({
    required double lat,
    required double lng,
    required PointSource source,
    int? discoveredAt,
  }) {
    final latIndex = (lat / cellSizeDeg).round();
    final lngIndex = (lng / cellSizeDeg).round();
    final snappedLat = latIndex * cellSizeDeg;
    final snappedLng = lngIndex * cellSizeDeg;

    return ExploredCell(
      gridKey: '$latIndex:$lngIndex',
      lat: snappedLat,
      lng: snappedLng,
      source: source,
      discoveredAt: discoveredAt ?? DateTime.now().millisecondsSinceEpoch,
      areaKm2: cellAreaKm2(snappedLat),
    );
  }

  /// Computes the surface area (in km²) of a single grid cell at [latitude].
  static double cellAreaKm2(double latitude) {
    final cosLat = math.cos(latitude * math.pi / 180.0).abs().clamp(0.1, 1.0);
    return _cellHeightKm * (_cellHeightKm * cosLat);
  }

  /// Calculates meters per pixel at a given [latitude] and Web Mercator [zoom].
  static double metersPerPixel(double latitude, double zoom) {
    const earthCircumferenceMeters = 40075016.686;
    final cosLat = math.cos(latitude * math.pi / 180.0).abs().clamp(0.05, 1.0);
    return (earthCircumferenceMeters * cosLat) / (256.0 * math.pow(2.0, zoom));
  }
}
