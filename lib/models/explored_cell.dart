import 'dart:math' as math;

enum PointSource {
  live('live'),
  imported('imported');

  const PointSource(this.value);
  final String value;

  static PointSource fromValue(String raw) {
    return raw == 'imported' ? PointSource.imported : PointSource.live;
  }
}

class ExploredCell {
  const ExploredCell({
    required this.gridKey,
    required this.lat,
    required this.lng,
    required this.source,
    required this.discoveredAt,
    required this.areaKm2,
  });

  final String gridKey;
  final double lat;
  final double lng;
  final PointSource source;
  final int discoveredAt;
  final double areaKm2;

  Map<String, Object?> toMap() {
    return {
      'grid_key': gridKey,
      'lat': lat,
      'lng': lng,
      'source': source.value,
      'discovered_at': discoveredAt,
      'area_km2': areaKm2,
    };
  }

  factory ExploredCell.fromMap(Map<String, Object?> map) {
    return ExploredCell(
      gridKey: map['grid_key'] as String,
      lat: (map['lat'] as num).toDouble(),
      lng: (map['lng'] as num).toDouble(),
      source: PointSource.fromValue(map['source'] as String? ?? 'live'),
      discoveredAt: (map['discovered_at'] as num?)?.toInt() ?? 0,
      areaKm2: (map['area_km2'] as num?)?.toDouble() ?? 0.0006,
    );
  }
}

class ExplorationStats {
  const ExplorationStats({
    required this.totalCells,
    required this.liveCells,
    required this.importedCells,
    required this.exploredAreaKm2,
  });

  static const empty = ExplorationStats(
    totalCells: 0,
    liveCells: 0,
    importedCells: 0,
    exploredAreaKm2: 0.0,
  );

  final int totalCells;
  final int liveCells;
  final int importedCells;
  final double exploredAreaKm2;

  /// 1 XP = 0.001 km² (1,000 m² of explored terrain).
  double get totalXp => exploredAreaKm2 * 1000.0;

  /// Smooth quadratic progression:
  /// Level 1: 0–25 XP, Level 2: 25–100 XP, Level 3: 100–225 XP, ...
  int get level => math.sqrt(totalXp / 25.0).floor() + 1;

  double get currentLevelFloorXp => 25.0 * (level - 1) * (level - 1);
  double get nextLevelThresholdXp => 25.0 * level * level;

  double get xpIntoCurrentLevel =>
      (totalXp - currentLevelFloorXp).clamp(0.0, double.infinity);

  double get xpSpanForCurrentLevel =>
      (nextLevelThresholdXp - currentLevelFloorXp).clamp(1.0, double.infinity);

  double get levelProgress =>
      (xpIntoCurrentLevel / xpSpanForCurrentLevel).clamp(0.0, 1.0);

  String get explorerRank {
    if (level >= 40) return 'World Unveil Legend';
    if (level >= 25) return 'Grand Cartographer';
    if (level >= 15) return 'Horizon Pathfinder';
    if (level >= 9) return 'Seasoned Wayfarer';
    if (level >= 5) return 'Trailblazer';
    if (level >= 2) return 'Field Scout';
    return 'Novice Explorer';
  }
}
