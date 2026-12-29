import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/explored_cell.dart';
import '../services/database_service.dart';
import '../services/location_tracking_service.dart';
import '../services/timeline_parser.dart';
import '../utils/spatial_grid.dart';
import '../widgets/fog_of_war_layer.dart';
import '../widgets/hud_widgets.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  static const _prefFogOpacity = 'fog_opacity';
  static const _defaultCenter = LatLng(39.92077, 32.85411);

  final MapController _mapController = MapController();

  List<ExploredCell> _visibleCells = const [];
  ExplorationStats _stats = ExplorationStats.empty;
  LatLng? _currentPosition;

  double _fogOpacity = 0.86;
  bool _isTracking = false;
  bool _mapReady = false;

  bool _isImporting = false;
  String _importStatus = '';
  double? _importProgress;

  Timer? _viewportDebounce;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  @override
  void dispose() {
    _viewportDebounce?.cancel();
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    final prefs = await SharedPreferences.getInstance();
    final savedOpacity = prefs.getDouble(_prefFogOpacity);
    final stats = await DatabaseService.instance.getStats();

    if (!mounted) return;
    setState(() {
      if (savedOpacity != null) {
        _fogOpacity = savedOpacity.clamp(0.35, 0.96);
      }
      _stats = stats;
    });

    if (_mapReady) {
      await _loadVisibleCells();
    }

    // Try to locate the user quietly on startup without blocking UI.
    final pos = await LocationTrackingService.instance.getCurrentPosition();
    if (pos != null && mounted) {
      final latLng = LatLng(pos.latitude, pos.longitude);
      setState(() => _currentPosition = latLng);
      if (_mapReady) {
        _mapController.move(latLng, 15.0);
        await _loadVisibleCells();
      }
    }
  }

  void _onMapPositionChanged(MapCamera camera, bool hasGesture) {
    _viewportDebounce?.cancel();
    _viewportDebounce = Timer(const Duration(milliseconds: 120), () {
      _loadVisibleCells();
    });
  }

  Future<void> _loadVisibleCells() async {
    if (!_mapReady || !mounted) return;

    final bounds = _mapController.camera.visibleBounds;
    // Pad the query slightly beyond the visible viewport so fog edges stay smooth
    // while panning.
    final latPad = (bounds.north - bounds.south).abs() * 0.25 + 0.002;
    final lngPad = (bounds.east - bounds.west).abs() * 0.25 + 0.002;

    final south = (bounds.south - latPad).clamp(-85.0511, 85.0511);
    final north = (bounds.north + latPad).clamp(-85.0511, 85.0511);
    final west = (bounds.west - lngPad).clamp(-180.0, 180.0);
    final east = (bounds.east + lngPad).clamp(-180.0, 180.0);

    final cells = await DatabaseService.instance.getCellsInBounds(
      south: south,
      west: west,
      north: north,
      east: east,
    );

    if (!mounted) return;
    setState(() => _visibleCells = cells);
  }

  Future<void> _refreshStatsAndFog() async {
    final stats = await DatabaseService.instance.getStats();
    if (!mounted) return;
    setState(() => _stats = stats);
    await _loadVisibleCells();
  }

  Future<void> _toggleLiveTracking() async {
    if (_isTracking) {
      await LocationTrackingService.instance.stopTracking();
      if (!mounted) return;
      setState(() => _isTracking = false);
      _showSnackBar('Live GPS tracking paused.');
      return;
    }

    final result = await LocationTrackingService.instance.startTracking(
      onPosition: _handleLivePosition,
      onError: (err) {
        if (mounted) {
          _showSnackBar('GPS error: $err', isError: true);
        }
      },
    );

    if (!mounted) return;

    if (!result.granted) {
      _showSnackBar(
        result.message ?? 'Location permission denied.',
        isError: true,
        actionLabel: result.permanentlyDenied ? 'Settings' : null,
        onAction: result.permanentlyDenied ? openAppSettings : null,
      );
      return;
    }

    setState(() => _isTracking = true);
    _showSnackBar(
      result.message ??
          'Live GPS tracking active — background recording enabled.',
    );

    // Immediately record and center on the current position.
    final current = await LocationTrackingService.instance.getCurrentPosition();
    if (current != null && mounted) {
      await _handleLivePosition(current);
      if (_mapReady) {
        _mapController.move(LatLng(current.latitude, current.longitude), 16.0);
      }
    }
  }

  Future<void> _handleLivePosition(Position position) async {
    final lat = position.latitude;
    final lng = position.longitude;
    if (!SpatialGrid.isValidCoordinate(lat, lng)) return;

    final latLng = LatLng(lat, lng);
    if (mounted) {
      setState(() => _currentPosition = latLng);
    }

    final cell = SpatialGrid.snap(
      lat: lat,
      lng: lng,
      source: PointSource.live,
      discoveredAt: position.timestamp.millisecondsSinceEpoch,
    );

    final isNew = await DatabaseService.instance.insertCell(cell);
    if (isNew) {
      await _refreshStatsAndFog();
    }
  }

  Future<void> _recenterOnUser() async {
    final pos = await LocationTrackingService.instance.getCurrentPosition();
    if (!mounted) return;

    if (pos == null) {
      _showSnackBar(
        'Could not acquire GPS fix. Check location permissions and GPS.',
        isError: true,
      );
      return;
    }

    final latLng = LatLng(pos.latitude, pos.longitude);
    setState(() => _currentPosition = latLng);
    if (_mapReady) {
      _mapController.move(latLng, 16.0);
      await _loadVisibleCells();
    }
  }

  Future<void> _importGoogleMapsTimeline() async {
    if (_isImporting) return;

    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['json'],
        withData: false,
      );

      if (picked == null || picked.files.isEmpty) return;
      final filePath = picked.files.single.path;
      if (filePath == null) {
        _showSnackBar('Unable to read the selected file path.', isError: true);
        return;
      }

      setState(() {
        _isImporting = true;
        _importProgress = null;
        _importStatus = 'Parsing Google Maps Timeline in background...';
      });

      final parseResult = await TimelineParser.parseFile(filePath);

      if (!mounted) return;

      if (parseResult.cells.isEmpty) {
        setState(() => _isImporting = false);
        _showSnackBar(
          'No valid GPS coordinates found (${parseResult.detectedFormat}).',
          isError: true,
        );
        return;
      }

      setState(() {
        _importStatus =
            'Saving ${formatCount(parseResult.cells.length)} unique spots...';
        _importProgress = 0.0;
      });

      final insertedCount = await DatabaseService.instance.insertCellsBatch(
        parseResult.cells,
        onProgress: (progress) {
          if (!mounted) return;
          setState(() => _importProgress = progress);
        },
      );

      await _refreshStatsAndFog();

      if (!mounted) return;
      setState(() => _isImporting = false);

      // Jump camera to the latest imported cell so the user immediately sees
      // their unveiled territory.
      if (_mapReady && parseResult.cells.isNotEmpty) {
        final target = parseResult.cells.last;
        _mapController.move(LatLng(target.lat, target.lng), 13.5);
        await _loadVisibleCells();
      }

      _showSnackBar(
        'Imported ${formatCount(insertedCount)} new spots from '
        '${formatCount(parseResult.rawPointsScanned)} raw points '
        '(${parseResult.detectedFormat}).',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isImporting = false);
      _showSnackBar('Import failed: $e', isError: true);
    }
  }

  Future<void> _updateFogOpacity(double value) async {
    setState(() => _fogOpacity = value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_prefFogOpacity, value);
  }

  void _openStatsSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => StatsSettingsSheet(
        stats: _stats,
        fogOpacity: _fogOpacity,
        onFogOpacityChanged: _updateFogOpacity,
        onImportPressed: _importGoogleMapsTimeline,
        onResetPressed: _confirmResetData,
      ),
    );
  }

  Future<void> _confirmResetData() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF10192B),
        title: const Text('Reset All Exploration Data?'),
        content: const Text(
          'This will permanently clear all live-tracked and imported cells from local storage.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await DatabaseService.instance.clearAll();
      await _refreshStatsAndFog();
      if (mounted) {
        _showSnackBar('Exploration progress cleared.');
      }
    }
  }

  void _showSnackBar(
    String message, {
    bool isError = false,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(color: Colors.white)),
        backgroundColor: isError
            ? const Color(0xFF991B1B)
            : const Color(0xFF11223A),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        action: (actionLabel != null && onAction != null)
            ? SnackBarAction(
                label: actionLabel,
                textColor: const Color(0xFF00E5A0),
                onPressed: onAction,
              )
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF070B14),
      body: Stack(
        children: [
          // 1. Full-screen Dark OpenStreetMap + Custom Fog of War Layer
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _currentPosition ?? _defaultCenter,
              initialZoom: 13.5,
              minZoom: 2.5,
              maxZoom: 19.0,
              backgroundColor: const Color(0xFF070B14),
              onMapReady: () {
                _mapReady = true;
                _loadVisibleCells();
              },
              onPositionChanged: _onMapPositionChanged,
            ),
            children: [
              // Sleek dark-themed OpenStreetMap tiles (no API key required)
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.terraunveil.terra_unveil',
                maxNativeZoom: 19,
                tileBuilder: (context, tileWidget, tile) {
                  return ColorFiltered(
                    colorFilter: const ColorFilter.matrix(<double>[
                      -0.85,
                      0,
                      0,
                      0,
                      230,
                      0,
                      -0.82,
                      0,
                      0,
                      235,
                      0,
                      0,
                      -0.75,
                      0,
                      245,
                      0,
                      0,
                      0,
                      1,
                      0,
                    ]),
                    child: tileWidget,
                  );
                },
              ),

              // High-performance Canvas.saveLayer + BlendMode.clear Fog Layer
              FogOfWarLayer(
                visibleCells: _visibleCells,
                fogOpacity: _fogOpacity,
                revealRadiusMeters: SpatialGrid.defaultRevealRadiusMeters,
              ),

              // Current user GPS indicator
              if (_currentPosition != null)
                MarkerLayer(
                  markers: [
                    Marker(
                      point: _currentPosition!,
                      width: 34,
                      height: 34,
                      child: Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFF00E5A0)
                              .withValues(alpha: 0.22),
                          border: Border.all(
                            color: const Color(0xFF00E5A0),
                            width: 2,
                          ),
                        ),
                        child: Center(
                          child: Container(
                            width: 12,
                            height: 12,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: Color(0xFF00E5A0),
                              boxShadow: [
                                BoxShadow(
                                  color: Color(0xAA00E5A0),
                                  blurRadius: 8,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),

          // 2. Top Floating Glassmorphic Explorer HUD
          Positioned(
            top: MediaQuery.of(context).padding.top + 12,
            left: 14,
            right: 14,
            child: TopExplorerHud(
              stats: _stats,
              isTracking: _isTracking,
              onOpenStats: _openStatsSheet,
            ),
          ),

          // 3. Bottom Action Controls (Import JSON, Live Tracking Toggle, Recenter)
          Positioned(
            bottom: MediaQuery.of(context).padding.bottom + 20,
            left: 16,
            right: 16,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                // Import Google Maps History button
                _FloatingIconButton(
                  icon: Icons.upload_file_rounded,
                  tooltip: 'Import Google Maps History (.json)',
                  onPressed: _importGoogleMapsTimeline,
                ),

                // Primary Live GPS Tracking Toggle
                PulsingTrackingButton(
                  isTracking: _isTracking,
                  onPressed: _toggleLiveTracking,
                ),

                // Recenter & Stats column
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _FloatingIconButton(
                      icon: Icons.bar_chart_rounded,
                      tooltip: 'Stats & Fog Settings',
                      onPressed: _openStatsSheet,
                    ),
                    const SizedBox(height: 10),
                    _FloatingIconButton(
                      icon: Icons.my_location_rounded,
                      tooltip: 'Recenter on GPS location',
                      onPressed: _recenterOnUser,
                    ),
                  ],
                ),
              ],
            ),
          ),

          // 4. Non-blocking Background Isolate Import Progress Overlay
          if (_isImporting)
            Positioned.fill(
              child: Container(
                color: Colors.black.withValues(alpha: 0.65),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: GlassCard(
                      padding: const EdgeInsets.all(22),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircularProgressIndicator(
                            color: Color(0xFF00E5A0),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            _importStatus,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                          if (_importProgress != null) ...[
                            const SizedBox(height: 14),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(99),
                              child: LinearProgressIndicator(
                                value: _importProgress,
                                minHeight: 7,
                                backgroundColor: Colors.white.withValues(
                                  alpha: 0.14,
                                ),
                                valueColor: const AlwaysStoppedAnimation<Color>(
                                  Color(0xFF00E5A0),
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${(_importProgress! * 100).round()}%',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.7),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _FloatingIconButton extends StatelessWidget {
  const _FloatingIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: const Color(0xD910192B),
        shape: const CircleBorder(),
        elevation: 6,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
            ),
            child: Icon(icon, color: Colors.white, size: 22),
          ),
        ),
      ),
    );
  }
}
