import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/explored_cell.dart';

/// Local SQLite persistence for explored spatial grid cells.
class DatabaseService {
  DatabaseService._();
  static final DatabaseService instance = DatabaseService._();

  static const _dbName = 'terra_unveil.db';
  static const _dbVersion = 1;
  static const _table = 'explored_cells';

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _initDatabase();
    return _db!;
  }

  Future<Database> _initDatabase() async {
    final dbPath = await getDatabasesPath();
    final fullPath = p.join(dbPath, _dbName);

    return openDatabase(
      fullPath,
      version: _dbVersion,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE $_table (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            grid_key TEXT NOT NULL UNIQUE,
            lat REAL NOT NULL,
            lng REAL NOT NULL,
            source TEXT NOT NULL,
            discovered_at INTEGER NOT NULL,
            area_km2 REAL NOT NULL
          )
        ''');

        await db.execute(
          'CREATE UNIQUE INDEX idx_explored_cells_grid_key ON $_table (grid_key)',
        );
        await db.execute(
          'CREATE INDEX idx_explored_cells_lat_lng ON $_table (lat, lng)',
        );
        await db.execute(
          'CREATE INDEX idx_explored_cells_source ON $_table (source)',
        );
      },
    );
  }

  /// Inserts a single cell, ignoring duplicates cleanly via UNIQUE `grid_key`.
  /// Returns `true` if a brand-new cell was discovered.
  Future<bool> insertCell(ExploredCell cell) async {
    final db = await database;
    final rowId = await db.insert(
      _table,
      cell.toMap(),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    return rowId > 0;
  }

  /// Batch-inserts deduplicated cells in chunks inside transactions so large
  /// Google Maps Timeline imports (tens of thousands of points) stay fast.
  Future<int> insertCellsBatch(
    List<ExploredCell> cells, {
    void Function(double progress)? onProgress,
  }) async {
    if (cells.isEmpty) return 0;

    final db = await database;
    final beforeCount = await _getTotalCount(db);
    const chunkSize = 2000;

    for (var i = 0; i < cells.length; i += chunkSize) {
      final end = (i + chunkSize > cells.length) ? cells.length : i + chunkSize;
      final chunk = cells.sublist(i, end);

      await db.transaction((txn) async {
        final batch = txn.batch();
        for (final cell in chunk) {
          batch.insert(
            _table,
            cell.toMap(),
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
        await batch.commit(noResult: true);
      });

      onProgress?.call(end / cells.length);
    }

    final afterCount = await _getTotalCount(db);
    return afterCount - beforeCount;
  }

  /// Queries only explored cells inside the visible map bounding box.
  Future<List<ExploredCell>> getCellsInBounds({
    required double south,
    required double west,
    required double north,
    required double east,
  }) async {
    final db = await database;
    final List<Map<String, Object?>> rows;

    if (west <= east) {
      rows = await db.query(
        _table,
        columns: [
          'grid_key',
          'lat',
          'lng',
          'source',
          'discovered_at',
          'area_km2',
        ],
        where: 'lat >= ? AND lat <= ? AND lng >= ? AND lng <= ?',
        whereArgs: [south, north, west, east],
      );
    } else {
      // Viewport crosses the antimeridian (±180° longitude).
      rows = await db.query(
        _table,
        columns: [
          'grid_key',
          'lat',
          'lng',
          'source',
          'discovered_at',
          'area_km2',
        ],
        where: 'lat >= ? AND lat <= ? AND (lng >= ? OR lng <= ?)',
        whereArgs: [south, north, west, east],
      );
    }

    return rows.map(ExploredCell.fromMap).toList(growable: false);
  }

  /// Returns aggregated exploration statistics in a single indexed SQL query.
  Future<ExplorationStats> getStats() async {
    final db = await database;
    final result = await db.rawQuery('''
      SELECT
        COUNT(*) AS total_cells,
        COALESCE(SUM(area_km2), 0.0) AS total_area_km2,
        COALESCE(SUM(CASE WHEN source = 'live' THEN 1 ELSE 0 END), 0) AS live_cells,
        COALESCE(SUM(CASE WHEN source = 'imported' THEN 1 ELSE 0 END), 0) AS imported_cells
      FROM $_table
    ''');

    if (result.isEmpty) return ExplorationStats.empty;
    final row = result.first;
    return ExplorationStats(
      totalCells: (row['total_cells'] as num?)?.toInt() ?? 0,
      liveCells: (row['live_cells'] as num?)?.toInt() ?? 0,
      importedCells: (row['imported_cells'] as num?)?.toInt() ?? 0,
      exploredAreaKm2: (row['total_area_km2'] as num?)?.toDouble() ?? 0.0,
    );
  }

  /// Deletes all explored cells (used if user resets progress from Settings).
  Future<void> clearAll() async {
    final db = await database;
    await db.delete(_table);
  }

  Future<int> _getTotalCount(Database db) async {
    final result = await db.rawQuery('SELECT COUNT(*) AS cnt FROM $_table');
    return (result.first['cnt'] as num?)?.toInt() ?? 0;
  }
}
