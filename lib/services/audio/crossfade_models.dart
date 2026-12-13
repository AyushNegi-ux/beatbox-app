/*
 *     Copyright (C) 2026 Valeri Gokadze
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

/// Equal-power crossfade curve so combined loudness stays smooth without any
/// mid-transition volume dip.
(double outVolume, double inVolume) computeEqualPowerCrossfade(double progress) {
  final p = progress.clamp(0, 1).toDouble();
  final angle = p * (math.pi / 2);
  return (math.cos(angle), math.sin(angle));
}

String _normalizedAlbumName(Map? song) {
  if (song == null) return '';
  final direct = song['album']?.toString().trim();
  if (direct != null && direct.isNotEmpty) {
    return direct.toLowerCase();
  }
  final moreInfo = song['more_info'];
  if (moreInfo is Map) {
    final nested = moreInfo['album']?.toString().trim();
    if (nested != null && nested.isNotEmpty) {
      return nested.toLowerCase();
    }
  }
  return '';
}

/// Returns true when [current] and [next] are consecutive tracks from the same
/// non-empty album so they can transition gaplessly without volume overlap.
bool isSameAlbumConsecutivePair(
  Map? current,
  Map? next, {
  required int currentIndex,
  required int nextIndex,
}) {
  if (nextIndex != currentIndex + 1) return false;
  final currentAlbum = _normalizedAlbumName(current);
  if (currentAlbum.isEmpty) return false;
  return currentAlbum == _normalizedAlbumName(next);
}
