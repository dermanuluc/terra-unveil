import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:terra_unveil/models/explored_cell.dart';
import 'package:terra_unveil/services/timeline_parser.dart';
import 'package:terra_unveil/utils/spatial_grid.dart';

void main() {
  group('SpatialGrid', () {
    test('snaps nearby GPS points to the same ~28m grid cell', () {
      final a = SpatialGrid.snap(
        lat: 39.92077,
        lng: 32.85411,
        source: PointSource.live,
      );
      final b = SpatialGrid.snap(
        lat: 39.92080,
        lng: 32.85413,
        source: PointSource.live,
      );
      expect(a.gridKey, equals(b.gridKey));
      expect(a.areaKm2, greaterThan(0.0));
    });

    test('rejects invalid and (0,0) coordinates', () {
      expect(SpatialGrid.isValidCoordinate(0.0, 0.0), isFalse);
      expect(SpatialGrid.isValidCoordinate(95.0, 10.0), isFalse);
      expect(SpatialGrid.isValidCoordinate(39.92077, 32.85411), isTrue);
    });
  });

  group('TimelineParser', () {
    test('parses new on-device Android semanticSegments format', () async {
      final sampleJson = jsonEncode({
        'semanticSegments': [
          {
            'startTime': '2025-06-01T10:00:00Z',
            'endTime': '2025-06-01T11:00:00Z',
            'timelinePath': [
              {'point': '39.92077°, 32.85411°', 'time': '2025-06-01T10:05:00Z'},
              {'point': '39.92500°, 32.86000°', 'time': '2025-06-01T10:15:00Z'},
            ],
            'visit': {
              'topCandidate': {
                'placeLocation': {'latLng': '39.93000°, 32.86500°'},
              },
            },
            'activity': {
              'start': {'latLng': '39.93500°, 32.87000°'},
              'end': {'latLng': '39.94000°, 32.87500°'},
            },
          },
        ],
      });

      final result = await TimelineParser.parseJsonString(sampleJson);
      expect(result.rawPointsScanned, 5);
      expect(result.cells.length, 5);
      expect(result.detectedFormat, contains('semanticSegments'));
    });

    test(
      'parses legacy Google Takeout locations and timelineObjects',
      () async {
        final sampleJson = jsonEncode({
          'locations': [
            {
              'latitudeE7': 410082376,
              'longitudeE7': 289783589,
              'timestamp': '2024-03-10T12:00:00Z',
            },
          ],
          'timelineObjects': [
            {
              'placeVisit': {
                'location': {'latitudeE7': 410150000, 'longitudeE7': 289850000},
              },
            },
            {
              'activitySegment': {
                'startLocation': {
                  'latitudeE7': 410200000,
                  'longitudeE7': 289900000,
                },
                'endLocation': {
                  'latitudeE7': 410250000,
                  'longitudeE7': 289950000,
                },
              },
            },
          ],
        });

        final result = await TimelineParser.parseJsonString(sampleJson);
        expect(result.rawPointsScanned, 4);
        expect(result.cells.length, 4);
        expect(result.detectedFormat, contains('locations'));
        expect(result.detectedFormat, contains('timelineObjects'));
      },
    );
  });
}
