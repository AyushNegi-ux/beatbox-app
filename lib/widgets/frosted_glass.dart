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

import 'dart:ui';

import 'package:beatbox/services/settings_manager.dart';
import 'package:material_ui/material_ui.dart';

/// OpenTune-inspired frosted translucent glass container with specular top
/// sheen, lower-edge light catch, and a luminous bevel rim. Falls back to
/// clean solid surface styling when [frostedGlassEnabled] is turned off.
class FrostedSurface extends StatelessWidget {
  const FrostedSurface({
    required this.child,
    super.key,
    this.borderRadius = 24,
    this.isCircle = false,
    this.padding,
    this.tint,
    this.blurSigma = 22,
    this.borderWidth = 1,
    this.shadows,
  });

  final Widget child;
  final double borderRadius;
  final bool isCircle;
  final EdgeInsetsGeometry? padding;
  final Color? tint;
  final double blurSigma;
  final double borderWidth;
  final List<BoxShadow>? shadows;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = colorScheme.brightness == Brightness.dark;
    final shape = isCircle ? BoxShape.circle : BoxShape.rectangle;
    final radius = isCircle ? null : BorderRadius.circular(borderRadius);

    return ValueListenableBuilder<bool>(
      valueListenable: frostedGlassEnabled,
      builder: (context, frosted, _) {
        final effectiveTint =
            tint ??
            (frosted
                ? colorScheme.surfaceContainerHigh.withValues(
                    alpha: isDark ? 0.48 : 0.72,
                  )
                : colorScheme.surfaceContainerHigh);

        final boxShadows =
            shadows ??
            [
              BoxShadow(
                color: colorScheme.shadow.withValues(
                  alpha: isDark ? 0.28 : 0.10,
                ),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ];

        if (!frosted) {
          return DecoratedBox(
            decoration: BoxDecoration(
              color: effectiveTint,
              shape: shape,
              borderRadius: radius,
              border: Border.all(
                color: colorScheme.onSurface.withValues(alpha: 0.08),
                width: borderWidth,
              ),
              boxShadow: boxShadows,
            ),
            child: padding != null
                ? Padding(padding: padding!, child: child)
                : child,
          );
        }

        final content = CustomPaint(
          foregroundPainter: _GlassBevelPainter(
            borderRadius: isCircle ? 999 : borderRadius,
            isCircle: isCircle,
            isDark: isDark,
            strokeWidth: borderWidth,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: effectiveTint,
              shape: shape,
              borderRadius: radius,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.white.withValues(alpha: isDark ? 0.11 : 0.24),
                  Colors.transparent,
                  Colors.transparent,
                  Colors.white.withValues(alpha: isDark ? 0.06 : 0.12),
                ],
                stops: const [0, 0.45, 0.72, 1],
              ),
            ),
            child: padding != null
                ? Padding(padding: padding!, child: child)
                : child,
          ),
        );

        return DecoratedBox(
          decoration: BoxDecoration(
            shape: shape,
            borderRadius: radius,
            boxShadow: boxShadows,
          ),
          child: isCircle
              ? ClipOval(
                  child: BackdropFilter(
                    filter: ImageFilter.blur(
                      sigmaX: blurSigma,
                      sigmaY: blurSigma,
                    ),
                    child: content,
                  ),
                )
              : ClipRRect(
                  borderRadius: radius!,
                  child: BackdropFilter(
                    filter: ImageFilter.blur(
                      sigmaX: blurSigma,
                      sigmaY: blurSigma,
                    ),
                    child: content,
                  ),
                ),
        );
      },
    );
  }
}

class _GlassBevelPainter extends CustomPainter {
  const _GlassBevelPainter({
    required this.borderRadius,
    required this.isCircle,
    required this.isDark,
    required this.strokeWidth,
  });

  final double borderRadius;
  final bool isCircle;
  final bool isDark;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = isCircle
        ? RRect.fromRectAndRadius(rect, Radius.circular(size.shortestSide / 2))
        : RRect.fromRectAndRadius(rect, Radius.circular(borderRadius));

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: isDark ? 0.42 : 0.78),
          Colors.white.withValues(alpha: isDark ? 0.10 : 0.22),
          Colors.white.withValues(alpha: isDark ? 0.30 : 0.56),
        ],
        stops: const [0, 0.45, 1],
      ).createShader(rect);

    canvas.drawRRect(rrect.deflate(strokeWidth / 2), paint);
  }

  @override
  bool shouldRepaint(_GlassBevelPainter oldDelegate) =>
      borderRadius != oldDelegate.borderRadius ||
      isCircle != oldDelegate.isCircle ||
      isDark != oldDelegate.isDark ||
      strokeWidth != oldDelegate.strokeWidth;
}

/// Spring-like press scale micro-interaction inspired by OpenTune's `pressable`.
class FrostedPress extends StatefulWidget {
  const FrostedPress({
    required this.child,
    super.key,
    this.onTap,
    this.pressedScale = 0.965,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;

  @override
  State<FrostedPress> createState() => _FrostedPressState();
}

class _FrostedPressState extends State<FrostedPress> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value && mounted) {
      setState(() => _pressed = value);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap != null ? (_) => _setPressed(true) : null,
      onTapUp: widget.onTap != null ? (_) => _setPressed(false) : null,
      onTapCancel: widget.onTap != null ? () => _setPressed(false) : null,
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}
