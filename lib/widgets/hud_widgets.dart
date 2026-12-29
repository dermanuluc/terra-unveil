import 'dart:ui';

import 'package:flutter/material.dart';

import '../models/explored_cell.dart';

/// Translucent dark glassmorphic container for floating HUD elements.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.borderRadius = 20,
    this.borderColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: const Color(0xC20C1322),
            borderRadius: BorderRadius.circular(borderRadius),
            border: Border.all(
              color: borderColor ?? Colors.white.withValues(alpha: 0.12),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Top floating HUD displaying Explorer Level, XP bar, explored km², and cell count.
class TopExplorerHud extends StatelessWidget {
  const TopExplorerHud({
    super.key,
    required this.stats,
    required this.isTracking,
    required this.onOpenStats,
  });

  final ExplorationStats stats;
  final bool isTracking;
  final VoidCallback onOpenStats;

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF00E5A0);

    return GestureDetector(
      onTap: onOpenStats,
      child: GlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        borderRadius: 22,
        borderColor: isTracking
            ? accent.withValues(alpha: 0.45)
            : Colors.white.withValues(alpha: 0.12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                // Level badge
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF00E5A0), Color(0xFF00B8D4)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'LV ${stats.level}',
                    style: const TextStyle(
                      color: Color(0xFF06111B),
                      fontWeight: FontWeight.w900,
                      fontSize: 13,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                // Rank & XP progress
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              stats.explorerRank,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            '${stats.xpIntoCurrentLevel.toStringAsFixed(0)} / ${stats.xpSpanForCurrentLevel.toStringAsFixed(0)} XP',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.65),
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: stats.levelProgress,
                          minHeight: 6,
                          backgroundColor: Colors.white.withValues(alpha: 0.12),
                          valueColor: const AlwaysStoppedAnimation<Color>(
                            accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.tune_rounded,
                  color: Colors.white.withValues(alpha: 0.7),
                  size: 20,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _MiniStatPill(
                    icon: Icons.public_rounded,
                    label: 'EXPLORED AREA',
                    value: formatArea(stats.exploredAreaKm2),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _MiniStatPill(
                    icon: Icons.hexagon_outlined,
                    label: 'DISCOVERED SPOTS',
                    value: formatCount(stats.totalCells),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniStatPill extends StatelessWidget {
  const _MiniStatPill({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: const Color(0xFF00E5A0)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.55),
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                  ),
                ),
                Text(
                  value,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Pulsing Live GPS Tracking ON/OFF button.
class PulsingTrackingButton extends StatefulWidget {
  const PulsingTrackingButton({
    super.key,
    required this.isTracking,
    required this.onPressed,
  });

  final bool isTracking;
  final VoidCallback onPressed;

  @override
  State<PulsingTrackingButton> createState() => _PulsingTrackingButtonState();
}

class _PulsingTrackingButtonState extends State<PulsingTrackingButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const activeColor = Color(0xFF00E5A0);

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final glowAlpha = widget.isTracking
            ? (0.25 + 0.35 * _controller.value)
            : 0.0;
        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            boxShadow: widget.isTracking
                ? [
                    BoxShadow(
                      color: activeColor.withValues(alpha: glowAlpha),
                      blurRadius: 22,
                      spreadRadius: 2,
                    ),
                  ]
                : null,
          ),
          child: child,
        );
      },
      child: Material(
        color: widget.isTracking ? activeColor : const Color(0xD910192B),
        borderRadius: BorderRadius.circular(28),
        elevation: 6,
        child: InkWell(
          onTap: widget.onPressed,
          borderRadius: BorderRadius.circular(28),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: widget.isTracking
                    ? activeColor
                    : Colors.white.withValues(alpha: 0.16),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  widget.isTracking
                      ? Icons.sensors_rounded
                      : Icons.play_arrow_rounded,
                  color: widget.isTracking
                      ? const Color(0xFF06111B)
                      : activeColor,
                  size: 22,
                ),
                const SizedBox(width: 8),
                Text(
                  widget.isTracking ? 'TRACKING ON' : 'LIVE TRACKING',
                  style: TextStyle(
                    color: widget.isTracking
                        ? const Color(0xFF06111B)
                        : Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    letterSpacing: 0.6,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Bottom sheet displaying detailed stats (live vs imported) and fog settings.
class StatsSettingsSheet extends StatefulWidget {
  const StatsSettingsSheet({
    super.key,
    required this.stats,
    required this.fogOpacity,
    required this.onFogOpacityChanged,
    required this.onImportPressed,
    required this.onResetPressed,
  });

  final ExplorationStats stats;
  final double fogOpacity;
  final ValueChanged<double> onFogOpacityChanged;
  final VoidCallback onImportPressed;
  final VoidCallback onResetPressed;

  @override
  State<StatsSettingsSheet> createState() => _StatsSettingsSheetState();
}

class _StatsSettingsSheetState extends State<StatsSettingsSheet> {
  late double _opacity;

  @override
  void initState() {
    super.initState();
    _opacity = widget.fogOpacity;
  }

  @override
  Widget build(BuildContext context) {
    final stats = widget.stats;
    final total = stats.totalCells == 0 ? 1 : stats.totalCells;
    final liveRatio = stats.liveCells / total;

    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF0D1424),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: Color(0x22FFFFFF))),
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              const Icon(Icons.explore_rounded, color: Color(0xFF00E5A0)),
              const SizedBox(width: 10),
              const Text(
                'TerraUnveil Stats & Settings',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          // Live vs Imported Breakdown
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'DISCOVERY BREAKDOWN',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.55),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _BreakdownTile(
                        color: const Color(0xFF00E5A0),
                        label: 'Live Tracked',
                        value: formatCount(stats.liveCells),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _BreakdownTile(
                        color: const Color(0xFF38BDF8),
                        label: 'Imported History',
                        value: formatCount(stats.importedCells),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: SizedBox(
                    height: 8,
                    child: Row(
                      children: [
                        if (stats.liveCells > 0)
                          Expanded(
                            flex: (liveRatio * 1000).round().clamp(1, 1000),
                            child: Container(color: const Color(0xFF00E5A0)),
                          ),
                        if (stats.importedCells > 0)
                          Expanded(
                            flex: ((1 - liveRatio) * 1000).round().clamp(
                              1,
                              1000,
                            ),
                            child: Container(color: const Color(0xFF38BDF8)),
                          ),
                        if (stats.totalCells == 0)
                          Expanded(
                            child: Container(
                              color: Colors.white.withValues(alpha: 0.12),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          // Fog Opacity Slider
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Fog of War Opacity',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
              Text(
                '${(_opacity * 100).round()}%',
                style: const TextStyle(
                  color: Color(0xFF00E5A0),
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
              ),
            ],
          ),
          Slider(
            value: _opacity,
            min: 0.35,
            max: 0.96,
            activeColor: const Color(0xFF00E5A0),
            inactiveColor: Colors.white.withValues(alpha: 0.15),
            onChanged: (value) {
              setState(() => _opacity = value);
              widget.onFogOpacityChanged(value);
            },
          ),
          const SizedBox(height: 10),
          // Action Buttons
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    widget.onImportPressed();
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF1D4ED8),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.upload_file_rounded, size: 18),
                  label: const Text('Import Timeline JSON'),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onResetPressed();
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFF87171),
                  side: const BorderSide(color: Color(0x55F87171)),
                  padding: const EdgeInsets.symmetric(
                    vertical: 14,
                    horizontal: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('Reset'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BreakdownTile extends StatelessWidget {
  const _BreakdownTile({
    required this.color,
    required this.label,
    required this.value,
  });

  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.65),
                fontSize: 11,
              ),
            ),
            Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 16,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

String formatArea(double km2) {
  if (km2 < 0.01) {
    final m2 = (km2 * 1000000).round();
    return '${formatCount(m2)} m²';
  }
  if (km2 < 10) {
    return '${km2.toStringAsFixed(2)} km²';
  }
  return '${km2.toStringAsFixed(1)} km²';
}

String formatCount(int value) {
  final str = value.toString();
  final buf = StringBuffer();
  for (var i = 0; i < str.length; i++) {
    final fromRight = str.length - i;
    if (i > 0 && fromRight % 3 == 0) {
      buf.write(',');
    }
    buf.write(str[i]);
  }
  return buf.toString();
}
