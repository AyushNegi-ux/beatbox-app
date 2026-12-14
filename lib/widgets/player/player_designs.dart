/*
 *     Copyright (C) 2026 Valeri Gokadze & OpenTune contributors
 *
 *     BeatBox is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     BeatBox is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 */

import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:beatbox/main.dart';
import 'package:beatbox/models/position_data.dart';
import 'package:beatbox/widgets/song_artwork.dart';
import 'package:material_ui/material_ui.dart';

/// Smooth directional cover transition matching OpenTune's `CoverSwap`.
class CoverSwapTransition extends StatefulWidget {
  const CoverSwapTransition({
    required this.mediaKey,
    required this.queueIndex,
    required this.animate,
    required this.child,
    super.key,
  });

  final Object mediaKey;
  final int queueIndex;
  final bool animate;
  final Widget child;

  @override
  State<CoverSwapTransition> createState() => _CoverSwapTransitionState();
}

class _CoverSwapTransitionState extends State<CoverSwapTransition> {
  int _lastIndex = 0;
  bool _forward = true;

  @override
  void initState() {
    super.initState();
    _lastIndex = widget.queueIndex;
  }

  @override
  void didUpdateWidget(CoverSwapTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.queueIndex != _lastIndex) {
      _forward = widget.queueIndex >= _lastIndex;
      _lastIndex = widget.queueIndex;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.animate) {
      return widget.child;
    }

    final dir = _forward ? 1 : -1;

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 440),
      reverseDuration: const Duration(milliseconds: 320),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        final isIncoming = child.key == ValueKey(widget.mediaKey);
        final offsetTween = Tween<Offset>(
          begin: Offset(isIncoming ? dir * 0.24 : -dir * 0.24, 0),
          end: Offset.zero,
        );
        final scaleTween = Tween<double>(begin: 0.9, end: 1);

        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: animation.drive(offsetTween),
            child: ScaleTransition(
              scale: animation.drive(scaleTween),
              child: child,
            ),
          ),
        );
      },
      child: KeyedSubtree(key: ValueKey(widget.mediaKey), child: widget.child),
    );
  }
}

/// Slow breathing zoom and pan motion (`livingArt`) matching OpenTune's `Motion.kt`.
class LivingArtMotion extends StatefulWidget {
  const LivingArtMotion({
    required this.isPlaying,
    required this.enabled,
    required this.child,
    super.key,
  });

  final bool isPlaying;
  final bool enabled;
  final Widget child;

  @override
  State<LivingArtMotion> createState() => _LivingArtMotionState();
}

class _LivingArtMotionState extends State<LivingArtMotion>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  double _time = 0;
  double _amount = 0;
  Duration _lastElapsed = Duration.zero;

  @override
  void initState() {
    super.initState();
    _amount = widget.isPlaying && widget.enabled ? 1 : 0;
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(days: 1),
    )..addListener(_tick);
    if (widget.enabled && widget.isPlaying) {
      unawaited(_controller.forward());
    }
  }

  @override
  void didUpdateWidget(LivingArtMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    final shouldRun = widget.enabled && widget.isPlaying;
    if (shouldRun && !_controller.isAnimating) {
      _lastElapsed = Duration.zero;
      unawaited(_controller.forward());
    }
  }

  void _tick() {
    final elapsed = _controller.lastElapsedDuration ?? Duration.zero;
    final rawDt = _lastElapsed == Duration.zero
        ? 0.016
        : (elapsed - _lastElapsed).inMicroseconds / 1000000;
    _lastElapsed = elapsed;
    final dt = rawDt.clamp(0, 0.05).toDouble();

    final targetAmount = (widget.enabled && widget.isPlaying) ? 1 : 0;
    _amount += (targetAmount - _amount) * math.min(1, dt * 2.2);
    if (widget.enabled && widget.isPlaying) {
      _time += dt;
    } else if (_amount <= 0.01) {
      _amount = 0;
      _controller.stop();
    }
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || _amount <= 0.001) {
      return widget.child;
    }

    final zoom = 0.065 + 0.03 * math.sin(_time * 0.21);
    final scale = 1 + zoom * _amount;
    final room = zoom * 0.42 * _amount;
    final dx =
        120 *
        room *
        (0.7 * math.sin(_time * 0.13) + 0.3 * math.sin(_time * 0.31 + 1.3));
    final dy =
        120 *
        room *
        (0.7 * math.cos(_time * 0.11) + 0.3 * math.sin(_time * 0.27 + 0.4));

    return Transform.translate(
      offset: Offset(dx, dy),
      child: Transform.scale(scale: scale, child: widget.child),
    );
  }
}

/// Spinning vinyl disc artwork style.
class VinylArtworkView extends StatefulWidget {
  const VinylArtworkView({
    required this.metadata,
    required this.size,
    required this.isPlaying,
    required this.animate,
    super.key,
  });

  final MediaItem metadata;
  final double size;
  final bool isPlaying;
  final bool animate;

  @override
  State<VinylArtworkView> createState() => _VinylArtworkViewState();
}

class _VinylArtworkViewState extends State<VinylArtworkView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin;

  @override
  void initState() {
    super.initState();
    _spin = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 7),
    );
    if (widget.isPlaying && widget.animate) {
      unawaited(_spin.repeat());
    }
  }

  @override
  void didUpdateWidget(VinylArtworkView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final shouldSpin = widget.isPlaying && widget.animate;
    if (shouldSpin && !_spin.isAnimating) {
      unawaited(_spin.repeat());
    } else if (!shouldSpin && _spin.isAnimating) {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final discSize = widget.size;
    final labelSize = discSize * 0.46;

    return SizedBox(
      width: discSize,
      height: discSize,
      child: RotationTransition(
        turns: _spin,
        child: CustomPaint(
          painter: const _VinylGroovesPainter(),
          child: Center(
            child: Stack(
              alignment: Alignment.center,
              children: [
                ClipOval(
                  child: SongArtworkWidget(
                    metadata: widget.metadata,
                    size: labelSize,
                    borderRadius: labelSize / 2,
                    errorWidgetIconSize: 28,
                  ),
                ),
                Container(
                  width: discSize * 0.08,
                  height: discSize * 0.08,
                  decoration: BoxDecoration(
                    color: const Color(0xFF141416),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.35),
                      width: 1.5,
                    ),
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

class _VinylGroovesPainter extends CustomPainter {
  const _VinylGroovesPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2;

    final discPaint = Paint()
      ..shader = const RadialGradient(
        colors: [
          Color(0xFF202024),
          Color(0xFF101012),
          Color(0xFF1B1B1F),
          Color(0xFF0C0C0E),
        ],
        stops: [0.22, 0.55, 0.82, 1],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, discPaint);

    // Specular diagonal vinyl sheen.
    final sheenPaint = Paint()
      ..shader = SweepGradient(
        colors: [
          Colors.transparent,
          Colors.white.withValues(alpha: 0.14),
          Colors.transparent,
          Colors.white.withValues(alpha: 0.10),
          Colors.transparent,
        ],
        stops: const [0, 0.15, 0.35, 0.65, 1],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, sheenPaint);

    final groovePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..color = Colors.white.withValues(alpha: 0.06);
    for (var r = radius * 0.49; r < radius * 0.95; r += radius * 0.036) {
      canvas.drawCircle(center, r, groovePaint);
    }

    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = Colors.white.withValues(alpha: 0.18);
    canvas.drawCircle(center, radius - 1, rimPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Drawn cassette player design matching OpenTune's `CassettePane`.
class CassetteArtworkView extends StatefulWidget {
  const CassetteArtworkView({
    required this.metadata,
    required this.width,
    required this.isPlaying,
    required this.animate,
    super.key,
  });

  final MediaItem metadata;
  final double width;
  final bool isPlaying;
  final bool animate;

  @override
  State<CassetteArtworkView> createState() => _CassetteArtworkViewState();
}

class _CassetteArtworkViewState extends State<CassetteArtworkView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _clock;
  double _seconds = 0;
  Duration _lastElapsed = Duration.zero;

  static const _shellColor = Color(0xFF1D1B22);
  static const _labelColor = Color(0xFFF4F1EA);
  static const _inkColor = Color(0xFF16141A);

  @override
  void initState() {
    super.initState();
    _clock = AnimationController(
      vsync: this,
      duration: const Duration(days: 1),
    )..addListener(_tick);
    if (widget.isPlaying && widget.animate) {
      unawaited(_clock.forward());
    }
  }

  @override
  void didUpdateWidget(CassetteArtworkView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final shouldRun = widget.isPlaying && widget.animate;
    if (shouldRun && !_clock.isAnimating) {
      _lastElapsed = Duration.zero;
      unawaited(_clock.forward());
    } else if (!shouldRun && _clock.isAnimating) {
      _clock.stop();
    }
  }

  void _tick() {
    final elapsed = _clock.lastElapsedDuration ?? Duration.zero;
    final rawDt = _lastElapsed == Duration.zero
        ? 0.016
        : (elapsed - _lastElapsed).inMicroseconds / 1000000;
    _lastElapsed = elapsed;
    _seconds += rawDt.clamp(0, 0.05);
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final w = widget.width;
    final h = w / 1.58;

    return StreamBuilder<PositionData>(
      stream: audioHandler.positionDataStream,
      initialData: audioHandler.currentPositionData,
      builder: (context, snapshot) {
        final data = snapshot.data ?? audioHandler.currentPositionData;
        final totalMs = data.duration.inMilliseconds;
        final progress = (totalMs > 0
                ? (data.position.inMilliseconds / totalMs).clamp(0, 1)
                : 0)
            .toDouble();

        return Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            color: _shellColor,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.14),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: CustomPaint(
            painter: _CassettePainter(
              progress: progress,
              seconds: _seconds,
              accent: accent,
            ),
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: EdgeInsets.fromLTRB(w * 0.075, w * 0.05, w * 0.075, 0),
                child: AspectRatio(
                  aspectRatio: 4.4,
                  child: Container(
                    decoration: BoxDecoration(
                      color: _labelColor,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.all(8),
                    child: Row(
                      children: [
                        AspectRatio(
                          aspectRatio: 1,
                          child: SongArtworkWidget(
                            metadata: widget.metadata,
                            size: h * 0.25,
                            borderRadius: 6,
                            errorWidgetIconSize: 18,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.metadata.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: _inkColor,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                              if (widget.metadata.artist != null)
                                Text(
                                  widget.metadata.artist!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: _inkColor.withValues(alpha: 0.6),
                                    fontSize: 12,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Text(
                          'A',
                          style: TextStyle(
                            color: accent,
                            fontWeight: FontWeight.w900,
                            fontSize: 20,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CassettePainter extends CustomPainter {
  const _CassettePainter({
    required this.progress,
    required this.seconds,
    required this.accent,
  });

  final double progress;
  final double seconds;
  final Color accent;

  static const _tapeColor = Color(0xFF3A2A22);
  static const _windowColor = Color(0xFF0E0D12);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final win = Size(w * 0.62, h * 0.34);
    final winTop = Offset((w - win.width) / 2, h * 0.42);
    final winRect = RRect.fromRectAndRadius(
      winTop & win,
      Radius.circular(win.height / 2),
    );
    canvas.drawRRect(winRect, Paint()..color = _windowColor);

    final cy = winTop.dy + win.height / 2;
    final left = Offset(winTop.dx + win.height / 2, cy);
    final right = Offset(winTop.dx + win.width - win.height / 2, cy);
    final hub = win.height * 0.2;
    final full = win.height * 0.47;
    final empty = hub * 1.25;
    final rLeft = empty + (full - empty) * (1 - progress);
    final rRight = empty + (full - empty) * progress;

    canvas.drawLine(
      Offset(left.dx, cy + rLeft),
      Offset(right.dx, cy + rRight),
      Paint()
        ..color = _tapeColor
        ..strokeWidth = 3,
    );

    const tapeSpeed = 1.6;
    _drawReel(canvas, left, rLeft, hub, seconds * tapeSpeed * full / rLeft);
    _drawReel(canvas, right, rRight, hub, seconds * tapeSpeed * full / rRight);

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.075, h * 0.83, w * 0.85, h * 0.03),
        Radius.circular(h * 0.02),
      ),
      Paint()..color = accent.withValues(alpha: 0.85),
    );

    final screwPaint = Paint()..color = Colors.white.withValues(alpha: 0.16);
    for (final pt in [
      Offset(w * 0.04, h * 0.06),
      Offset(w * 0.96, h * 0.06),
      Offset(w * 0.04, h * 0.94),
      Offset(w * 0.96, h * 0.94),
      Offset(w * 0.5, h * 0.93),
    ]) {
      canvas.drawCircle(pt, h * 0.018, screwPaint);
    }
  }

  void _drawReel(
    Canvas canvas,
    Offset center,
    double radius,
    double hub,
    double angleRad,
  ) {
    canvas
      ..drawCircle(center, radius, Paint()..color = _tapeColor)
      ..drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = Colors.white.withValues(alpha: 0.06),
      )
      ..drawCircle(center, hub, Paint()..color = const Color(0xFFE9E5DC));

    final spokePaint = Paint()
      ..color = _windowColor
      ..strokeWidth = hub * 0.18
      ..strokeCap = StrokeCap.round;

    for (var i = 0; i < 6; i++) {
      final a = angleRad + i * math.pi / 3;
      canvas.drawLine(
        Offset(
          center.dx + math.cos(a) * hub * 0.35,
          center.dy + math.sin(a) * hub * 0.35,
        ),
        Offset(
          center.dx + math.cos(a) * hub * 0.85,
          center.dy + math.sin(a) * hub * 0.85,
        ),
        spokePaint,
      );
    }
    canvas.drawCircle(center, hub * 0.28, Paint()..color = _windowColor);
  }

  @override
  bool shouldRepaint(_CassettePainter oldDelegate) =>
      progress != oldDelegate.progress ||
      seconds != oldDelegate.seconds ||
      accent != oldDelegate.accent;
}

/// Halo animated radial ring around circular artwork matching OpenTune's `HaloPane`.
class HaloArtworkView extends StatefulWidget {
  const HaloArtworkView({
    required this.metadata,
    required this.size,
    required this.isPlaying,
    required this.animate,
    super.key,
  });

  final MediaItem metadata;
  final double size;
  final bool isPlaying;
  final bool animate;

  @override
  State<HaloArtworkView> createState() => _HaloArtworkViewState();
}

class _HaloArtworkViewState extends State<HaloArtworkView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _clock;
  double _time = 0;
  Duration _lastElapsed = Duration.zero;

  @override
  void initState() {
    super.initState();
    _clock = AnimationController(
      vsync: this,
      duration: const Duration(days: 1),
    )..addListener(_tick);
    if (widget.isPlaying && widget.animate) {
      unawaited(_clock.forward());
    }
  }

  @override
  void didUpdateWidget(HaloArtworkView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final shouldRun = widget.isPlaying && widget.animate;
    if (shouldRun && !_clock.isAnimating) {
      _lastElapsed = Duration.zero;
      unawaited(_clock.forward());
    } else if (!shouldRun && _clock.isAnimating) {
      _clock.stop();
    }
  }

  void _tick() {
    final elapsed = _clock.lastElapsedDuration ?? Duration.zero;
    final rawDt = _lastElapsed == Duration.zero
        ? 0.016
        : (elapsed - _lastElapsed).inMicroseconds / 1000000;
    _lastElapsed = elapsed;
    _time += rawDt.clamp(0, 0.05);
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final breathe = (widget.isPlaying && widget.animate
            ? 1 + 0.014 * math.sin(_time * 3.2)
            : 1)
        .toDouble();
    final innerSize = widget.size * 0.66;

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: CustomPaint(
        painter: _HaloBarsPainter(
          time: _time,
          isPlaying: widget.isPlaying && widget.animate,
          ringColor: colorScheme.primary,
          trackColor: colorScheme.onSurface.withValues(alpha: 0.12),
        ),
        child: Center(
          child: Transform.scale(
            scale: breathe,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: colorScheme.primary.withValues(alpha: 0.25),
                    blurRadius: 22,
                  ),
                ],
              ),
              child: ClipOval(
                child: SongArtworkWidget(
                  metadata: widget.metadata,
                  size: innerSize,
                  borderRadius: innerSize / 2,
                  errorWidgetIconSize: 28,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HaloBarsPainter extends CustomPainter {
  const _HaloBarsPainter({
    required this.time,
    required this.isPlaying,
    required this.ringColor,
    required this.trackColor,
  });

  final double time;
  final bool isPlaying;
  final Color ringColor;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = size.shortestSide / 2;
    final inner = r * 0.72;
    const bars = 72;

    final trackPaint = Paint()
      ..color = trackColor
      ..strokeWidth = r * 0.022
      ..strokeCap = StrokeCap.round;

    for (var i = 0; i < bars; i++) {
      final a = i / bars * 2 * math.pi - math.pi / 2;
      final level = _haloLevel(i, time, isPlaying);
      final from = inner + r * 0.03;
      final maxTo = from + r * 0.24;
      final to = from + r * (0.04 + 0.2 * level);
      final cosA = math.cos(a);
      final sinA = math.sin(a);

      canvas
        ..drawLine(
          Offset(center.dx + cosA * from, center.dy + sinA * from),
          Offset(center.dx + cosA * maxTo, center.dy + sinA * maxTo),
          trackPaint,
        )
        ..drawLine(
          Offset(center.dx + cosA * from, center.dy + sinA * from),
          Offset(center.dx + cosA * to, center.dy + sinA * to),
          Paint()
            ..color = ringColor.withValues(alpha: 0.55 + 0.45 * level)
            ..strokeWidth = r * 0.022
            ..strokeCap = StrokeCap.round,
        );
    }
  }

  double _haloLevel(int i, double t, bool playing) {
    if (!playing) return 0.08;
    final x = i * 0.35;
    final v =
        0.5 +
        0.25 * math.sin(x + t * 2.1) +
        0.15 * math.sin(x * 2.3 - t * 3.7) +
        0.10 * math.sin(x * 5.1 + t * 6.3);
    return v.clamp(0, 1).toDouble();
  }

  @override
  bool shouldRepaint(_HaloBarsPainter oldDelegate) =>
      time != oldDelegate.time ||
      isPlaying != oldDelegate.isPlaying ||
      ringColor != oldDelegate.ringColor;
}

/// Swaying Polaroid photo card matching OpenTune's `PolaroidPane`.
class PolaroidArtworkView extends StatefulWidget {
  const PolaroidArtworkView({
    required this.metadata,
    required this.size,
    required this.isPlaying,
    required this.animate,
    super.key,
  });

  final MediaItem metadata;
  final double size;
  final bool isPlaying;
  final bool animate;

  @override
  State<PolaroidArtworkView> createState() => _PolaroidArtworkViewState();
}

class _PolaroidArtworkViewState extends State<PolaroidArtworkView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _clock;
  double _time = 0;
  Duration _lastElapsed = Duration.zero;

  static const _paperColor = Color(0xFFFAF8F3);
  static const _inkColor = Color(0xFF16141A);

  @override
  void initState() {
    super.initState();
    _clock = AnimationController(
      vsync: this,
      duration: const Duration(days: 1),
    )..addListener(_tick);
    if (widget.isPlaying && widget.animate) {
      unawaited(_clock.forward());
    }
  }

  @override
  void didUpdateWidget(PolaroidArtworkView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final shouldRun = widget.isPlaying && widget.animate;
    if (shouldRun && !_clock.isAnimating) {
      _lastElapsed = Duration.zero;
      unawaited(_clock.forward());
    } else if (!shouldRun && _clock.isAnimating) {
      _clock.stop();
    }
  }

  void _tick() {
    final elapsed = _clock.lastElapsedDuration ?? Duration.zero;
    final rawDt = _lastElapsed == Duration.zero
        ? 0.016
        : (elapsed - _lastElapsed).inMicroseconds / 1000000;
    _lastElapsed = elapsed;
    _time += rawDt.clamp(0, 0.05);
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final angle = widget.isPlaying && widget.animate
        ? -0.044 + 0.028 * math.sin(_time * 0.9)
        : -0.044;
    final cardWidth = widget.size * 0.86;
    final innerArt = cardWidth - 26;

    return Transform.rotate(
      angle: angle,
      child: Container(
        width: cardWidth,
        padding: const EdgeInsets.fromLTRB(13, 13, 13, 12),
        decoration: BoxDecoration(
          color: _paperColor,
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.32),
              blurRadius: 24,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SongArtworkWidget(
              metadata: widget.metadata,
              size: innerArt,
              borderRadius: 4,
              errorWidgetIconSize: 32,
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.metadata.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: _inkColor,
                      fontSize: 18,
                      fontStyle: FontStyle.italic,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (widget.metadata.artist != null)
                    Text(
                      widget.metadata.artist!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _inkColor.withValues(alpha: 0.58),
                        fontSize: 13,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
