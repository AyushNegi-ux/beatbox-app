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
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:audio_service/audio_service.dart';
import 'package:beatbox/services/settings_manager.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

class _PaletteCache {
  static final Map<String, List<Color>> _entries = {};

  static List<Color>? get(String key) => _entries[key];

  static void put(String key, List<Color> colors) {
    if (_entries.length >= 24) {
      _entries.remove(_entries.keys.first);
    }
    _entries[key] = colors;
  }
}

/// Extracts three accent colors from [metadata]'s artwork, cached by URI.
Future<List<Color>?> extractArtworkPalette(
  MediaItem metadata,
  Brightness brightness,
) async {
  final artUri = metadata.artUri;
  if (artUri == null) return null;

  final cacheKey = '${artUri}_$brightness';
  final cached = _PaletteCache.get(cacheKey);
  if (cached != null) return cached;

  ImageProvider? provider;
  if (artUri.scheme == 'file') {
    final path = metadata.extras?['artWorkPath']?.toString();
    if (path != null && path.isNotEmpty) {
      provider = FileImage(File(path));
    }
  } else {
    final url = artUri.toString();
    if (url.isNotEmpty && url != 'null') {
      provider = CachedNetworkImageProvider(url);
    }
  }
  if (provider == null) return null;

  try {
    final scheme = await ColorScheme.fromImageProvider(
      provider: provider,
      brightness: brightness,
    );
    final colors = [scheme.primary, scheme.tertiary, scheme.secondary];
    _PaletteCache.put(cacheKey, colors);
    return colors;
  } catch (_) {
    return null;
  }
}

/// OpenTune-inspired drifting radial glow backdrop (`AmbientLights`) layered
/// over a frosted wash of the current track's artwork.
class AmbientLightsBackdrop extends StatefulWidget {
  const AmbientLightsBackdrop({
    required this.metadata,
    required this.isPlaying,
    required this.animate,
    super.key,
  });

  final MediaItem metadata;
  final bool isPlaying;
  final bool animate;

  @override
  State<AmbientLightsBackdrop> createState() => _AmbientLightsBackdropState();
}

class _AmbientLightsBackdropState extends State<AmbientLightsBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ticker;
  List<Color> _fromColors = const [];
  List<Color> _targetColors = const [];
  double _blend = 1;
  double _time = 0;
  double _brightnessFactor = 1;
  Duration _lastElapsed = Duration.zero;
  String? _activeArtKey;

  @override
  void initState() {
    super.initState();
    _brightnessFactor = widget.isPlaying ? 1 : 0.6;
    _ticker = AnimationController(
      vsync: this,
      duration: const Duration(days: 1),
    )..addListener(_onFrame);
    if (widget.animate) {
      unawaited(_ticker.forward());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scheme = Theme.of(context).colorScheme;
    final defaults = [
      scheme.primary,
      scheme.tertiary,
      scheme.secondary,
      scheme.primaryContainer,
    ];
    if (_targetColors.isEmpty) {
      _fromColors = defaults;
      _targetColors = defaults;
    }
    _syncArtworkColors(scheme);
  }

  @override
  void didUpdateWidget(AmbientLightsBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animate && !_ticker.isAnimating) {
      _lastElapsed = Duration.zero;
      unawaited(_ticker.forward());
    } else if (!widget.animate && _ticker.isAnimating) {
      _ticker.stop();
    }
    if (oldWidget.metadata.artUri != widget.metadata.artUri) {
      _syncArtworkColors(Theme.of(context).colorScheme);
    }
  }

  void _syncArtworkColors(ColorScheme scheme) {
    final key = '${widget.metadata.artUri}_${scheme.brightness}';
    if (_activeArtKey == key) return;
    _activeArtKey = key;

    unawaited(
      extractArtworkPalette(widget.metadata, scheme.brightness).then((colors) {
        if (!mounted || _activeArtKey != key || colors == null) return;
        setState(() {
          _fromColors = _interpolatedColors();
          _targetColors = colors;
          _blend = 0;
        });
      }),
    );
  }

  void _onFrame() {
    final elapsed = _ticker.lastElapsedDuration ?? Duration.zero;
    final rawDt = _lastElapsed == Duration.zero
        ? 0.016
        : (elapsed - _lastElapsed).inMicroseconds / 1000000;
    _lastElapsed = elapsed;
    final dt = rawDt.clamp(0, 0.05).toDouble();

    // Drift slower and dimmer when paused, like OpenTune's AmbientLights.
    _time += dt * (widget.isPlaying ? 1 : 0.35);
    final targetBright = widget.isPlaying ? 1 : 0.6;
    _brightnessFactor +=
        (targetBright - _brightnessFactor) * math.min(1, dt * 1.5);
    if (_blend < 1) {
      _blend = math.min(1, _blend + dt / 1.4);
    }
    if (mounted) {
      setState(() {});
    }
  }

  List<Color> _interpolatedColors() {
    if (_targetColors.isEmpty) return const [];
    return List<Color>.generate(_targetColors.length, (i) {
      final a = _fromColors[i % _fromColors.length];
      final b = _targetColors[i];
      return Color.lerp(a, b, _blend) ?? b;
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = colorScheme.brightness == Brightness.dark;
    final colors = _interpolatedColors();

    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: colorScheme.surface),
        ValueListenableBuilder<bool>(
          valueListenable: frostedGlassEnabled,
          builder: (context, frosted, _) {
            if (!frosted || widget.metadata.artUri == null) {
              return const SizedBox.shrink();
            }
            return Opacity(
              opacity: isDark ? 0.32 : 0.22,
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 54, sigmaY: 54),
                child: _BackdropArtworkImage(metadata: widget.metadata),
              ),
            );
          },
        ),
        CustomPaint(
          painter: _AmbientLightsPainter(
            colors: colors,
            time: _time,
            light: _brightnessFactor,
            isDark: isDark,
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                colorScheme.surface.withValues(alpha: isDark ? 0.45 : 0.65),
                Colors.transparent,
                colorScheme.surface.withValues(alpha: isDark ? 0.65 : 0.78),
              ],
              stops: const [0, 0.45, 1],
            ),
          ),
        ),
      ],
    );
  }
}

class _BackdropArtworkImage extends StatelessWidget {
  const _BackdropArtworkImage({required this.metadata});

  final MediaItem metadata;

  @override
  Widget build(BuildContext context) {
    if (metadata.artUri?.scheme == 'file') {
      final path = metadata.extras?['artWorkPath']?.toString();
      if (path != null && path.isNotEmpty) {
        return Image.file(File(path), fit: BoxFit.cover);
      }
      return const SizedBox.shrink();
    }
    return CachedNetworkImage(
      imageUrl: metadata.artUri.toString(),
      fit: BoxFit.cover,
      errorWidget: (_, _, _) => const SizedBox.shrink(),
    );
  }
}

class _AmbientLightsPainter extends CustomPainter {
  const _AmbientLightsPainter({
    required this.colors,
    required this.time,
    required this.light,
    required this.isDark,
  });

  final List<Color> colors;
  final double time;
  final double light;
  final bool isDark;

  // Five non-repeating orbital glow paths matching OpenTune's AmbientLights.
  static const List<List<double>> _paths = [
    [0.15, 0.85, 0.11, 0.083, 0],
    [0.85, 0.75, 0.093, 0.127, 1.9],
    [0.5, 0.95, 0.071, 0.104, 3.7],
    [0.65, 0.48, 0.137, 0.061, 4.08],
    [0.3, 0.55, 0.059, 0.118, 5.1],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (colors.isEmpty) return;
    final w = size.width;
    final h = size.height;

    final washColor = Color.lerp(colors[1 % colors.length], Colors.white, 0.25)!;
    final washPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          washColor.withValues(alpha: 0),
          washColor.withValues(alpha: (isDark ? 0.10 : 0.08) * light),
          washColor.withValues(alpha: (isDark ? 0.30 : 0.22) * light),
        ],
        stops: const [0, 0.55, 1],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, washPaint);

    for (var i = 0; i < _paths.length; i++) {
      final path = _paths[i];
      final x =
          w *
          (path[0] +
              0.24 * math.sin(time * path[2] + path[4]) +
              0.10 * math.cos(time * path[3] * 1.7 + i));
      final y =
          h *
          (path[1] +
              0.14 * math.cos(time * path[3] + path[4]) +
              0.05 * math.sin(time * path[2] * 1.3 + i * 2));
      final radius = w * (0.72 + 0.08 * math.sin(time * 0.21 + i));
      final baseColor = Color.lerp(colors[i % colors.length], Colors.white, 0.14)!;
      final alpha = ((isDark ? 0.36 : 0.24) * light).clamp(0, 1).toDouble();
      final center = Offset(x, y);

      final paint = Paint()
        ..blendMode = isDark ? BlendMode.screen : BlendMode.srcOver
        ..shader = RadialGradient(
          colors: [
            baseColor.withValues(alpha: alpha),
            baseColor.withValues(alpha: alpha * 0.84),
            baseColor.withValues(alpha: alpha * 0.50),
            baseColor.withValues(alpha: alpha * 0.22),
            baseColor.withValues(alpha: 0),
          ],
          stops: const [0, 0.22, 0.45, 0.72, 1],
        ).createShader(Rect.fromCircle(center: center, radius: radius));

      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(_AmbientLightsPainter oldDelegate) =>
      time != oldDelegate.time ||
      light != oldDelegate.light ||
      isDark != oldDelegate.isDark ||
      colors != oldDelegate.colors;
}
