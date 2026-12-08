import 'dart:convert';
import 'package:http/http.dart' as http;

class LyricLine {
  final Duration time;
  final String text;

  LyricLine({required this.time, required this.text});
}

class LyricsResult {
  final String provider;
  final List<LyricLine> syncedLines;
  final String? plainLyrics;

  LyricsResult({
    required this.provider,
    required this.syncedLines,
    this.plainLyrics,
  });

  bool get hasSynced => syncedLines.isNotEmpty;
  bool get hasAny =>
      syncedLines.isNotEmpty || (plainLyrics != null && plainLyrics!.trim().isNotEmpty);
}

/// Fetches multiple switchable lyrics options across LRCLIB, JioSaavn Lyrics,
/// and Lyrics.ovh (all free, zero API keys required).
class LyricsService {
  static final Map<String, List<LyricsResult>> _cache = {};

  static String _cleanSongTitle(String title) {
    return title
        .replaceAll(RegExp(r'\s*\(.*?\)|\s*\[.*?\]'), '')
        .replaceAll(RegExp(r'\s*-\s*From\s+.*', caseSensitive: false), '')
        .trim();
  }

  static Future<List<LyricsResult>> fetchAllLyrics({
    required String songId,
    required String title,
    required String artist,
    String? customQuery,
  }) async {
    final cleanTitle = customQuery != null && customQuery.trim().isNotEmpty
        ? customQuery.trim()
        : _cleanSongTitle(title);
    final primaryArtist = artist.split(',').first.trim();
    final cacheKey =
        '${songId}|${cleanTitle.toLowerCase()}|${primaryArtist.toLowerCase()}';

    if (_cache.containsKey(cacheKey)) {
      return _cache[cacheKey]!;
    }

    final results = await Future.wait([
      _fetchFromLrcLib(cleanTitle, primaryArtist),
      _fetchFromJioSaavn(songId),
      _fetchFromLyricsOvh(cleanTitle, primaryArtist),
    ]);

    final combined = <LyricsResult>[];
    final seenPayloads = <String>{};

    for (final list in results) {
      for (final item in list) {
        if (!item.hasAny) continue;
        final signature = item.hasSynced
            ? item.syncedLines.take(3).map((e) => e.text).join('|')
            : (item.plainLyrics ?? '').substring(
                0,
                (item.plainLyrics ?? '').length.clamp(0, 60),
              );
        if (seenPayloads.add(signature)) {
          combined.add(item);
        }
      }
    }

    _cache[cacheKey] = combined;
    return combined;
  }

  static Future<List<LyricsResult>> _fetchFromLrcLib(
    String cleanTitle,
    String primaryArtist,
  ) async {
    final list = <LyricsResult>[];
    try {
      final getUri = Uri.https('lrclib.net', '/api/get', {
        'track_name': cleanTitle,
        'artist_name': primaryArtist,
      });
      final getRes = await http
          .get(getUri, headers: {'User-Agent': 'BeatBox-Flutter/2.0'})
          .timeout(const Duration(seconds: 7));

      if (getRes.statusCode == 200) {
        final json = jsonDecode(getRes.body) as Map<String, dynamic>;
        final synced = _parseLrc(json['syncedLyrics'] as String? ?? '');
        final plain = json['plainLyrics'] as String?;
        final item = LyricsResult(
          provider: synced.isNotEmpty ? 'LRCLIB (Synced)' : 'LRCLIB',
          syncedLines: synced,
          plainLyrics: plain,
        );
        if (item.hasAny) list.add(item);
      }

      // Also fetch alternative matches so user can switch versions
      final searchUri = Uri.https('lrclib.net', '/api/search', {
        'q': '$cleanTitle $primaryArtist',
      });
      final searchRes = await http
          .get(searchUri, headers: {'User-Agent': 'BeatBox-Flutter/2.0'})
          .timeout(const Duration(seconds: 7));

      if (searchRes.statusCode == 200) {
        final items = jsonDecode(searchRes.body) as List<dynamic>;
        int altIdx = 1;
        for (final raw in items.take(4)) {
          final m = raw as Map<String, dynamic>;
          final synced = _parseLrc(m['syncedLyrics'] as String? ?? '');
          final plain = m['plainLyrics'] as String?;
          final item = LyricsResult(
            provider: synced.isNotEmpty
                ? 'LRCLIB Synced #$altIdx'
                : 'LRCLIB Plain #$altIdx',
            syncedLines: synced,
            plainLyrics: plain,
          );
          if (item.hasAny) {
            list.add(item);
            altIdx++;
          }
        }
      }
    } catch (_) {}
    return list;
  }

  static Future<List<LyricsResult>> _fetchFromJioSaavn(String songId) async {
    if (songId.isEmpty || songId.startsWith('radio_')) return [];
    try {
      final uri = Uri.https('www.jiosaavn.com', '/api.php', {
        '__call': 'lyrics.getLyrics',
        'ctx': 'web6dot0',
        'api_version': '4',
        '_format': 'json',
        '_marker': '0',
        'lyrics_id': songId,
      });
      final res = await http.get(uri, headers: {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/124.0.0.0 Safari/537.36',
      }).timeout(const Duration(seconds: 7));

      if (res.statusCode == 200) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        final rawLyrics = json['lyrics']?.toString() ?? '';
        if (rawLyrics.trim().isNotEmpty) {
          final clean = rawLyrics
              .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
              .replaceAll('&quot;', '"')
              .replaceAll('&amp;', '&')
              .replaceAll('&#039;', "'")
              .trim();
          return [
            LyricsResult(
              provider: 'JioSaavn Official',
              syncedLines: [],
              plainLyrics: clean,
            ),
          ];
        }
      }
    } catch (_) {}
    return [];
  }

  static Future<List<LyricsResult>> _fetchFromLyricsOvh(
    String cleanTitle,
    String primaryArtist,
  ) async {
    if (primaryArtist.isEmpty || cleanTitle.isEmpty) return [];
    try {
      final uri = Uri.https(
        'api.lyrics.ovh',
        '/v1/${Uri.encodeComponent(primaryArtist)}/${Uri.encodeComponent(cleanTitle)}',
      );
      final res = await http
          .get(uri, headers: {'User-Agent': 'BeatBox-Flutter/2.0'})
          .timeout(const Duration(seconds: 7));

      if (res.statusCode == 200) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        final lyrics = json['lyrics']?.toString().trim() ?? '';
        if (lyrics.isNotEmpty) {
          return [
            LyricsResult(
              provider: 'Lyrics.ovh',
              syncedLines: [],
              plainLyrics: lyrics,
            ),
          ];
        }
      }
    } catch (_) {}
    return [];
  }

  static List<LyricLine> _parseLrc(String lrc) {
    if (lrc.trim().isEmpty) return [];
    final lines = <LyricLine>[];
    final regex = RegExp(r'\[(\d{2}):(\d{2})(?:\.(\d{2,3}))?\]\s*(.*)');

    for (final rawLine in lrc.split('\n')) {
      final match = regex.firstMatch(rawLine.trim());
      if (match == null) continue;
      final mins = int.tryParse(match.group(1) ?? '0') ?? 0;
      final secs = int.tryParse(match.group(2) ?? '0') ?? 0;
      final fracStr = match.group(3) ?? '0';
      final ms = fracStr.length == 2
          ? (int.tryParse(fracStr) ?? 0) * 10
          : (int.tryParse(fracStr) ?? 0);
      final text = (match.group(4) ?? '').trim();
      if (text.isEmpty) continue;

      lines.add(
        LyricLine(
          time: Duration(minutes: mins, seconds: secs, milliseconds: ms),
          text: text,
        ),
      );
    }
    return lines;
  }
}
