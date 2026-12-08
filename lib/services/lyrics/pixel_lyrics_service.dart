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

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:beatbox/main.dart' show logger;
import 'package:beatbox/services/data_manager.dart';
import 'package:beatbox/services/lyrics/lrc_parser.dart';
import 'package:beatbox/services/lyrics/lyrics_models.dart';
import 'package:beatbox/services/lyrics/lyrics_query.dart';
import 'package:beatbox/services/lyrics_manager.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// Single ranked lyrics candidate returned by [PixelLyricsService].
class LyricsSearchCandidate {
  const LyricsSearchCandidate({
    required this.id,
    required this.trackName,
    required this.artistName,
    required this.lyrics,
    this.albumName,
    this.durationSeconds,
    this.rawSyncedLyrics,
    this.rawPlainLyrics,
    this.isInstrumental = false,
    this.score = 0,
  });

  final String id;
  final String trackName;
  final String artistName;
  final String? albumName;
  final int? durationSeconds;
  final Lyrics lyrics;
  final String? rawSyncedLyrics;
  final String? rawPlainLyrics;
  final bool isInstrumental;
  final double score;

  bool get hasSynced => lyrics.isSynced;
  String get source => lyrics.source;

  /// Short preview of the opening lines so listeners can tell languages and
  /// editions apart before applying the candidate.
  String get previewSnippet {
    if (isInstrumental && lyrics.isEmpty) {
      return 'Instrumental track';
    }
    final lines = lyrics.text
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .take(2)
        .toList();
    return lines.join(' / ');
  }
}

/// Multi-strategy LRCLIB + web fallback lyrics search and override persistence
/// ported from PixelPlayer's LyricsRepositoryImpl.
class PixelLyricsService {
  PixelLyricsService({http.Client? client, LyricsManager? fallbackManager})
    : _client = client ?? http.Client(),
      _fallbackManager = fallbackManager ?? LyricsManager();

  final http.Client _client;
  final LyricsManager _fallbackManager;

  static const Duration _requestTimeout = Duration(seconds: 7);
  static const Map<String, String> _requestHeaders = {
    'User-Agent': 'BeatBox/3.1 (https://github.com/AyushNegi-ux/beatbox-app)',
    'Accept': 'application/json',
  };

  static const List<String> _variantDescriptors = [
    'acoustic',
    'live',
    'remix',
    'instrumental',
    'karaoke',
    'unplugged',
    'lofi',
    'lo-fi',
    'slowed',
    'reverb',
    'sped up',
    'radio edit',
    'extended',
    'deluxe',
    'remaster',
    'remastered',
    'hindi',
    'english',
    'punjabi',
    'spanish',
    'japanese',
    'korean',
    'romanized',
    'romaji',
    'version',
  ];

  static final RegExp _leadingTrackNumber = RegExp(r'^\d{1,3}\s*[-._)]\s*');
  static final RegExp _anyBracketContent = RegExp(r'\s*[\(\[【][^\)\]】]*[\)\]】]');
  static final RegExp _featTokens = RegExp(
    r'\b(?:feat\.?|ft\.?|featuring)\b',
    caseSensitive: false,
  );

  /// Stable Hive cache key using SHA-1 so non-ASCII titles stay valid.
  String _overrideCacheKey({
    String? ytid,
    required String artist,
    required String title,
  }) {
    final normalizedYtid = ytid?.trim() ?? '';
    final raw = normalizedYtid.isNotEmpty
        ? 'id:$normalizedYtid'
        : 'meta:${foldDiacritics(artist.trim())}|${foldDiacritics(title.trim())}';
    final digest = sha1.convert(utf8.encode(raw)).toString();
    return 'lyrics_override_$digest';
  }

  /// Loads any user-chosen lyrics override stored for this track.
  Future<Lyrics?> getSavedSelectedLyrics({
    String? ytid,
    required String artist,
    required String title,
  }) async {
    try {
      final key = _overrideCacheKey(ytid: ytid, artist: artist, title: title);
      final encoded = await getData(
        'cache',
        key,
        cachingDuration: const Duration(days: 3650),
      );
      if (encoded is! String || encoded.isEmpty) return null;

      final decoded = jsonDecode(encoded);
      if (decoded is! Map) return null;

      final source = decoded['source']?.toString() ?? 'lrclib.net';
      final plain = decoded['plain']?.toString();
      final rawSynced = decoded['rawSynced']?.toString();
      final parsedSynced = (rawSynced != null && rawSynced.trim().isNotEmpty)
          ? parseLrc(rawSynced)
          : null;

      final result = Lyrics(
        source: source,
        plain: (plain != null && plain.trim().isNotEmpty) ? plain : null,
        synced: (parsedSynced != null && parsedSynced.isNotEmpty)
            ? parsedSynced
            : null,
      );
      return result.isEmpty ? null : result;
    } catch (e, stackTrace) {
      logger.log(
        'Failed to read saved lyrics selection',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// Saves a user-selected lyrics candidate so switching versions persists.
  Future<void> saveSelectedLyrics(
    LyricsSearchCandidate candidate, {
    String? ytid,
    required String artist,
    required String title,
  }) async {
    try {
      final key = _overrideCacheKey(ytid: ytid, artist: artist, title: title);
      final payload = jsonEncode({
        'source': candidate.source,
        'plain': candidate.rawPlainLyrics ?? candidate.lyrics.plain,
        'rawSynced': candidate.rawSyncedLyrics,
        'trackName': candidate.trackName,
        'artistName': candidate.artistName,
      });
      await addOrUpdateData<String>('cache', key, payload);
    } catch (e, stackTrace) {
      logger.log(
        'Failed to save lyrics selection',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  /// Removes any manual override for this track.
  Future<void> clearSelectedLyrics({
    String? ytid,
    required String artist,
    required String title,
  }) async {
    try {
      final key = _overrideCacheKey(ytid: ytid, artist: artist, title: title);
      await deleteData('cache', key);
      await deleteData('cache', '${key}_date');
    } catch (e, stackTrace) {
      logger.log(
        'Failed to clear lyrics selection',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  /// Resolves the best lyrics automatically (respecting any user override first).
  Future<Lyrics?> resolveBestLyrics(
    TrackInfo track, {
    String? ytid,
    bool ignoreOverride = false,
  }) async {
    if (!ignoreOverride) {
      final override = await getSavedSelectedLyrics(
        ytid: ytid,
        artist: track.artist,
        title: track.title,
      );
      if (override != null) return override;
    }

    final candidates = await searchLyricsCandidates(track);
    for (final candidate in candidates) {
      if (!candidate.lyrics.isEmpty) {
        return candidate.lyrics;
      }
    }
    return null;
  }

  /// Runs PixelPlayer's parallel LRCLIB strategies plus BeatBox web fallbacks
  /// and returns all unique candidates sorted by match quality.
  Future<List<LyricsSearchCandidate>> searchLyricsCandidates(
    TrackInfo track,
  ) async {
    return _searchInternal(
      title: track.title,
      artist: track.artist,
      album: track.album,
      duration: track.duration,
      includeWebFallbacks: true,
    );
  }

  /// Runs a custom user-entered title/artist search for switching versions,
  /// translations, romanizations, or wrong metadata tracks.
  Future<List<LyricsSearchCandidate>> searchLyricsManual({
    required String title,
    String? artist,
    Duration? duration,
  }) async {
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) return const <LyricsSearchCandidate>[];

    final trimmedArtist = (artist ?? '').trim();
    return _searchInternal(
      title: trimmedTitle,
      artist: trimmedArtist,
      duration: duration,
      includeWebFallbacks: trimmedArtist.isNotEmpty,
    );
  }

  Future<List<LyricsSearchCandidate>> _searchInternal({
    required String title,
    required String artist,
    String? album,
    Duration? duration,
    required bool includeWebFallbacks,
  }) async {
    final smartTitle = _smartCleanTitle(title);
    final simplifiedTitle = _stripAllBrackets(smartTitle);
    final smartArtist = _smartCleanArtist(artist);
    final durationSec = duration != null && duration.inSeconds > 0
        ? duration.inSeconds
        : null;

    final seenTasks = <String>{};
    final tasks = <Future<List<_RawLrcCandidate>>>[];

    void addLrcGet(String t, String a, {String? alb, int? dur}) {
      if (t.isEmpty || a.isEmpty) return;
      final sig = 'get|$t|$a|${alb ?? ''}|${dur ?? 0}';
      if (!seenTasks.add(sig)) return;
      tasks.add(
        _fetchLrcLibGet(
          trackName: t,
          artistName: a,
          albumName: alb,
          durationSeconds: dur,
        ),
      );
    }

    void addLrcSearch({String? q, String? t, String? a, String? alb}) {
      final hasParams =
          (q != null && q.isNotEmpty) || (t != null && t.isNotEmpty);
      if (!hasParams) return;
      final sig = 'search|${q ?? ''}|${t ?? ''}|${a ?? ''}|${alb ?? ''}';
      if (!seenTasks.add(sig)) return;
      tasks.add(
        _fetchLrcLibSearch(
          q: q,
          trackName: t,
          artistName: a,
          albumName: alb,
        ),
      );
    }

    // Strategy 1: Exact /api/get when artist & title exist
    if (smartArtist.isNotEmpty) {
      addLrcGet(smartTitle, smartArtist, alb: album, dur: durationSec);
      if (simplifiedTitle != smartTitle) {
        addLrcGet(simplifiedTitle, smartArtist, dur: durationSec);
      }
    }

    // Strategy 2: track_name + artist_name search
    addLrcSearch(t: title.trim(), a: artist.trim(), alb: album);
    if (smartTitle != title.trim() || smartArtist != artist.trim()) {
      addLrcSearch(t: smartTitle, a: smartArtist);
    }

    // Strategy 3: combined q search ("title artist") - great across scripts
    if (smartArtist.isNotEmpty) {
      addLrcSearch(q: '$smartTitle $smartArtist');
      if (simplifiedTitle != smartTitle) {
        addLrcSearch(q: '$simplifiedTitle $smartArtist');
      }
    }

    // Strategy 4: Track-only & broad q search (catches romanized / alternate
    // language editions / mismatched artist tags)
    addLrcSearch(t: smartTitle);
    if (simplifiedTitle != smartTitle) {
      addLrcSearch(t: simplifiedTitle);
    }
    addLrcSearch(q: simplifiedTitle.isNotEmpty ? simplifiedTitle : smartTitle);

    // Strategy 5: "Artist - Title" split variants when YouTube/uploader format appears
    final parsedVariants = buildSearchVariants(
      TrackInfo(
        title: title,
        artist: artist.isNotEmpty ? artist : smartTitle,
        album: album,
        duration: duration,
      ),
      maxVariants: 3,
    );
    for (final v in parsedVariants) {
      addLrcSearch(t: v.title, a: v.artist);
    }

    final fallbackFuture = (includeWebFallbacks && smartArtist.isNotEmpty)
        ? _fetchWebFallbackCandidate(
            TrackInfo(
              title: smartTitle,
              artist: smartArtist,
              album: album,
              duration: duration,
            ),
          )
        : Future<List<_RawLrcCandidate>>.value(const <_RawLrcCandidate>[]);

    final allBatches = await Future.wait([
      ...tasks,
      fallbackFuture,
    ]);

    final combinedRaw = <_RawLrcCandidate>[];
    for (final batch in allBatches) {
      combinedRaw.addAll(batch);
    }

    return _scoreDeduplicateAndRank(
      combinedRaw,
      queryTitle: title,
      queryArtist: artist,
      targetDurationSeconds: durationSec,
    );
  }

  Future<List<_RawLrcCandidate>> _fetchLrcLibGet({
    required String trackName,
    required String artistName,
    String? albumName,
    int? durationSeconds,
  }) async {
    try {
      final params = <String, String>{
        'track_name': trackName,
        'artist_name': artistName,
        if (albumName != null && albumName.trim().isNotEmpty)
          'album_name': albumName.trim(),
        if (durationSeconds != null && durationSeconds > 0)
          'duration': durationSeconds.toString(),
      };
      final uri = Uri.https('lrclib.net', '/api/get', params);
      final response = await _client
          .get(uri, headers: _requestHeaders)
          .timeout(_requestTimeout);
      if (response.statusCode != 200) return const <_RawLrcCandidate>[];

      final decoded = jsonDecode(response.body);
      if (decoded is Map) {
        final item = _parseLrcLibMap(decoded);
        return item == null ? const <_RawLrcCandidate>[] : [item];
      }
    } catch (_) {
      // Best-effort parallel strategy: ignore individual misses/timeouts.
    }
    return const <_RawLrcCandidate>[];
  }

  Future<List<_RawLrcCandidate>> _fetchLrcLibSearch({
    String? q,
    String? trackName,
    String? artistName,
    String? albumName,
  }) async {
    try {
      final params = <String, String>{
        if (q != null && q.trim().isNotEmpty) 'q': q.trim(),
        if (trackName != null && trackName.trim().isNotEmpty)
          'track_name': trackName.trim(),
        if (artistName != null && artistName.trim().isNotEmpty)
          'artist_name': artistName.trim(),
        if (albumName != null && albumName.trim().isNotEmpty)
          'album_name': albumName.trim(),
      };
      if (params.isEmpty) return const <_RawLrcCandidate>[];

      final uri = Uri.https('lrclib.net', '/api/search', params);
      final response = await _client
          .get(uri, headers: _requestHeaders)
          .timeout(_requestTimeout);
      if (response.statusCode != 200) return const <_RawLrcCandidate>[];

      final decoded = jsonDecode(response.body);
      if (decoded is! List) return const <_RawLrcCandidate>[];

      final results = <_RawLrcCandidate>[];
      for (final item in decoded) {
        if (item is Map) {
          final parsed = _parseLrcLibMap(item);
          if (parsed != null) results.add(parsed);
        }
      }
      return results;
    } catch (_) {
      return const <_RawLrcCandidate>[];
    }
  }

  Future<List<_RawLrcCandidate>> _fetchWebFallbackCandidate(
    TrackInfo track,
  ) async {
    try {
      final result = await _fallbackManager
          .fetchLyricsResult(track)
          .timeout(_requestTimeout);
      if (result == null || result.isEmpty) {
        return const <_RawLrcCandidate>[];
      }
      return [
        _RawLrcCandidate(
          id: '${result.source}_${foldDiacritics(track.title)}_${result.text.length}',
          source: result.source,
          trackName: track.title,
          artistName: track.artist,
          albumName: track.album,
          durationSeconds: track.duration?.inSeconds,
          rawPlainLyrics: result.plain,
          rawSyncedLyrics: null,
          preParsedLyrics: result,
          isInstrumental: false,
        ),
      ];
    } catch (_) {
      return const <_RawLrcCandidate>[];
    }
  }

  _RawLrcCandidate? _parseLrcLibMap(Map json) {
    final trackName =
        (json['trackName'] ?? json['name'])?.toString().trim() ?? '';
    final artistName = json['artistName']?.toString().trim() ?? '';
    final albumName = json['albumName']?.toString().trim();
    final syncedRaw = json['syncedLyrics']?.toString();
    final plainRaw = json['plainLyrics']?.toString();
    final instrumental = json['instrumental'] == true;
    final durationVal = json['duration'];
    final durationSeconds = durationVal is num ? durationVal.round() : null;
    final id = json['id']?.toString() ??
        'lrclib_${foldDiacritics(trackName)}_${foldDiacritics(artistName)}_${syncedRaw != null}';

    final trimmedSynced = syncedRaw?.trim();
    final trimmedPlain = plainRaw?.trim();
    final cleanSynced =
        (trimmedSynced != null && trimmedSynced.isNotEmpty)
            ? trimmedSynced
            : null;
    final cleanPlain =
        (trimmedPlain != null && trimmedPlain.isNotEmpty)
            ? trimmedPlain
            : null;
    if (cleanSynced == null && cleanPlain == null && !instrumental) return null;

    return _RawLrcCandidate(
      id: id,
      source: 'lrclib.net',
      trackName: trackName.isNotEmpty ? trackName : 'Unknown Track',
      artistName: artistName.isNotEmpty ? artistName : 'Unknown Artist',
      albumName: (albumName != null && albumName.isNotEmpty) ? albumName : null,
      durationSeconds: durationSeconds,
      rawPlainLyrics: cleanPlain,
      rawSyncedLyrics: cleanSynced,
      isInstrumental: instrumental,
    );
  }

  List<LyricsSearchCandidate> _scoreDeduplicateAndRank(
    List<_RawLrcCandidate> rawList, {
    required String queryTitle,
    required String queryArtist,
    int? targetDurationSeconds,
  }) {
    final normalizedQueryTitle = _normalizeForScore(_smartCleanTitle(queryTitle));
    final normalizedQueryArtist =
        _normalizeForScore(_smartCleanArtist(queryArtist));
    final queryTokens = _tokenize(normalizedQueryTitle);
    final artistTokens = _tokenize(normalizedQueryArtist);
    final targetDescriptors = _extractDescriptors(queryTitle);

    final dedup = <String, LyricsSearchCandidate>{};

    for (final raw in rawList) {
      final parsedSynced = (raw.preParsedLyrics?.synced != null)
          ? raw.preParsedLyrics!.synced
          : (raw.rawSyncedLyrics != null && raw.rawSyncedLyrics!.isNotEmpty)
          ? parseLrc(raw.rawSyncedLyrics!)
          : null;

      final lyricsObj = raw.preParsedLyrics ??
          Lyrics(
            source: raw.source,
            plain: raw.rawPlainLyrics,
            synced: (parsedSynced != null && parsedSynced.isNotEmpty)
                ? parsedSynced
                : null,
          );

      if (lyricsObj.isEmpty && !raw.isInstrumental) continue;

      final candTitleNorm =
          _normalizeForScore(_smartCleanTitle(raw.trackName));
      final candArtistNorm =
          _normalizeForScore(_smartCleanArtist(raw.artistName));

      double score = 0;

      // 1. Title similarity
      if (candTitleNorm.isNotEmpty && normalizedQueryTitle.isNotEmpty) {
        if (candTitleNorm == normalizedQueryTitle) {
          score += 50;
        } else if (candTitleNorm.contains(normalizedQueryTitle) ||
            normalizedQueryTitle.contains(candTitleNorm)) {
          score += 30;
        }
        final overlap = _jaccardSimilarity(queryTokens, _tokenize(candTitleNorm));
        score += overlap * 35;
      }

      // 2. Artist similarity
      if (candArtistNorm.isNotEmpty && normalizedQueryArtist.isNotEmpty) {
        if (candArtistNorm == normalizedQueryArtist) {
          score += 30;
        } else if (candArtistNorm.contains(normalizedQueryArtist) ||
            normalizedQueryArtist.contains(candArtistNorm)) {
          score += 18;
        }
        final overlap =
            _jaccardSimilarity(artistTokens, _tokenize(candArtistNorm));
        score += overlap * 20;
      }

      // 3. Duration closeness
      if (targetDurationSeconds != null &&
          targetDurationSeconds > 0 &&
          raw.durationSeconds != null &&
          raw.durationSeconds! > 0) {
        final diff = (targetDurationSeconds - raw.durationSeconds!).abs();
        if (diff <= 2) {
          score += 30;
        } else if (diff <= 5) {
          score += 18;
        } else if (diff <= 15) {
          score += 6;
        } else if (diff > 30) {
          score -= 22;
        }
      }

      // 4. Prefer synced lines & real vocals over instrumental-only records
      if (lyricsObj.isSynced) {
        score += 25;
      }
      if (!raw.isInstrumental && !lyricsObj.isEmpty) {
        score += 10;
      } else if (raw.isInstrumental && lyricsObj.isEmpty) {
        score -= 15;
      }

      // 5. Variant descriptor match (remix / live / acoustic / language)
      final candDescriptors = _extractDescriptors(raw.trackName);
      for (final d in targetDescriptors) {
        if (candDescriptors.contains(d)) {
          score += 15;
        } else {
          score -= 10;
        }
      }
      for (final d in candDescriptors) {
        if (!targetDescriptors.contains(d)) {
          score -= 12;
        }
      }

      // Dedup signature based on synced status, source, and text prefix/length
      final textSig = lyricsObj.text.trim().replaceAll(RegExp(r'\s+'), ' ');
      final head = textSig.length > 80 ? textSig.substring(0, 80) : textSig;
      final dedupKey =
          '${raw.source}|${lyricsObj.isSynced}|$candTitleNorm|$candArtistNorm|$head';

      final candidate = LyricsSearchCandidate(
        id: raw.id,
        trackName: raw.trackName,
        artistName: raw.artistName,
        albumName: raw.albumName,
        durationSeconds: raw.durationSeconds,
        lyrics: lyricsObj,
        rawSyncedLyrics: raw.rawSyncedLyrics,
        rawPlainLyrics: raw.rawPlainLyrics,
        isInstrumental: raw.isInstrumental,
        score: score,
      );

      final existing = dedup[dedupKey];
      if (existing == null || candidate.score > existing.score) {
        dedup[dedupKey] = candidate;
      }
    }

    final sorted = dedup.values.toList()
      ..sort((a, b) {
        final cmp = b.score.compareTo(a.score);
        if (cmp != 0) return cmp;
        if (a.hasSynced != b.hasSynced) return a.hasSynced ? -1 : 1;
        return b.lyrics.text.length.compareTo(a.lyrics.text.length);
      });

    return sorted;
  }

  String _smartCleanTitle(String raw) {
    var t = cleanTitle(raw);
    t = t.replaceFirst(_leadingTrackNumber, '');
    return t.trim().isEmpty ? raw.trim() : t.trim();
  }

  String _stripAllBrackets(String raw) {
    final cleaned = raw.replaceAll(_anyBracketContent, '').replaceAll(RegExp(r'\s+'), ' ').trim();
    return cleaned.isEmpty ? raw.trim() : cleaned;
  }

  String _smartCleanArtist(String raw) {
    var a = cleanArtist(raw);
    if (a.contains('&')) {
      final first = a.split('&').first.trim();
      if (first.isNotEmpty) a = first;
    }
    return a.replaceAll(_featTokens, '').replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  String _normalizeForScore(String input) {
    return foldDiacritics(input)
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  Set<String> _tokenize(String normalized) {
    if (normalized.isEmpty) return const <String>{};
    return normalized
        .split(' ')
        .where((token) => token.length > 1)
        .toSet();
  }

  double _jaccardSimilarity(Set<String> a, Set<String> b) {
    if (a.isEmpty || b.isEmpty) return 0;
    final intersection = a.intersection(b).length;
    final union = a.union(b).length;
    if (union == 0) return 0;
    return math.min<double>(1, intersection / union);
  }

  Set<String> _extractDescriptors(String input) {
    final lower = input.toLowerCase();
    return _variantDescriptors.where(lower.contains).toSet();
  }
}

class _RawLrcCandidate {
  const _RawLrcCandidate({
    required this.id,
    required this.source,
    required this.trackName,
    required this.artistName,
    this.albumName,
    this.durationSeconds,
    this.rawPlainLyrics,
    this.rawSyncedLyrics,
    this.preParsedLyrics,
    this.isInstrumental = false,
  });

  final String id;
  final String source;
  final String trackName;
  final String artistName;
  final String? albumName;
  final int? durationSeconds;
  final String? rawPlainLyrics;
  final String? rawSyncedLyrics;
  final Lyrics? preParsedLyrics;
  final bool isInstrumental;
}
