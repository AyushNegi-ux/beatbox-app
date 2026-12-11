/*
 *     Copyright (C) 2026 Valeri Gokadze & PixelPlayer / OpenTune contributors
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

/// Blend plan modeled on OpenTune's MixPlan / BlendContinuity.
class MixPlan {
  const MixPlan({
    required this.blendDuration,
    this.outFades = false,
    this.inEases = false,
    this.holdOut = true,
    this.isGaplessAlbum = false,
  });

  final Duration blendDuration;
  final bool outFades;
  final bool inEases;
  final bool holdOut;
  final bool isGaplessAlbum;

  bool get hasBlend => !isGaplessAlbum && blendDuration > Duration.zero;
}

/// Limits gain jumps during recovery from buffering (OpenTune BlendLevels).
class BlendLevels {
  BlendLevels({this.outgoing = 1, this.incoming = 0});

  double outgoing;
  double incoming;

  (double out, double into) towards(
    double targetOut,
    double targetIn,
    int elapsedMs,
  ) {
    final step = elapsedMs.clamp(0, 100) / 180;
    final outDelta = (targetOut.clamp(0, 1) - outgoing).clamp(-step, step);
    final inDelta = (targetIn.clamp(0, 1) - incoming).clamp(-step, step);
    outgoing = (outgoing + outDelta).clamp(0, 1).toDouble();
    incoming = (incoming + inDelta).clamp(0, 1).toDouble();
    return (outgoing, incoming);
  }
}

/// Smooths transitions (`smoothstep` from OpenTune MixAnalysis).
double smoothstep(double edge0, double edge1, double x) {
  final span = edge1 - edge0;
  if (span <= 0) return x >= edge1 ? 1 : 0;
  final t = ((x - edge0) / span).clamp(0, 1).toDouble();
  return t * t * (3 - 2 * t);
}

/// Computes OpenTune-style blend gains so neither outgoing fade-out nor
/// incoming quiet intro causes a mid-transition loudness dip.
(double outVolume, double inVolume) computeOpenTuneMixGains(
  double progress, {
  bool outFades = true,
  bool inEases = true,
}) {
  final q = progress.clamp(0, 1).toDouble();
  final qo = outFades ? smoothstep(0.35, 1, q) : q;
  final qi = inEases ? smoothstep(0, 0.6, q) : q;
  final outVol = math.cos(qo * (math.pi / 2)).clamp(0, 1).toDouble();
  final inVol = math.sin(qi * (math.pi / 2)).clamp(0, 1).toDouble();
  return (outVol, inVol);
}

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
  MixPlan? plan,
}) {
  if (plan != null && (plan.outFades || plan.inEases)) {
    return computeOpenTuneMixGains(
      progress,
      outFades: plan.outFades,
      inEases: plan.inEases,
    );
  }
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

/// Keeps the audible stream up if the other stalls on buffering.
(double outVolume, double inVolume)? bufferingGains({
  required bool outPlaying,
  required bool inPlaying,
}) {
  if (outPlaying && !inPlaying) return (1, 0);
  if (inPlaying && !outPlaying) return (0, 1);
  return null;
}

/// True when two tracks come consecutively from the same album (OpenTune
/// `albumRunsOn` guard) so intentional album transitions stay gapless.
bool isGaplessAlbumPair(Map? current, Map? next) {
  if (current == null || next == null) return false;
  final curAlbum = (current['album'] ?? current['albumName'] ?? '')
      .toString()
      .trim()
      .toLowerCase();
  final nextAlbum = (next['album'] ?? next['albumName'] ?? '')
      .toString()
      .trim()
      .toLowerCase();
  if (curAlbum.isEmpty || curAlbum != nextAlbum) return false;

  final curAlbumId = (current['albumId'] ?? '').toString().trim();
  final nextAlbumId = (next['albumId'] ?? '').toString().trim();
  if (curAlbumId.isNotEmpty &&
      nextAlbumId.isNotEmpty &&
      curAlbumId != nextAlbumId) {
    return false;
  }

  final curTrack = int.tryParse((current['trackNumber'] ?? '').toString());
  final nextTrack = int.tryParse((next['trackNumber'] ?? '').toString());
  if (curTrack != null && nextTrack != null) {
    return nextTrack == curTrack + 1;
  }

  return current['isAlbum'] == true && next['isAlbum'] == true;
}

/// Computes the active [MixPlan] between [currentSong] and [nextSong].
MixPlan computeMixPlan({
  required Duration totalDuration,
  required bool automixEnabled,
  required int automixDurationSeconds,
  required bool crossfadeEnabled,
  required int crossfadeDurationSeconds,
  required bool gaplessAlbums,
  Map? currentSong,
  Map? nextSong,
}) {
  if (gaplessAlbums && isGaplessAlbumPair(currentSong, nextSong)) {
    return const MixPlan(
      blendDuration: Duration.zero,
      isGaplessAlbum: true,
    );
  }

  final maxBlendMs = totalDuration > Duration.zero
      ? (totalDuration.inMilliseconds ~/ 3)
      : 0;

  if (automixEnabled) {
    final targetMs = automixDurationSeconds > 0
        ? automixDurationSeconds * 1000
        : _autoBlendMsForTrack(totalDuration);
    final clampedMs = math.min(targetMs, maxBlendMs);
    if (clampedMs <= 0) {
      return const MixPlan(blendDuration: Duration.zero);
    }
    return MixPlan(
      blendDuration: Duration(milliseconds: clampedMs),
      outFades: true,
      inEases: true,
    );
  }

  if (crossfadeEnabled && crossfadeDurationSeconds > 0) {
    final clampedMs = math.min(crossfadeDurationSeconds * 1000, maxBlendMs);
    if (clampedMs <= 0) {
      return const MixPlan(blendDuration: Duration.zero);
    }
    return MixPlan(
      blendDuration: Duration(milliseconds: clampedMs),
    );
  }

  return const MixPlan(blendDuration: Duration.zero);
}

int _autoBlendMsForTrack(Duration totalDuration) {
  final secs = totalDuration.inSeconds;
  if (secs <= 45) return 0;
  if (secs < 120) return 4000;
  if (secs < 240) return 6000;
  return 8000;
}
