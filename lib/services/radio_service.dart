import 'dart:convert';
import 'package:http/http.dart' as http;

class RadioStation {
  final String id;
  final String name;
  final String streamUrl;
  final String favicon;
  final String country;
  final String tags;

  RadioStation({
    required this.id,
    required this.name,
    required this.streamUrl,
    required this.favicon,
    required this.country,
    required this.tags,
  });
}

/// Fetches free live internet radio stations from Radio Browser API (zero API key).
class RadioService {
  static Future<List<RadioStation>> fetchStations({String tag = 'hindi'}) async {
    try {
      final uri = Uri.https(
        'de1.api.radio-browser.info',
        '/json/stations/bytag/$tag',
        {'limit': '12', 'order': 'votes', 'reverse': 'true', 'hidebroken': 'true'},
      );
      final res = await http
          .get(uri, headers: {'User-Agent': 'BeatBox-Flutter/2.0'})
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return [];

      final List<dynamic> data = jsonDecode(res.body) as List<dynamic>;
      return data
          .map((raw) => raw as Map<String, dynamic>)
          .where((m) =>
              (m['url_resolved']?.toString() ?? '').startsWith('https://'))
          .map(
            (m) => RadioStation(
              id: m['stationuuid']?.toString() ?? '',
              name: (m['name']?.toString() ?? 'Live Radio').trim(),
              streamUrl: m['url_resolved']?.toString() ?? '',
              favicon: m['favicon']?.toString() ?? '',
              country: m['country']?.toString() ?? '',
              tags: m['tags']?.toString() ?? tag,
            ),
          )
          .toList();
    } catch (_) {
      return [];
    }
  }
}
