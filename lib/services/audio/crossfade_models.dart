/*
 *     Copyright (C) 2026 Valeri Gokadze & PixelPlayer contributors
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

import 'dart:math' as math;

/// Crossfade playback styles ported from PixelPlayer's TransitionMode.
enum CrossfadeMode { equalPower, overlap, fadeInOut }

/// Fade envelope curves ported from PixelPlayer's Envelope.kt.
enum CrossfadeCurve { linear, sCurve, exp, log }

/// Maps a linear transition progress [0..1] through the requested fade curve.
double computeEnvelope(double progress, CrossfadeCurve curve) {
  final clamped = progress.clamp(0, 1).toDouble();
  switch (curve) {
    case CrossfadeCurve.linear:
      return clamped;
    case CrossfadeCurve.sCurve:
      return (1 - math.cos(math.pi * clamped)) / 2;
    case CrossfadeCurve.log:
      return math.sqrt(clamped);
    case CrossfadeCurve.exp:
      return clamped * clamped;
  }
}

/// Computes outgoing and incoming normalized volumes for [progress] in `[0, 1]`.
(double outVolume, double inVolume) computeCrossfadeVolumes({
  required double progress,
  required CrossfadeMode mode,
  required CrossfadeCurve curve,
}) {
  final p = progress.clamp(0, 1).toDouble();
  switch (mode) {
    case CrossfadeMode.equalPower:
      final angle = p * (math.pi / 2);
      return (math.cos(angle), math.sin(angle));
    case CrossfadeMode.overlap:
      final env = computeEnvelope(p, curve);
      return ((1 - env).clamp(0, 1).toDouble(), env.clamp(0, 1).toDouble());
    case CrossfadeMode.fadeInOut:
      if (p < 0.5) {
        final outEnv = computeEnvelope(p * 2, curve);
        return ((1 - outEnv).clamp(0, 1).toDouble(), 0);
      }
      final inEnv = computeEnvelope((p - 0.5) * 2, curve);
      return (0, inEnv.clamp(0, 1).toDouble());
  }
}
