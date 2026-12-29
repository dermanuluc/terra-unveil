import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/explored_cell.dart';
import '../utils/spatial_grid.dart';

class TimelineParseResult {
  const TimelineParseResult({
    required this.cells,
    required this.rawPointsScanned,
    required this.detectedFormat,
  });

  final List<ExploredCell> cells;
  final int rawPointsScanned;
  final String detectedFormat;
}

/// Parses Google Maps Timeline JSON files in a background Isolate (`compute`)
/// so large multi-year history files never freeze the UI.
///
/// Automatically supports:
/// 1. New on-device Android Timeline export (`semanticSegments`, `rawSignals`).
/// 2. Legacy Google Takeout export (`locations` with E7 ints, `timelineObjects`).
class TimelineParser {
  TimelineParser._();

  static Future<TimelineParseResult> parseFile(String filePath) {
    return compute(_parseFileInIsolate, filePath);
  }

  static Future<TimelineParseResult> parseJsonString(String jsonContent) {
    return compute(_parseStringInIsolate, jsonContent);
  }
}

TimelineParseResult _parseFileInIsolate(String filePath) {
  final content = File(filePath).readAsStringSync();
  return _parseStringInIsolate(content);
}

TimelineParseResult _parseStringInIsolate(String jsonContent) {
  final dynamic decoded = jsonDecode(jsonContent);
  final Map<String, ExploredCell> uniqueCells = <String, ExploredCell>{};
  int rawCount = 0;
  final Set<String> formats = <String>{};

  void recordLatLng(double? lat, double? lng, [int? timestampMs]) {
    if (lat == null || lng == null) return;
    if (!SpatialGrid.isValidCoordinate(lat, lng)) return;
    rawCount++;
    final cell = SpatialGrid.snap(
      lat: lat,
      lng: lng,
      source: PointSource.imported,
      discoveredAt: timestampMs,
    );
    uniqueCells.putIfAbsent(cell.gridKey, () => cell);
  }

  void recordLatLngString(dynamic value, [int? timestampMs]) {
    if (value is! String || value.isEmpty) return;
    final parsed = _parseLatLngString(value);
    if (parsed != null) {
      recordLatLng(parsed.$1, parsed.$2, timestampMs);
    }
  }

  void recordE7Map(dynamic map, [int? timestampMs]) {
    if (map is! Map) return;
    final latE7 = map['latitudeE7'] ?? map['latE7'] ?? map['centerLatE7'];
    final lngE7 = map['longitudeE7'] ?? map['lngE7'] ?? map['centerLngE7'];
    if (latE7 is num && lngE7 is num) {
      recordLatLng(latE7.toDouble() / 1e7, lngE7.toDouble() / 1e7, timestampMs);
    }
  }

  int? parseTimestamp(dynamic raw) {
    if (raw is int) return raw;
    if (raw is String && raw.isNotEmpty) {
      final asInt = int.tryParse(raw);
      if (asInt != null) return asInt;
      return DateTime.tryParse(raw)?.millisecondsSinceEpoch;
    }
    return null;
  }

  if (decoded is Map<String, dynamic>) {
    // -----------------------------------------------------------------------
    // FORMAT 1: New on-device Android Timeline export (`semanticSegments`)
    // -----------------------------------------------------------------------
    final semanticSegments = decoded['semanticSegments'];
    if (semanticSegments is List) {
      formats.add('Android Timeline (semanticSegments)');
      for (final segment in semanticSegments) {
        if (segment is! Map) continue;
        final segTime = parseTimestamp(segment['startTime']);

        // timelinePath: [{ "point": "39.92077°, 32.85411°", "time": "..." }]
        final timelinePath = segment['timelinePath'];
        if (timelinePath is List) {
          for (final entry in timelinePath) {
            if (entry is Map) {
              final ptTime = parseTimestamp(entry['time']) ?? segTime;
              recordLatLngString(entry['point'], ptTime);
            }
          }
        }

        // visit.topCandidate.placeLocation.latLng
        final visit = segment['visit'];
        if (visit is Map) {
          final topCandidate = visit['topCandidate'];
          if (topCandidate is Map) {
            final placeLoc = topCandidate['placeLocation'];
            if (placeLoc is Map) {
              recordLatLngString(placeLoc['latLng'], segTime);
            }
          }
        }

        // activity.start.latLng / activity.end.latLng / activity.parking.location.latLng
        final activity = segment['activity'];
        if (activity is Map) {
          final start = activity['start'];
          if (start is Map) {
            recordLatLngString(start['latLng'], segTime);
          }
          final end = activity['end'];
          if (end is Map) {
            recordLatLngString(
              end['latLng'],
              parseTimestamp(segment['endTime']) ?? segTime,
            );
          }
          final parking = activity['parking'];
          if (parking is Map) {
            final loc = parking['location'];
            if (loc is Map) {
              recordLatLngString(loc['latLng'], segTime);
            }
          }
        }
      }
    }

    // Optional `rawSignals` array in Android on-device Timeline exports
    final rawSignals = decoded['rawSignals'];
    if (rawSignals is List) {
      formats.add('Android Timeline (rawSignals)');
      for (final signal in rawSignals) {
        if (signal is! Map) continue;
        final position = signal['position'];
        if (position is Map) {
          final ts = parseTimestamp(position['timestamp']);
          recordLatLngString(position['LatLng'] ?? position['latLng'], ts);
        }
      }
    }

    // -----------------------------------------------------------------------
    // FORMAT 2A: Legacy Google Takeout (`locations` with E7 integers)
    // -----------------------------------------------------------------------
    final locations = decoded['locations'];
    if (locations is List) {
      formats.add('Legacy Takeout (locations)');
      for (final loc in locations) {
        if (loc is! Map) continue;
        final ts = parseTimestamp(loc['timestamp'] ?? loc['timestampMs']);
        recordE7Map(loc, ts);
      }
    }

    // -----------------------------------------------------------------------
    // FORMAT 2B: Legacy Google Takeout Semantic History (`timelineObjects`)
    // -----------------------------------------------------------------------
    final timelineObjects = decoded['timelineObjects'];
    if (timelineObjects is List) {
      formats.add('Legacy Takeout (timelineObjects)');
      for (final obj in timelineObjects) {
        if (obj is! Map) continue;

        final placeVisit = obj['placeVisit'];
        if (placeVisit is Map) {
          final ts = parseTimestamp(placeVisit['duration']?['startTimestamp']);
          recordE7Map(placeVisit, ts);
          recordE7Map(placeVisit['location'], ts);
        }

        final activitySegment = obj['activitySegment'];
        if (activitySegment is Map) {
          final ts = parseTimestamp(
            activitySegment['duration']?['startTimestamp'],
          );
          recordE7Map(activitySegment['startLocation'], ts);
          recordE7Map(activitySegment['endLocation'], ts);

          final waypointPath = activitySegment['waypointPath'];
          if (waypointPath is Map && waypointPath['waypoints'] is List) {
            for (final wp in waypointPath['waypoints'] as List) {
              recordE7Map(wp, ts);
            }
          }

          final rawPath = activitySegment['simplifiedRawPath'];
          if (rawPath is Map && rawPath['points'] is List) {
            for (final pt in rawPath['points'] as List) {
              recordE7Map(pt, ts);
            }
          }
        }
      }
    }
  } else if (decoded is List) {
    // Fallback: top-level array of coordinate objects
    formats.add('Coordinate List');
    for (final item in decoded) {
      if (item is Map) {
        if (item.containsKey('latitudeE7') || item.containsKey('latE7')) {
          recordE7Map(item);
        } else if (item['lat'] is num && item['lng'] is num) {
          recordLatLng(
            (item['lat'] as num).toDouble(),
            (item['lng'] as num).toDouble(),
          );
        } else if (item['point'] is String) {
          recordLatLngString(item['point']);
        }
      }
    }
  }

  return TimelineParseResult(
    cells: uniqueCells.values.toList(growable: false),
    rawPointsScanned: rawCount,
    detectedFormat: formats.isEmpty
        ? 'Unrecognized JSON structure'
        : formats.join(' + '),
  );
}

/// Parses coordinate strings such as:
/// - `"39.92077°, 32.85411°"`
/// - `"39.92077, 32.85411"`
/// - `"geo:39.92077,32.85411"`
(double, double)? _parseLatLngString(String raw) {
  var cleaned = raw.trim();
  if (cleaned.startsWith('geo:')) {
    cleaned = cleaned.substring(4);
  }
  cleaned = cleaned.replaceAll('°', '');
  final parts = cleaned.split(',');
  if (parts.length < 2) return null;

  final lat = double.tryParse(parts[0].trim());
  final lng = double.tryParse(parts[1].trim());
  if (lat == null || lng == null) return null;
  return (lat, lng);
}
