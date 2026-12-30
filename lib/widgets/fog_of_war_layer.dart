import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/explored_cell.dart';
import '../utils/spatial_grid.dart';

/// High-performance Fog of War map overlay using `Canvas.saveLayer` and
/// `BlendMode.clear` with soft-edged circular reveals.
///
/// Place this widget inside `FlutterMap.children` directly above `TileLayer`.
class FogOfWarLayer extends StatelessWidget {
  const FogOfWarLayer({
    super.key,
    required this.visibleCells,
    this.fogOpacity = 0.86,
    this.revealRadiusMeters = SpatialGrid.defaultRevealRadiusMeters,
    this.fogColor = const Color(0xFF070B14),
  });

  final List<ExploredCell> visibleCells;
  final double fogOpacity;
  final double revealRadiusMeters;
  final Color fogColor;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);

    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _FogOfWarPainter(
            camera: camera,
            cells: visibleCells,
            fogOpacity: fogOpacity,
            revealRadiusMeters: revealRadiusMeters,
            fogColor: fogColor,
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _FogOfWarPainter extends CustomPainter {
  _FogOfWarPainter({
    required this.camera,
    required this.cells,
    required this.fogOpacity,
    required this.revealRadiusMeters,
    required this.fogColor,
  });

  final MapCamera camera;
  final List<ExploredCell> cells;
  final double fogOpacity;
  final double revealRadiusMeters;
  final Color fogColor;

  @override
  void paint(Canvas canvas, Size size) {
    final boundsRect = Offset.zero & size;

    // 1. Open an offscreen compositing layer so BlendMode.clear punches holes
    //    only through the fog layer, revealing the map tiles underneath.
    canvas.saveLayer(boundsRect, Paint());

    // 2. Fill the viewport with dark fog.
    final fogPaint = Paint()
      ..color = fogColor.withValues(alpha: fogOpacity.clamp(0.0, 0.98))
      ..style = PaintingStyle.fill;
    canvas.drawRect(boundsRect, fogPaint);

    if (cells.isNotEmpty) {
      final metersPerPx = SpatialGrid.metersPerPixel(
        camera.center.latitude,
        camera.zoom,
      );
      final revealRadiusPx = (revealRadiusMeters / metersPerPx).clamp(
        3.5,
        280.0,
      );
      final blurSigma = (revealRadiusPx * 0.28).clamp(1.5, 18.0);
      final cullRect = boundsRect.inflate(revealRadiusPx + blurSigma + 12.0);

      final clearPaint = Paint()
        ..blendMode = BlendMode.clear
        ..style = PaintingStyle.fill
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, blurSigma);

      // Screen-space pixel bucketing prevents redundant overdraw when zoomed
      // far out with thousands of dense historical points.
      final bucketSizePx = (revealRadiusPx * 0.35).clamp(2.0, 14.0);
      final drawnBuckets = <int>{};

      for (final cell in cells) {
        final pt = camera.latLngToScreenPoint(LatLng(cell.lat, cell.lng));
        final offset = Offset(pt.x, pt.y);
        if (!cullRect.contains(offset)) continue;

        final bx = (offset.dx / bucketSizePx).round();
        final by = (offset.dy / bucketSizePx).round();
        final bucketKey = (bx << 20) ^ by;
        if (!drawnBuckets.add(bucketKey)) continue;

        canvas.drawCircle(offset, revealRadiusPx, clearPaint);
      }
    }

    // 3. Composite the punched fog layer back onto the map canvas.
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FogOfWarPainter oldDelegate) {
    return oldDelegate.camera != camera ||
        oldDelegate.cells != cells ||
        oldDelegate.fogOpacity != fogOpacity ||
        oldDelegate.revealRadiusMeters != revealRadiusMeters ||
        oldDelegate.fogColor != fogColor;
  }
}
