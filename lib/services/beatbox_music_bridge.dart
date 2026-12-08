import 'dart:async';
import 'dart:io';

import 'package:beatbox/main.dart' show logger;
import 'package:beatbox/services/jiosaavn_service.dart';
import 'package:beatbox/services/settings_manager.dart';
import 'package:http/http.dart' as http;

final Map<String, String> _saavnStreamUrlsById = <String, String>{};
final Map<String, SongItem> _saavnSongsById = <String, SongItem>{};
final Map<String, Map<String, dynamic>> _songMetadataById =
    <String, Map<String, dynamic>>{};

String _normalizeSongTitle(String title) {
  return title
      .toLowerCase()
      .replaceAll(RegExp(r'\(.*?\)|\[.*?\]'), '')
      .replaceAll(
        RegExp(
          r'\b(remix|lofi|slowed|reverb|unplugged|cover|karaoke|instrumental|version)\b',
        ),
        '',
      )
      .replaceAll(RegExp(r'[^a-z0-9 ]'), '')
      .trim();
}

void rememberSongMetadata(Map song) {
  final id = song['ytid']?.toString().trim();
  if (id == null || id.isEmpty) return;

  final existing = _songMetadataById[id] ?? <String, dynamic>{};
  final merged = <String, dynamic>{
    ...existing,
    for (final entry in song.entries)
      if (entry.value != null) entry.key.toString(): entry.value,
  };
  _songMetadataById[id] = merged;

  final streamUrl = merged['streamUrl']?.toString().trim();
  if (streamUrl != null && streamUrl.startsWith('http')) {
    _saavnStreamUrlsById[id] = streamUrl;
  }
}

Map<String, dynamic>? getKnownSongMetadata(String songId) {
  final cached = _songMetadataById[songId];
  return cached == null ? null : Map<String, dynamic>.from(cached);
}

String applyAudioQualityToSaavnUrl(String rawUrl) {
  final quality = audioQualitySetting.value;
  if (quality == 'low') {
    return rawUrl
        .replaceAll('_320.mp4', '_96.mp4')
        .replaceAll('_160.mp4', '_96.mp4');
  }
  if (quality == 'medium') {
    return rawUrl.replaceAll('_320.mp4', '_160.mp4');
  }
  return rawUrl;
}

Map<String, dynamic> songItemToBeatBoxMap(int index, SongItem song) {
  _saavnSongsById[song.id] = song;
  if (song.streamUrl.isNotEmpty) {
    _saavnStreamUrlsById[song.id] = song.streamUrl;
  }

  final primaryArtist = song.artist
      .split(',')
      .map((e) => e.trim())
      .firstWhere((e) => e.isNotEmpty, orElse: () => '');

  final map = <String, dynamic>{
    'id': index,
    'ytid': song.id,
    'title': song.title,
    'artist': song.artist,
    'album': song.album,
    if (primaryArtist.isNotEmpty) 'artistId': primaryArtist,
    'videoAuthor': song.artist,
    'image': song.thumbnail,
    'lowResImage': song.thumbnail,
    'highResImage': song.thumbnail,
    'duration': song.durationSeconds,
    'isLive': false,
    'streamUrl': song.streamUrl,
    'source': 'jiosaavn',
  };

  _songMetadataById[song.id] = map;
  return map;
}

bool isJioSaavnSong(String songId, {Map? songData}) {
  if (songData != null) {
    if (songData['source']?.toString() == 'jiosaavn') return true;
    final url = songData['streamUrl']?.toString() ?? '';
    if (url.startsWith('http')) return true;
  }
  if (_saavnSongsById.containsKey(songId) ||
      _saavnStreamUrlsById.containsKey(songId)) {
    return true;
  }
  return _songMetadataById[songId]?['source']?.toString() == 'jiosaavn';
}

void invalidateJioSaavnStreamCache(String songId) {
  _saavnStreamUrlsById.remove(songId);
  _songMetadataById[songId]?.remove('streamUrl');
}

String? getCachedJioSaavnStreamUrl(String songId, {Map? songData}) {
  final direct = songData?['streamUrl']?.toString().trim();
  if (direct != null && direct.startsWith('http')) {
    return applyAudioQualityToSaavnUrl(direct);
  }
  final mem = _saavnStreamUrlsById[songId];
  if (mem != null && mem.startsWith('http')) {
    return applyAudioQualityToSaavnUrl(mem);
  }
  final stored = _songMetadataById[songId]?['streamUrl']?.toString().trim();
  if (stored != null && stored.startsWith('http')) {
    return applyAudioQualityToSaavnUrl(stored);
  }
  return null;
}

Future<List<Map<String, dynamic>>> searchSongsViaJioSaavn(
  String query,
) async {
  final clean = query.trim();
  if (clean.isEmpty) return <Map<String, dynamic>>[];

  try {
    final items = await JioSaavnService.searchSongs(clean);
    return <Map<String, dynamic>>[
      for (var i = 0; i < items.length; i++) songItemToBeatBoxMap(i, items[i]),
    ];
  } catch (e, stackTrace) {
    logger.log(
      'JioSaavn search error for "$clean"',
      error: e,
      stackTrace: stackTrace,
    );
    return <Map<String, dynamic>>[];
  }
}

Future<String?> resolveJioSaavnStreamUrl(
  String songId, {
  Map? songData,
  bool skipMemoryCache = false,
}) async {
  if (songData != null) {
    rememberSongMetadata(songData);
  }

  if (!skipMemoryCache) {
    final cached = getCachedJioSaavnStreamUrl(songId, songData: songData);
    if (cached != null && cached.isNotEmpty) {
      return cached;
    }
  }

  final meta = songData ?? _songMetadataById[songId];
  final title = meta?['title']?.toString().trim() ?? '';
  final artist = meta?['artist']?.toString().trim() ?? '';
  final query = '$title $artist'.trim().isNotEmpty
      ? '$title $artist'.trim()
      : title;
  if (query.isEmpty) return null;

  try {
    final results = await JioSaavnService.searchSongs(query);
    if (results.isEmpty) return null;

    SongItem? chosen;
    for (final item in results) {
      songItemToBeatBoxMap(0, item);
      if (item.id == songId) {
        chosen = item;
        break;
      }
    }

    if (chosen == null && title.isNotEmpty) {
      final normTarget = _normalizeSongTitle(title);
      for (final item in results) {
        if (_normalizeSongTitle(item.title) == normTarget) {
          chosen = item;
          break;
        }
      }
    }

    chosen ??= results.first;
    _saavnStreamUrlsById[songId] = chosen.streamUrl;
    _saavnSongsById[songId] = chosen;
    return applyAudioQualityToSaavnUrl(chosen.streamUrl);
  } catch (e, stackTrace) {
    logger.log(
      'Failed to resolve JioSaavn stream URL for $songId',
      error: e,
      stackTrace: stackTrace,
    );
    return null;
  }
}

Future<List<Map<String, dynamic>>> getHomeRecommendedSongsFromJioSaavn({
  List? likedSongs,
  List? recentSongs,
  bool preferRecent = false,
}) async {
  final queries = <String>[];
  if (preferRecent && recentSongs != null && recentSongs.isNotEmpty) {
    for (final s in recentSongs.whereType<Map>().take(2)) {
      final artist = (s['artist']?.toString() ?? '').split(',').first.trim();
      if (artist.isNotEmpty) queries.add('$artist hits');
    }
  }
  if (queries.isEmpty && likedSongs != null && likedSongs.isNotEmpty) {
    final first = likedSongs.whereType<Map>().firstOrNull;
    final artist = (first?['artist']?.toString() ?? '').split(',').first.trim();
    if (artist.isNotEmpty) queries.add('$artist hits');
  }
  queries.addAll(const <String>[
    'Trending Hindi Top Hits',
    'Top Bollywood Hits',
  ]);

  final collected = <Map<String, dynamic>>[];
  final seenIds = <String>{};
  final seenTitles = <String>{};

  for (final q in queries.take(2)) {
    final batch = await searchSongsViaJioSaavn(q);
    for (final item in batch) {
      final id = item['ytid']?.toString() ?? '';
      final normTitle = _normalizeSongTitle(item['title']?.toString() ?? '');
      if (id.isNotEmpty && seenIds.add(id) && seenTitles.add(normTitle)) {
        collected.add(item);
      }
      if (collected.length >= 15) return collected;
    }
  }
  return collected;
}

Future<Map<String, dynamic>?> findSimilarSongViaJioSaavn(
  String seedSongId, {
  Map? seedSong,
  Set<String> excludedIds = const <String>{},
}) async {
  final meta = seedSong ?? _songMetadataById[seedSongId];
  final seedTitle = meta?['title']?.toString() ?? '';
  final seedArtist = (meta?['artist']?.toString() ?? '').split(',').first.trim();
  final query = seedArtist.isNotEmpty
      ? '$seedArtist hits'
      : (seedTitle.isNotEmpty ? seedTitle : 'Trending Hindi Top Hits');

  final candidates = await searchSongsViaJioSaavn(query);
  final seedNormTitle = _normalizeSongTitle(seedTitle);

  for (final item in candidates) {
    final id = item['ytid']?.toString() ?? '';
    if (id.isEmpty || id == seedSongId || excludedIds.contains(id)) {
      continue;
    }
    final candNormTitle = _normalizeSongTitle(item['title']?.toString() ?? '');
    if (seedNormTitle.isNotEmpty && candNormTitle == seedNormTitle) {
      continue;
    }
    return item;
  }
  return null;
}

Future<Map<String, dynamic>?> buildArtistProfileFromJioSaavn(
  String artistLookup, {
  String? preferredName,
  String? preferredImage,
}) async {
  final name = (preferredName != null && preferredName.trim().isNotEmpty)
      ? preferredName.trim()
      : artistLookup.replaceFirst('jiosaavn_artist:', '').trim();
  if (name.isEmpty) return null;

  final songs = await searchSongsViaJioSaavn(name);
  if (songs.isEmpty) return null;

  final image = (preferredImage != null && preferredImage.isNotEmpty)
      ? preferredImage
      : (songs.first['highResImage']?.toString() ?? '');

  return <String, dynamic>{
    'ytid': artistLookup,
    'title': name,
    'image': image,
    'source': 'jiosaavn-artist',
    'isArtist': true,
    'isVerifiedArtist': true,
    'description': 'Top songs on BeatBox',
    'monthlyListeners': null,
    'topSongs': <Map<String, dynamic>>[
      for (final song in songs) <String, dynamic>{'song': song, 'playCount': null},
    ],
    'releases': <Map<String, dynamic>>[],
    'relatedArtists': <Map<String, dynamic>>[],
    'list': songs,
  };
}

Future<({int bitrateKbps, String codec})?> downloadDirectAudioToFile(
  String url,
  File audioFile,
) async {
  final client = http.Client();
  IOSink? sink;
  try {
    final request = http.Request('GET', Uri.parse(url));
    final streamed = await client.send(request).timeout(
      const Duration(seconds: 30),
    );
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw HttpException('HTTP ${streamed.statusCode}');
    }
    sink = audioFile.openWrite();
    await streamed.stream.pipe(sink);
    await sink.flush();
    await sink.close();
    sink = null;

    final bitrate = url.contains('_320.')
        ? 320
        : url.contains('_160.')
        ? 160
        : 96;
    return (bitrateKbps: bitrate, codec: 'mp4a');
  } finally {
    try {
      await sink?.close();
    } catch (_) {}
    client.close();
  }
}
