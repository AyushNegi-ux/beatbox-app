import 'dart:convert';
import 'package:dart_des/dart_des.dart';
import 'package:http/http.dart' as http;

class SongItem {
  final String id;
  final String title;
  final String artist;
  final String album;
  final String thumbnail;
  final String streamUrl;
  final int durationSeconds;
  final String? localPath;

  SongItem({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.thumbnail,
    required this.streamUrl,
    required this.durationSeconds,
    this.localPath,
  });

  SongItem copyWith({String? localPath, bool clearLocalPath = false}) {
    return SongItem(
      id: id,
      title: title,
      artist: artist,
      album: album,
      thumbnail: thumbnail,
      streamUrl: streamUrl,
      durationSeconds: durationSeconds,
      localPath: clearLocalPath ? null : (localPath ?? this.localPath),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artist': artist,
        'album': album,
        'thumbnail': thumbnail,
        'streamUrl': streamUrl,
        'durationSeconds': durationSeconds,
        'localPath': localPath,
      };

  factory SongItem.fromJson(Map<String, dynamic> json) => SongItem(
        id: json['id'] as String,
        title: json['title'] as String,
        artist: json['artist'] as String? ?? 'Unknown Artist',
        album: json['album'] as String? ?? '',
        thumbnail: json['thumbnail'] as String? ?? '',
        streamUrl: json['streamUrl'] as String? ?? '',
        durationSeconds: (json['durationSeconds'] as num?)?.toInt() ?? 0,
        localPath: json['localPath'] as String?,
      );
}

/// Direct JioSaavn API client using the same api.php + DES-ECB decryption
/// approach as cyberboysumanjay/JioSaavnAPI, running natively with no server.
class JioSaavnService {
  static const String _desKey = '38346591';
  static const Map<String, String> _headers = {
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
    'Accept': 'application/json, text/plain, */*',
  };

  static String _decodeHtml(String text) {
    return text
        .replaceAll('&quot;', '"')
        .replaceAll('&amp;', '&')
        .replaceAll('&#039;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }

  static String decryptMediaUrl(String encryptedUrl, {bool highQuality = true}) {
    final encryptedBytes = base64.decode(encryptedUrl);
    final des = DES(
      key: utf8.encode(_desKey),
      mode: DESMode.ECB,
      paddingType: DESPaddingType.PKCS7,
    );
    final decryptedBytes = des.decrypt(encryptedBytes);
    var url = utf8.decode(decryptedBytes);

    url = url.replaceFirst('http://', 'https://');
    if (highQuality) {
      url = url
          .replaceAll('_96.mp4', '_320.mp4')
          .replaceAll('_160.mp4', '_320.mp4');
    } else {
      url = url.replaceAll('_96.mp4', '_160.mp4');
    }
    return url;
  }

  static Future<List<SongItem>> searchSongs(String query) async {
    final uri = Uri.https('www.jiosaavn.com', '/api.php', {
      '__call': 'search.getResults',
      '_format': 'json',
      '_marker': '0',
      'api_version': '4',
      'ctx': 'web6dot0',
      'n': '25',
      'p': '1',
      'q': query,
    });

    final response =
        await http.get(uri, headers: _headers).timeout(const Duration(seconds: 12));

    if (response.statusCode != 200) {
      throw Exception('JioSaavn returned HTTP ${response.statusCode}');
    }

    final Map<String, dynamic> data =
        jsonDecode(response.body) as Map<String, dynamic>;
    final List<dynamic> results = (data['results'] as List<dynamic>?) ?? [];

    final List<SongItem> songs = [];
    for (final raw in results) {
      if (raw is! Map<String, dynamic>) continue;
      final moreInfo = raw['more_info'] as Map<String, dynamic>? ?? {};
      final encryptedUrl = moreInfo['encrypted_media_url'] as String?;
      if (encryptedUrl == null || encryptedUrl.isEmpty) continue;

      final has320 = moreInfo['320kbps']?.toString() == 'true';
      String streamUrl;
      try {
        streamUrl = decryptMediaUrl(encryptedUrl, highQuality: has320);
      } catch (_) {
        continue;
      }

      // Extract primary artists
      String artist = 'Unknown Artist';
      final artistMap = moreInfo['artistMap'] as Map<String, dynamic>?;
      final primaryArtists = artistMap?['primary_artists'] as List<dynamic>?;
      if (primaryArtists != null && primaryArtists.isNotEmpty) {
        artist = primaryArtists
            .map((a) => (a as Map<String, dynamic>)['name']?.toString() ?? '')
            .where((n) => n.isNotEmpty)
            .join(', ');
      } else if (raw['subtitle'] != null) {
        artist = raw['subtitle'].toString();
      }

      final image = (raw['image']?.toString() ?? '')
          .replaceAll('150x150', '500x500')
          .replaceAll('50x50', '500x500')
          .replaceFirst('http://', 'https://');

      songs.add(
        SongItem(
          id: raw['id']?.toString() ?? DateTime.now().millisecondsSinceEpoch.toString(),
          title: _decodeHtml(raw['title']?.toString() ?? 'Untitled'),
          artist: _decodeHtml(artist),
          album: _decodeHtml(moreInfo['album']?.toString() ?? ''),
          thumbnail: image,
          streamUrl: streamUrl,
          durationSeconds: int.tryParse(moreInfo['duration']?.toString() ?? '0') ?? 0,
        ),
      );
    }

    return songs;
  }
}
