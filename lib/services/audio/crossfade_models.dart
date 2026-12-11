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
