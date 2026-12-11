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

import 'dart:math' as math;

import 'package:beatbox/services/beatbox_music_bridge.dart';
import 'package:beatbox/services/common_services.dart';
import 'package:beatbox/utilities/map_utils.dart';

/// Multi-seed radio extension & artist-spaced queue continuation modeled on
/// OpenTune's `Autoplay.kt` and `QueueEngine`.
class AutomixEngine {
  AutomixEngine._();

  /// How many unplayed tracks left before fetching more (OpenTune `TRACKS_BEFORE_END`).
  static const int tracksBeforeEnd = 3;

  /// Trailing queue songs scanned for extra seeds (`SEED_WINDOW`).
  static const int seedWindow = 12;

  /// Maximum distinct seeds blended per radio extend (`MAX_SEEDS`).
  static const int maxSeeds = 3;

  /// Minimum interval between recent songs by the same artist (`ARTIST_GAP`).
  static const int artistGap = 2;

  /// How many upcoming tracks to append when extending the queue.
  static const int targetBatchSize = 5;

  /// Wait pauses between retry rounds when the network or catalogue returns empty.
  static const List<Duration> retryPauses = [
    Duration.zero,
    Duration(seconds: 2),
    Duration(seconds: 6),
    Duration(seconds: 15),
    Duration(seconds: 30),
  ];

  static bool shouldExtend({
    required int remainingAfterCurrent,
    required int queueLength,
  }) => queueLength > 0 && remainingAfterCurrent <= tracksBeforeEnd;

  static Duration retryPauseForRound(int round) {
    if (round < retryPauses.length) return retryPauses[round];
    return const Duration(seconds: 45);
  }

  /// Picks up to [maxSeeds] trailing songs with distinct artists so Automix
  /// follows the whole queue direction rather than looping on a single track.
  static List<Map> selectSeeds(List<Map> queue) {
    if (queue.isEmpty) return const [];
    final tailStart = math.max(0, queue.length - seedWindow);
    final window = queue.sublist(tailStart).reversed.toList();

    final picked = <Map>[];
    final seenIds = <String>{};
    final seenArtists = <String>{};

    for (final song in window) {
      if (song['isLive'] == true) continue;
      final id = songYtid(song);
      if (id == null || !seenIds.add(id)) continue;

      final artist = _primaryArtist(song);
      if (picked.isEmpty ||
          artist.isEmpty ||
          !seenArtists.contains(artist)) {
        if (artist.isNotEmpty) seenArtists.add(artist);
        picked.add(song);
        if (picked.length >= maxSeeds) break;
      }
    }

    return picked;
  }

  /// Fetches and ranks up to [targetBatchSize] cohesive continuation tracks.
  static Future<List<Map<String, dynamic>>> buildAdditions({
    required List<Map> queue,
    required Set<String> sessionPlayedIds,
    required bool noRepeatInSession,
  }) async {
    final seeds = selectSeeds(queue);
    if (seeds.isEmpty) return const [];

    final queuedIds = queue.map(songYtid).whereType<String>().toSet();
    final excludedIds = <String>{
      ...queuedIds,
      if (noRepeatInSession) ...sessionPlayedIds,
    };

    final candidates = <Map<String, dynamic>>[];
    final candidateIds = <String>{...excludedIds};
    final seenFingerprints = queue.map(_fingerprint).toSet();

    // Ask primary seed first + secondary seeds in parallel.
    final seedLists = await Future.wait(
      seeds.map((seed) => _fetchCandidatesForSeed(seed, excludedIds)),
    );

    // Round-robin blend weighted 3:1 toward the primary seed (OpenTune `Autoplay.blend`).
    final blended = _blendRadios(seedLists);
    final ordered = _spaceByArtist(blended, _recentArtists(queue));

    for (final song in ordered) {
      final id = songYtid(song);
      if (id == null || candidateIds.contains(id)) continue;
      final fp = _fingerprint(song);
      if (fp.isNotEmpty && seenFingerprints.contains(fp)) continue;

      candidateIds.add(id);
      if (fp.isNotEmpty) seenFingerprints.add(fp);
      candidates.add(Map<String, dynamic>.from(song));
      if (candidates.length >= targetBatchSize) break;
    }

    // Fallback 1: relax session no-repeat if radio pool ran dry.
    if (candidates.isEmpty && noRepeatInSession) {
      for (final song in ordered) {
        final id = songYtid(song);
        if (id == null || queuedIds.contains(id)) continue;
        final fp = _fingerprint(song);
        if (fp.isNotEmpty && seenFingerprints.contains(fp)) continue;

        seenFingerprints.add(fp);
        queuedIds.add(id);
        candidates.add(Map<String, dynamic>.from(song));
        if (candidates.length >= targetBatchSize) break;
      }
    }

    // Fallback 2: user's recently played / liked tracks matching queue taste.
    if (candidates.isEmpty) {
      final fallback = _fromLocalHistory(
        queue: queue,
        excludedIds: queuedIds,
        seenFingerprints: seenFingerprints,
      );
      candidates.addAll(fallback.take(targetBatchSize));
    }

    return candidates;
  }

  static Future<List<Map<String, dynamic>>> _fetchCandidatesForSeed(
    Map seed,
    Set<String> excludedIds,
  ) async {
    final seedId = songYtid(seed);
    if (seedId == null) return const [];

    final collected = <Map<String, dynamic>>[];
    final localExcluded = Set<String>.from(excludedIds);

    // Fetch top recommendations iteratively from getSimilarSong + JioSaavn query.
    final primary = await getSimilarSong(
      seedId,
      excludedYtIds: localExcluded,
      seedSong: seed,
    ).timeout(const Duration(seconds: 6), onTimeout: () => null);
    if (primary != null) {
      final primaryId = songYtid(primary);
      if (primaryId != null && localExcluded.add(primaryId)) {
        collected.add(primary);
      }
    }

    final artist = (seed['artist'] ?? '').toString().trim();
    final title = (seed['title'] ?? '').toString().trim();
    final query = artist.isNotEmpty && artist.toLowerCase() != 'unknown'
        ? '$artist $title'.trim()
        : title;
    if (query.isNotEmpty) {
      try {
        final related = await searchSongsViaJioSaavn(query).timeout(
          const Duration(seconds: 6),
          onTimeout: () => const <Map<String, dynamic>>[],
        );
        for (final candidate in related) {
          final id = songYtid(candidate);
          if (id == null || localExcluded.contains(id)) continue;
          localExcluded.add(id);
          collected.add(candidate);
          if (collected.length >= 8) break;
        }
      } catch (_) {}
    }

    return collected;
  }

  static List<Map<String, dynamic>> _blendRadios(
    List<List<Map<String, dynamic>>> radios,
  ) {
    if (radios.isEmpty) return const [];
    final nonEmpty = radios.where((r) => r.isNotEmpty).toList();
    if (nonEmpty.isEmpty) return const [];
    if (nonEmpty.length == 1) return nonEmpty.first;

    final out = <Map<String, dynamic>>[];
    final seen = <String>{};
    final cursors = List<int>.filled(nonEmpty.length, 0);

    bool takeNext(int index) {
      final list = nonEmpty[index];
      while (cursors[index] < list.length) {
        final item = list[cursors[index]++];
        final id = songYtid(item);
        if (id != null && seen.add(id)) {
          out.add(item);
          return true;
        }
      }
      return false;
    }

    var progressed = true;
    while (progressed) {
      progressed = false;
      for (var i = 0; i < 3; i++) {
        if (takeNext(0)) progressed = true;
      }
      for (var r = 1; r < nonEmpty.length; r++) {
        if (takeNext(r)) progressed = true;
      }
    }
    return out;
  }

  static List<Map<String, dynamic>> _spaceByArtist(
    List<Map<String, dynamic>> candidates,
    List<String> recentArtists,
  ) {
    final remaining = List<Map<String, dynamic>>.from(candidates);
    final spaced = <Map<String, dynamic>>[];
    final recent = List<String>.from(recentArtists);

    while (remaining.isNotEmpty) {
      var pickIdx = remaining.indexWhere((song) {
        final artist = _primaryArtist(song);
        if (artist.isEmpty) return true;
        return !recent.contains(artist);
      });
      if (pickIdx < 0) pickIdx = 0;

      final picked = remaining.removeAt(pickIdx);
      spaced.add(picked);
      final artist = _primaryArtist(picked);
      if (artist.isNotEmpty) {
        recent.add(artist);
        if (recent.length > artistGap) recent.removeAt(0);
      }
    }
    return spaced;
  }

  static List<Map<String, dynamic>> _fromLocalHistory({
    required List<Map> queue,
    required Set<String> excludedIds,
    required Set<String> seenFingerprints,
  }) {
    final queueArtists = queue.map(_primaryArtist).where((a) => a.isNotEmpty).toSet();
    final pool = <Map>[
      ...userLikedSongsList.value.whereType<Map>(),
      ...userRecentlyPlayed.value.whereType<Map>(),
    ];

    final sameArtist = <Map<String, dynamic>>[];
    final others = <Map<String, dynamic>>[];

    for (final raw in pool) {
      if (raw['isLive'] == true) continue;
      final id = songYtid(raw);
      if (id == null || excludedIds.contains(id)) continue;
      final fp = _fingerprint(raw);
      if (fp.isNotEmpty && seenFingerprints.contains(fp)) continue;

      final copy = Map<String, dynamic>.from(raw);
      if (queueArtists.contains(_primaryArtist(copy))) {
        sameArtist.add(copy);
      } else {
        others.add(copy);
      }
    }
    return [...sameArtist, ...others];
  }

  static List<String> _recentArtists(List<Map> queue) {
    final tail = queue.length > artistGap
        ? queue.sublist(queue.length - artistGap)
        : queue;
    return tail.map(_primaryArtist).where((a) => a.isNotEmpty).toList();
  }

  static String _primaryArtist(Map song) {
    final raw = (song['artist'] ?? '').toString().trim().toLowerCase();
    if (raw.isEmpty || raw == 'unknown') return '';
    return raw.split(RegExp('[,&/]')).first.trim();
  }

  static String _fingerprint(Map song) {
    final title = (song['title'] ?? '')
        .toString()
        .toLowerCase()
        .replaceAll(RegExp(r'\s*\([^)]*\)'), '')
        .replaceAll(RegExp('[^a-z0-9]'), '');
    final artist = _primaryArtist(song).replaceAll(RegExp('[^a-z0-9]'), '');
    if (title.isEmpty) return '';
    return '$title::$artist';
  }
}
