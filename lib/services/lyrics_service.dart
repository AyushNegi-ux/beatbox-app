import 'dart:convert';
import 'package:http/http.dart' as http;

class LyricLine {
  final Duration time;
  final String text;

  LyricLine({required this.time, required this.text});
}

class LyricsResult {
  final List<LyricLine> syncedLines;
  final String? plainLyrics;

  LyricsResult({required this.syncedLines, this.plainLyrics});

  bool get hasSynced => syncedLines.isNotEmpty;
  bool get hasAny =>
      syncedLines.isNotEmpty || (plainLyrics != null && plainLyrics!.isNotEmpty);
}

/// Fetches free synced & plain lyrics from LRCLIB (lrclib.net) — no API key needed.
class LyricsService {
  static final Map<String, LyricsResult> _cache = {};

  static Future<LyricsResult> fetchLyrics({
    required String title,
    required String artist,
  }) async {
    // Clean movie/version tags like "(From ...)" for better matching
    final cleanTitle = title.replaceAll(RegExp(r'\s*\(.*?\)'), '').trim();
    final primaryArtist = artist.split(',').first.trim();
    final cacheKey = '${cleanTitle.toLowerCase()}|${primaryArtist.toLowerCase()}';

    if (_cache.containsKey(cacheKey)) {
      return _cache[cacheKey]!;
    }

    try {
      final uri = Uri.https('lrclib.net', '/api/get', {
        'track_name': cleanTitle,
        'artist_name': primaryArtist,
      });

      final res = await http.get(uri, headers: {
        'User-Agent': 'BeatBox-Flutter/2.0',
      }).timeout(const Duration(seconds: 8));

      if (res.statusCode == 200) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        final syncedRaw = json['syncedLyrics'] as String?;
        final plainRaw = json['plainLyrics'] as String?;
        final parsed = _parseLrc(syncedRaw ?? '');
        final result = LyricsResult(
          syncedLines: parsed,
          plainLyrics: plainRaw,
        );
        _cache[cacheKey] = result;
        return result;
      }

      // Fallback: search endpoint if exact match wasn't found
      final searchUri = Uri.https('lrclib.net', '/api/search', {
        'q': '$cleanTitle $primaryArtist',
      });
      final searchRes = await http.get(searchUri, headers: {
        'User-Agent': 'BeatBox-Flutter/2.0',
      }).timeout(const Duration(seconds: 8));

      if (searchRes.statusCode == 200) {
        final list = jsonDecode(searchRes.body) as List<dynamic>;
        if (list.isNotEmpty) {
          final first = list.first as Map<String, dynamic>;
          final syncedRaw = first['syncedLyrics'] as String?;
          final plainRaw = first['plainLyrics'] as String?;
          final result = LyricsResult(
            syncedLines: _parseLrc(syncedRaw ?? ''),
            plainLyrics: plainRaw,
          );
          _cache[cacheKey] = result;
          return result;
        }
      }
    } catch (_) {
      // Ignore network errors for lyrics
    }

    return LyricsResult(syncedLines: []);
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
