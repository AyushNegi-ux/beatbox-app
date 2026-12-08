import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'screens/now_playing_screen.dart';
import 'screens/settings_screen.dart';
import 'services/jiosaavn_service.dart';
import 'services/radio_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await JustAudioBackground.init(
    androidNotificationChannelId: 'com.beatbox.music.channel.audio',
    androidNotificationChannelName: 'BeatBox Playback',
    androidNotificationOngoing: true,
  );
  runApp(const BeatBoxApp());
}

class UserPlaylist {
  final String id;
  final String name;
  final List<SongItem> songs;

  UserPlaylist({
    required this.id,
    required this.name,
    required this.songs,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'songs': songs.map((s) => s.toJson()).toList(),
      };

  factory UserPlaylist.fromJson(Map<String, dynamic> json) => UserPlaylist(
        id: json['id'] as String,
        name: json['name'] as String,
        songs: ((json['songs'] as List<dynamic>?) ?? [])
            .map((e) => SongItem.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class BeatBoxApp extends StatelessWidget {
  const BeatBoxApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'BeatBox',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF121212),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF1DB954),
          secondary: Color(0xFF1DB954),
          surface: Color(0xFF181818),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF121212),
          elevation: 0,
        ),
      ),
      home: const BeatBoxHome(),
    );
  }
}

class BeatBoxLogo extends StatelessWidget {
  final Color accentColor;
  const BeatBoxLogo({super.key, required this.accentColor});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: accentColor,
            boxShadow: [
              BoxShadow(
                color: accentColor.withOpacity(0.45),
                blurRadius: 10,
                spreadRadius: 1,
              ),
            ],
          ),
          child: const Icon(
            Icons.graphic_eq_rounded,
            color: Colors.black,
            size: 20,
          ),
        ),
        const SizedBox(width: 9),
        RichText(
          text: TextSpan(
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.5,
            ),
            children: [
              const TextSpan(text: 'Beat', style: TextStyle(color: Colors.white)),
              TextSpan(text: 'Box', style: TextStyle(color: accentColor)),
            ],
          ),
        ),
      ],
    );
  }
}

class BeatBoxHome extends StatefulWidget {
  const BeatBoxHome({super.key});

  @override
  State<BeatBoxHome> createState() => _BeatBoxHomeState();
}

class _BeatBoxHomeState extends State<BeatBoxHome> {
  final AndroidEqualizer _equalizer = AndroidEqualizer();
  final AndroidLoudnessEnhancer _loudnessEnhancer = AndroidLoudnessEnhancer();
  late final AudioPlayer _player;
  final ConcatenatingAudioSource _playlistSource =
      ConcatenatingAudioSource(children: []);
  final TextEditingController _searchController = TextEditingController();

  int _tabIndex = 0; // 0 = Home, 1 = Search, 2 = Library
  int _libraryFilter = 0; // 0 = Playlists, 1 = Liked, 2 = Offline
  UserPlaylist? _selectedPlaylist;

  bool _isSearching = false;
  bool _isLoadingHome = true;
  bool _isLoadingAudio = false;
  bool _isFullPlayerOpen = false;
  String? _errorMsg;

  List<SongItem> _trendingSongs = [];
  List<SongItem> _romanticSongs = [];
  List<SongItem> _recentlyPlayed = [];
  List<SongItem> _searchResults = [];
  List<SongItem> _likedSongs = [];
  List<SongItem> _downloadedSongs = [];
  List<UserPlaylist> _playlists = [];
  List<RadioStation> _radioStations = [];
  List<String> _searchHistory = [];
  List<SongItem> _speedDialPins = [];
  List<String> _blockedArtists = [];
  bool _lowDataMode = false;
  Map<String, int> _songPlayCounts = {};
  final Set<String> _downloadingIds = {};

  List<SongItem> _queue = [];
  int _currentIndex = -1;

  // Playback & Sound settings
  bool _isPlaying = false;
  bool _shuffle = false;
  bool _repeat = false;
  int _crossfadeSeconds = 5;
  int _crossfadeTriggeredIndex = -1;
  bool _isCrossfading = false;
  double _playbackSpeed = 1.0;
  double _playbackPitch = 1.0;
  bool _skipSilence = false;
  double _volumeBoostDb = 0.0;
  String _eqPreset = 'Flat';

  // Look & Feel settings
  Color _accentColor = const Color(0xFF1DB954);
  Color? _dynamicAlbumColor;
  bool _dynamicThemeFromArt = true;
  bool _amoledMode = false;
  String _playerBgStyle = 'transparent'; // 'transparent', 'dynamic', 'amoled', 'midnight'
  String _playerLayoutStyle = 'expressive'; // 'expressive', 'poster', 'vinyl', 'minimal'
  bool _sortAlpha = false;
  String _selectedMood = 'All';

  Color get _effectiveAccent =>
      (_dynamicThemeFromArt && _dynamicAlbumColor != null)
          ? _dynamicAlbumColor!
          : _accentColor;

  // Listening Statistics
  int _totalPlays = 0;
  int _totalSecondsListened = 0;
  DateTime? _lastListenTick;

  Timer? _sleepTimer;
  int? _sleepTimerMinutesLeft;

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  final List<String> _quickQueries = [
    'Trending Hindi',
    'Arijit Singh',
    'Punjabi Hits',
    'Lo-Fi Beats',
    'Alan Walker',
    '90s Bollywood',
  ];

  static const List<Color> _themeChoices = [
    Color(0xFF1DB954), // Spotify Green
    Color(0xFFFA243C), // Apple Red
    Color(0xFF8B5CF6), // Cyber Purple
    Color(0xFF0EA5E9), // Ocean Blue
  ];

  SongItem? get _currentSong =>
      (_currentIndex >= 0 && _currentIndex < _queue.length)
          ? _queue[_currentIndex]
          : null;

  @override
  void initState() {
    super.initState();
    _player = AudioPlayer(
      audioPipeline: AudioPipeline(
        androidAudioEffects: [_equalizer, _loudnessEnhancer],
      ),
    );
    _equalizer.setEnabled(true).catchError((_) {});
    _loudnessEnhancer.setEnabled(false).catchError((_) {});
    _loadSavedData();
    _setupPlayerListeners();
    _loadHomeFeeds();
  }

  String _greetingText() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  Future<void> _loadHomeFeeds() async {
    try {
      final results = await Future.wait([
        JioSaavnService.searchSongs('Trending Hindi Top Hits'),
        JioSaavnService.searchSongs('Romantic Bollywood Hits'),
      ]);
      final stations = await RadioService.fetchStations(tag: 'hindi');
      if (mounted) {
        setState(() {
          _trendingSongs = results[0];
          _romanticSongs = results[1];
          _radioStations = stations;
          if (_searchResults.isEmpty) _searchResults = results[0];
          _isLoadingHome = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingHome = false);
    }
  }

  void _setupPlayerListeners() {
    // Keeps UI & background metadata synced when ExoPlayer auto-advances (even with screen off!)
    _player.currentIndexStream.listen((rawIdx) {
      if (!mounted || rawIdx == null || _queue.isEmpty) return;
      int mappedIdx = rawIdx;
      if (_player.shuffleModeEnabled && _player.shuffleIndices != null) {
        final indices = _player.shuffleIndices!;
        if (rawIdx >= 0 && rawIdx < indices.length) {
          mappedIdx = indices[rawIdx];
        }
      }
      if (mappedIdx >= 0 &&
          mappedIdx < _queue.length &&
          mappedIdx != _currentIndex) {
        final nextSong = _queue[mappedIdx];
        setState(() {
          _currentIndex = mappedIdx;
          _crossfadeTriggeredIndex = -1;
          _position = Duration.zero;
          _duration = Duration(seconds: nextSong.durationSeconds);
        });
        _recordRecentlyPlayed(nextSong);
      }
    });

    _player.positionStream.listen((pos) {
      if (!mounted) return;
      setState(() => _position = pos);

      if (_isPlaying) {
        final now = DateTime.now();
        if (_lastListenTick == null) {
          _lastListenTick = now;
        } else if (now.difference(_lastListenTick!).inSeconds >= 5) {
          _totalSecondsListened += 5;
          _lastListenTick = now;
          SharedPreferences.getInstance().then((p) {
            p.setInt('beatbox_total_sec', _totalSecondsListened);
          });
        }
      } else {
        _lastListenTick = null;
      }

      if (_crossfadeSeconds > 0 &&
          _isPlaying &&
          !_isCrossfading &&
          !_repeat &&
          _duration.inSeconds > _crossfadeSeconds + 3 &&
          _crossfadeTriggeredIndex != _currentIndex &&
          _queue.length > 1) {
        final remaining = _duration - pos;
        if (remaining.inMilliseconds <= _crossfadeSeconds * 1000 &&
            remaining.inMilliseconds > 300) {
          _crossfadeTriggeredIndex = _currentIndex;
          _crossfadeToNext();
        }
      }
    });

    _player.durationStream.listen((dur) {
      if (mounted && dur != null) setState(() => _duration = dur);
    });

    _player.playerStateStream.listen((state) {
      if (!mounted) return;
      setState(() {
        _isPlaying = state.playing;
        if (state.processingState == ProcessingState.ready ||
            state.processingState == ProcessingState.idle) {
          _isLoadingAudio = false;
        } else if (state.processingState == ProcessingState.loading ||
            state.processingState == ProcessingState.buffering) {
          _isLoadingAudio = true;
        }
      });
    });

    _player.playbackEventStream.listen(
      (_) {},
      onError: (Object e, StackTrace st) {
        if (mounted) {
          setState(() {
            _isLoadingAudio = false;
            _errorMsg = 'Playback error: ${e.toString()}';
          });
        }
      },
    );
  }

  Future<void> _loadSavedData() async {
    final prefs = await SharedPreferences.getInstance();
    final likedRaw = prefs.getStringList('beatbox_liked_v2') ?? [];
    final downloadedRaw = prefs.getStringList('beatbox_downloaded_v1') ?? [];
    final recentRaw = prefs.getStringList('beatbox_recent_v1') ?? [];
    final playlistsRaw = prefs.getStringList('beatbox_playlists_v1') ?? [];
    final savedCrossfade = prefs.getInt('beatbox_crossfade_sec') ?? 5;
    final savedColor = prefs.getInt('beatbox_accent_color');
    final savedAmoled = prefs.getBool('beatbox_amoled') ?? false;
    final savedDynamicArt = prefs.getBool('beatbox_dynamic_art') ?? true;
    final savedBg = prefs.getString('beatbox_player_bg') ?? 'transparent';
    final savedLayout = prefs.getString('beatbox_player_layout') ?? 'expressive';
    final savedPlays = prefs.getInt('beatbox_total_plays') ?? 0;
    final savedSec = prefs.getInt('beatbox_total_sec') ?? 0;
    final savedHistory = prefs.getStringList('beatbox_search_history') ?? [];
    final savedPinsRaw = prefs.getStringList('beatbox_speed_dial_v1') ?? [];
    final savedBlocked = prefs.getStringList('beatbox_blocked_artists') ?? [];
    final savedLowData = prefs.getBool('beatbox_low_data') ?? false;
    final savedCountsRaw = prefs.getString('beatbox_play_counts');

    final validDownloads = <SongItem>[];
    for (final raw in downloadedRaw) {
      final song = SongItem.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      if (song.localPath != null && await File(song.localPath!).exists()) {
        validDownloads.add(song);
      }
    }

    if (mounted) {
      setState(() {
        _crossfadeSeconds = savedCrossfade;
        if (savedColor != null) _accentColor = Color(savedColor);
        _amoledMode = savedAmoled;
        _dynamicThemeFromArt = savedDynamicArt;
        _playerBgStyle = savedBg;
        _playerLayoutStyle = savedLayout;
        _totalPlays = savedPlays;
        _totalSecondsListened = savedSec;
        _searchHistory = savedHistory;
        _blockedArtists = savedBlocked;
        _lowDataMode = savedLowData;
        _speedDialPins = savedPinsRaw
            .map((s) => SongItem.fromJson(jsonDecode(s) as Map<String, dynamic>))
            .toList();
        if (savedCountsRaw != null) {
          final decoded = jsonDecode(savedCountsRaw) as Map<String, dynamic>;
          _songPlayCounts =
              decoded.map((k, v) => MapEntry(k, (v as num).toInt()));
        }
        _likedSongs = likedRaw
            .map((s) => SongItem.fromJson(jsonDecode(s) as Map<String, dynamic>))
            .toList();
        _recentlyPlayed = recentRaw
            .map((s) => SongItem.fromJson(jsonDecode(s) as Map<String, dynamic>))
            .toList();
        _playlists = playlistsRaw
            .map((p) =>
                UserPlaylist.fromJson(jsonDecode(p) as Map<String, dynamic>))
            .toList();
        _downloadedSongs = validDownloads;
      });
    }
  }

  Future<void> _saveList(String key, List<String> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(key, items);
  }

  void _recordRecentlyPlayed(SongItem song) {
    setState(() {
      _totalPlays++;
      _songPlayCounts[song.id] = (_songPlayCounts[song.id] ?? 0) + 1;
      _recentlyPlayed.removeWhere((s) => s.id == song.id);
      _recentlyPlayed.insert(0, song);
      if (_recentlyPlayed.length > 15) {
        _recentlyPlayed = _recentlyPlayed.sublist(0, 15);
      }
    });
    _saveList(
      'beatbox_recent_v1',
      _recentlyPlayed.map((s) => jsonEncode(s.toJson())).toList(),
    );
    SharedPreferences.getInstance().then((p) {
      p.setInt('beatbox_total_plays', _totalPlays);
      p.setString('beatbox_play_counts', jsonEncode(_songPlayCounts));
    });
  }

  List<SongItem> _filterBlocked(List<SongItem> list) {
    if (_blockedArtists.isEmpty) return list;
    return list.where((s) {
      final a = s.artist.toLowerCase();
      return !_blockedArtists.any((b) => a.contains(b.toLowerCase()));
    }).toList();
  }

  void _toggleSpeedDialPin(SongItem song) {
    setState(() {
      if (_speedDialPins.any((p) => p.id == song.id)) {
        _speedDialPins.removeWhere((p) => p.id == song.id);
      } else {
        _speedDialPins.insert(0, song);
        if (_speedDialPins.length > 8) {
          _speedDialPins = _speedDialPins.sublist(0, 8);
        }
      }
    });
    _saveList(
      'beatbox_speed_dial_v1',
      _speedDialPins.map((s) => jsonEncode(s.toJson())).toList(),
    );
  }

  void _blockArtist(String artist) {
    final primary = artist.split(',').first.trim();
    if (primary.isEmpty) return;
    setState(() {
      if (!_blockedArtists.contains(primary)) {
        _blockedArtists.add(primary);
      }
      _searchResults = _filterBlocked(_searchResults);
      _trendingSongs = _filterBlocked(_trendingSongs);
      _romanticSongs = _filterBlocked(_romanticSongs);
    });
    _saveList('beatbox_blocked_artists', _blockedArtists);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Blocked "$primary" from feeds & search'),
        backgroundColor: _effectiveAccent,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _showMediaInfoDialog(SongItem song) {
    final plays = _songPlayCounts[song.id] ?? 0;
    final isOffline = _findDownloaded(song.id) != null;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text('Media Info'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Title: ${song.title}'),
            const SizedBox(height: 6),
            Text('Artist: ${song.artist}'),
            if (song.album.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('Album: ${song.album}'),
            ],
            const SizedBox(height: 6),
            Text('Quality: ${isOffline ? 'Offline Local MP4' : '320kbps AAC Stream'}'),
            const SizedBox(height: 6),
            Text('Your Plays: $plays'),
            const SizedBox(height: 6),
            Text('ID: ${song.id}', style: const TextStyle(fontSize: 11, color: Colors.white54)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _setCrossfadeSeconds(int seconds) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('beatbox_crossfade_sec', seconds);
    if (mounted) setState(() => _crossfadeSeconds = seconds);
  }

  Future<void> _setAccentColor(Color color) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('beatbox_accent_color', color.toARGB32());
    if (mounted) setState(() => _accentColor = color);
  }

  bool _isLiked(String id) => _likedSongs.any((s) => s.id == id);

  SongItem? _findDownloaded(String id) {
    for (final s in _downloadedSongs) {
      if (s.id == id) return s;
    }
    return null;
  }

  void _toggleLike(SongItem song) {
    setState(() {
      if (_isLiked(song.id)) {
        _likedSongs.removeWhere((s) => s.id == song.id);
      } else {
        _likedSongs.insert(0, song);
      }
    });
    _saveList(
      'beatbox_liked_v2',
      _likedSongs.map((s) => jsonEncode(s.toJson())).toList(),
    );
  }

  Future<void> _downloadSong(SongItem song) async {
    if (_downloadingIds.contains(song.id) || _findDownloaded(song.id) != null) {
      return;
    }
    setState(() {
      _downloadingIds.add(song.id);
      _errorMsg = null;
    });

    try {
      final dir = await getApplicationDocumentsDirectory();
      final downloadsDir = Directory('${dir.path}/beatbox_downloads');
      if (!await downloadsDir.exists()) {
        await downloadsDir.create(recursive: true);
      }

      final filePath = '${downloadsDir.path}/${song.id}.mp4';
      final response = await http
          .get(Uri.parse(song.streamUrl))
          .timeout(const Duration(seconds: 45));

      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode}');
      }

      await File(filePath).writeAsBytes(response.bodyBytes);
      final savedSong = song.copyWith(localPath: filePath);

      if (mounted) {
        setState(() => _downloadedSongs.insert(0, savedSong));
        await _saveList(
          'beatbox_downloaded_v1',
          _downloadedSongs.map((s) => jsonEncode(s.toJson())).toList(),
        );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Downloaded "${song.title}" for offline listening'),
            backgroundColor: _accentColor,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMsg = 'Download failed: ${e.toString()}');
      }
    } finally {
      if (mounted) setState(() => _downloadingIds.remove(song.id));
    }
  }

  Future<void> _deleteDownload(SongItem song) async {
    if (song.localPath != null) {
      final f = File(song.localPath!);
      if (await f.exists()) await f.delete();
    }
    setState(() => _downloadedSongs.removeWhere((s) => s.id == song.id));
    await _saveList(
      'beatbox_downloaded_v1',
      _downloadedSongs.map((s) => jsonEncode(s.toJson())).toList(),
    );
  }

  Future<void> _performSearch(String query) async {
    final clean = query.trim();
    if (clean.isEmpty) return;

    setState(() {
      _isSearching = true;
      _errorMsg = null;
      _searchHistory.removeWhere((h) => h.toLowerCase() == clean.toLowerCase());
      _searchHistory.insert(0, clean);
      if (_searchHistory.length > 10) {
        _searchHistory = _searchHistory.sublist(0, 10);
      }
    });
    _saveList('beatbox_search_history', _searchHistory);

    try {
      final results = _filterBlocked(await JioSaavnService.searchSongs(clean));
      if (mounted) {
        setState(() {
          _searchResults = results;
          if (results.isEmpty) {
            _errorMsg = 'No songs found. Try another keyword.';
          }
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _errorMsg = 'Search failed. Check internet connection.');
      }
    } finally {
      if (mounted) setState(() => _isSearching = false);
    }
  }

  String _normalizeSongTitle(String title) {
    return title
        .toLowerCase()
        .replaceAll(RegExp(r'\(.*?\)|\[.*?\]'), '')
        .replaceAll(
            RegExp(r'\b(remix|lofi|slowed|reverb|unplugged|cover|karaoke|instrumental|version)\b'),
            '')
        .replaceAll(RegExp(r'[^a-z0-9 ]'), '')
        .trim();
  }

  Future<AudioSource> _buildAudioSource(SongItem song) async {
    final mediaItem = MediaItem(
      id: song.id,
      title: song.title,
      artist: song.artist,
      album: song.album.isNotEmpty ? song.album : 'BeatBox',
      artUri: song.thumbnail.isNotEmpty ? Uri.parse(song.thumbnail) : null,
      duration: Duration(seconds: song.durationSeconds),
    );

    final offline = _findDownloaded(song.id);
    if (offline?.localPath != null && await File(offline!.localPath!).exists()) {
      return AudioSource.file(offline.localPath!, tag: mediaItem);
    }
    return AudioSource.uri(Uri.parse(song.streamUrl), tag: mediaItem);
  }

  Future<void> _fadeVolume(double from, double to, int durationMs) async {
    const steps = 10;
    final stepMs = max(25, durationMs ~/ steps);
    for (int i = 1; i <= steps; i++) {
      final v = from + (to - from) * (i / steps);
      await _player.setVolume(v.clamp(0.0, 1.0));
      await Future.delayed(Duration(milliseconds: stepMs));
    }
  }

  Future<void> _crossfadeToNext() async {
    if (_queue.length <= 1) return;
    _isCrossfading = true;
    final fadeMs = max(600, (_crossfadeSeconds * 500));
    try {
      await _fadeVolume(1.0, 0.12, fadeMs);
      if (_player.hasNext) {
        await _player.seekToNext();
      } else {
        await _player.seek(Duration.zero, index: 0);
      }
      if (!_player.playing) {
        unawaited(_player.play());
      }
      await _fadeVolume(0.12, 1.0, fadeMs);
    } catch (_) {
      await _player.setVolume(1.0);
    } finally {
      _isCrossfading = false;
    }
  }

  Future<void> _appendSmartRecommendations(SongItem seedSong) async {
    final primaryArtist = seedSong.artist.split(',').first.trim();
    final seedNorm = _normalizeSongTitle(seedSong.title);
    try {
      final fetched = await JioSaavnService.searchSongs(
        primaryArtist.isNotEmpty ? '$primaryArtist top hits' : 'Top Bollywood Hits',
      );
      if (!mounted || _currentSong?.id != seedSong.id) return;

      final existingIds = _queue.map((s) => s.id).toSet();
      final existingTitles = _queue.map((s) => _normalizeSongTitle(s.title)).toSet();
      final additions = <SongItem>[];

      for (final candidate in _filterBlocked(fetched)) {
        final norm = _normalizeSongTitle(candidate.title);
        if (candidate.id == seedSong.id ||
            existingIds.contains(candidate.id) ||
            norm == seedNorm ||
            existingTitles.contains(norm)) {
          continue;
        }
        existingIds.add(candidate.id);
        existingTitles.add(norm);
        additions.add(candidate);
        if (additions.length >= 12) break;
      }

      if (additions.isNotEmpty) {
        final sources = await Future.wait(additions.map(_buildAudioSource));
        if (!mounted || _currentSong?.id != seedSong.id) return;
        setState(() => _queue.addAll(additions));
        await _playlistSource.addAll(sources);
      }
    } catch (_) {
      // Keep existing fallback queue if offline or request fails
    }
  }

  Future<void> _playSongFromList(
    SongItem song,
    List<SongItem> list, {
    bool openFullPlayer = true,
    bool isFromSearch = false,
  }) async {
    if (_currentSong?.id == song.id) {
      if (openFullPlayer && !_isFullPlayerOpen) {
        setState(() => _isFullPlayerOpen = true);
      } else {
        await _togglePlayPause();
      }
      return;
    }

    _isCrossfading = false;
    await _player.setVolume(1.0);

    List<SongItem> targetQueue;
    int targetIdx = 0;

    if (isFromSearch) {
      // Build diverse Up Next radio queue so different songs play next (not remixes of the searched song!)
      final seedNorm = _normalizeSongTitle(song.title);
      final seenNorms = <String>{seedNorm};
      final diverse = <SongItem>[song];

      for (final candidate in [..._trendingSongs, ..._romanticSongs]) {
        final norm = _normalizeSongTitle(candidate.title);
        if (candidate.id != song.id && !seenNorms.contains(norm)) {
          seenNorms.add(norm);
          diverse.add(candidate);
          if (diverse.length >= 10) break;
        }
      }
      targetQueue = diverse;
      targetIdx = 0;
    } else {
      targetQueue = List.from(list);
      targetIdx = targetQueue.indexWhere((s) => s.id == song.id);
      if (targetIdx < 0) targetIdx = 0;
    }

    setState(() {
      _queue = targetQueue;
      _currentIndex = targetIdx;
      _crossfadeTriggeredIndex = -1;
      _isLoadingAudio = true;
      _errorMsg = null;
      _position = Duration.zero;
      _duration = Duration(seconds: song.durationSeconds);
      if (openFullPlayer) _isFullPlayerOpen = true;
    });

    _recordRecentlyPlayed(song);

    try {
      await _player.stop();
      final sources = await Future.wait(targetQueue.map(_buildAudioSource));
      await _playlistSource.clear();
      await _playlistSource.addAll(sources);
      await _player
          .setAudioSource(_playlistSource, initialIndex: targetIdx)
          .timeout(const Duration(seconds: 15));
      await _player.setLoopMode(_repeat ? LoopMode.one : LoopMode.all);
      await _player.setShuffleModeEnabled(_shuffle);
      unawaited(_player.play());

      if (isFromSearch) {
        unawaited(_appendSmartRecommendations(song));
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoadingAudio = false;
          _errorMsg = 'Could not play "${song.title}": ${e.toString()}';
        });
      }
    }
  }

  Future<void> _togglePlayPause() async {
    if (_currentSong == null) return;
    if (_isPlaying) {
      await _player.pause();
    } else {
      unawaited(_player.play());
    }
  }

  Future<void> _playNext({bool allowCrossfade = true}) async {
    if (_queue.isEmpty) return;
    if (allowCrossfade && _crossfadeSeconds > 0 && _isPlaying && _queue.length > 1) {
      await _crossfadeToNext();
      return;
    }
    if (_player.hasNext) {
      await _player.seekToNext();
    } else {
      await _player.seek(Duration.zero, index: 0);
    }
    if (!_player.playing) unawaited(_player.play());
  }

  Future<void> _playPrev() async {
    if (_queue.isEmpty) return;
    if (_position.inSeconds > 3) {
      await _player.seek(Duration.zero);
      return;
    }
    if (_player.hasPrevious) {
      await _player.seekToPrevious();
    } else {
      await _player.seek(Duration.zero, index: _queue.length - 1);
    }
    if (!_player.playing) unawaited(_player.play());
  }

  Future<void> _playNextInQueue(SongItem song) async {
    if (_queue.isEmpty) {
      await _playSongFromList(song, [song], openFullPlayer: false);
      return;
    }
    final insertAt = (_currentIndex + 1).clamp(0, _queue.length);
    final src = await _buildAudioSource(song);
    setState(() => _queue.insert(insertAt, song));
    await _playlistSource.insert(insertAt, src);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Playing "${song.title}" next'),
          backgroundColor: _effectiveAccent,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _addToQueue(SongItem song) async {
    if (_queue.isEmpty) {
      await _playSongFromList(song, [song], openFullPlayer: false);
      return;
    }
    final src = await _buildAudioSource(song);
    setState(() => _queue.add(song));
    await _playlistSource.add(src);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Added "${song.title}" to queue'),
          backgroundColor: _effectiveAccent,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _searchArtistSongs(String artist) {
    final primary = artist.split(',').first.trim();
    if (primary.isEmpty) return;
    _searchController.text = primary;
    setState(() {
      _isFullPlayerOpen = false;
      _tabIndex = 2;
    });
    _performSearch(primary);
  }

  Future<void> _applyEqPreset(String preset) async {
    try {
      final params = await _equalizer.parameters;
      final bands = params.bands;
      final Map<String, List<double>> curves = {
        'Flat': [0, 0, 0, 0, 0],
        'Bass Boost': [5, 3, 0, 0, 1],
        'Pop': [-1, 2, 4, 2, -1],
        'Rock': [4, 2, -1, 3, 4],
        'Vocal': [-2, 0, 4, 3, 1],
      };
      final gains = curves[preset] ?? [0, 0, 0, 0, 0];
      for (int i = 0; i < bands.length && i < gains.length; i++) {
        final g = gains[i].clamp(params.minDecibels, params.maxDecibels);
        await bands[i].setGain(g);
      }
      if (mounted) setState(() => _eqPreset = preset);
    } catch (_) {}
  }

  void _startSleepTimer(int minutes) {
    _sleepTimer?.cancel();
    if (minutes <= 0) {
      setState(() => _sleepTimerMinutesLeft = null);
      return;
    }
    setState(() => _sleepTimerMinutesLeft = minutes);
    _sleepTimer = Timer.periodic(const Duration(minutes: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final left = (_sleepTimerMinutesLeft ?? 1) - 1;
      if (left <= 0) {
        timer.cancel();
        _player.pause();
        setState(() => _sleepTimerMinutesLeft = null);
      } else {
        setState(() => _sleepTimerMinutesLeft = left);
      }
    });
  }

  void _exportLibraryBackup() {
    final payload = jsonEncode({
      'liked': _likedSongs.map((s) => s.toJson()).toList(),
      'playlists': _playlists.map((p) => p.toJson()).toList(),
    });
    Clipboard.setData(ClipboardData(text: payload));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Library backup copied to clipboard!'),
        backgroundColor: _accentColor,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _restoreLibraryBackup() async {
    try {
      final clip = await Clipboard.getData(Clipboard.kTextPlain);
      final raw = clip?.text?.trim();
      if (raw == null || raw.isEmpty) throw Exception('Clipboard is empty');
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final likedList = ((decoded['liked'] as List<dynamic>?) ?? [])
          .map((e) => SongItem.fromJson(e as Map<String, dynamic>))
          .toList();
      final plList = ((decoded['playlists'] as List<dynamic>?) ?? [])
          .map((e) => UserPlaylist.fromJson(e as Map<String, dynamic>))
          .toList();

      setState(() {
        _likedSongs = likedList;
        _playlists = plList;
      });
      await _saveList(
        'beatbox_liked_v2',
        _likedSongs.map((s) => jsonEncode(s.toJson())).toList(),
      );
      await _saveList(
        'beatbox_playlists_v1',
        _playlists.map((p) => jsonEncode(p.toJson())).toList(),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Library restored from clipboard!'),
            backgroundColor: _accentColor,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Copy a valid BeatBox backup JSON first.'),
            backgroundColor: Colors.redAccent,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  void _showSoundAndThemeSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E1E),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.equalizer_rounded, color: _accentColor),
                    const SizedBox(width: 8),
                    const Text(
                      'Audio, Effects & Look',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                const Text(
                  'Equalizer Preset',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: ['Flat', 'Bass Boost', 'Pop', 'Rock', 'Vocal'].map((p) {
                    final selected = _eqPreset == p;
                    return ChoiceChip(
                      label: Text(p),
                      selected: selected,
                      selectedColor: _accentColor,
                      labelStyle: TextStyle(
                        color: selected ? Colors.black : Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                      onSelected: (_) async {
                        await _applyEqPreset(p);
                        setModalState(() {});
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Volume Boost (Loudness)',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    Text(
                      '+${_volumeBoostDb.toInt()} dB',
                      style: TextStyle(
                        fontSize: 12,
                        color: _accentColor,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                Slider(
                  activeColor: _accentColor,
                  min: 0,
                  max: 10,
                  divisions: 5,
                  value: _volumeBoostDb,
                  onChanged: (val) async {
                    setState(() => _volumeBoostDb = val);
                    setModalState(() {});
                    try {
                      await _loudnessEnhancer.setEnabled(val > 0);
                      await _loudnessEnhancer.setTargetGain(val);
                    } catch (_) {}
                  },
                ),
                const Text(
                  'Playback Speed',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [0.75, 1.0, 1.25, 1.5].map((spd) {
                    final selected = _playbackSpeed == spd;
                    return ChoiceChip(
                      label: Text('${spd}x'),
                      selected: selected,
                      selectedColor: _accentColor,
                      labelStyle: TextStyle(
                        color: selected ? Colors.black : Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                      onSelected: (_) async {
                        await _player.setSpeed(spd);
                        setState(() => _playbackSpeed = spd);
                        setModalState(() {});
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Pitch',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [0.85, 1.0, 1.15].map((p) {
                    final selected = _playbackPitch == p;
                    return ChoiceChip(
                      label: Text('${p}x'),
                      selected: selected,
                      selectedColor: _accentColor,
                      labelStyle: TextStyle(
                        color: selected ? Colors.black : Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                      onSelected: (_) async {
                        await _player.setPitch(p);
                        setState(() => _playbackPitch = p);
                        setModalState(() {});
                      },
                    );
                  }).toList(),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeColor: _accentColor,
                  title: const Text(
                    'Skip Silence',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  value: _skipSilence,
                  onChanged: (val) async {
                    await _player.setSkipSilenceEnabled(val);
                    setState(() => _skipSilence = val);
                    setModalState(() {});
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeColor: _accentColor,
                  title: const Text(
                    'Pure Black AMOLED Mode',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  value: _amoledMode,
                  onChanged: (val) async {
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.setBool('beatbox_amoled', val);
                    setState(() => _amoledMode = val);
                    setModalState(() {});
                  },
                ),
                const Text(
                  'Player Layout Style (ArchiveTune)',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    ('expressive', 'Expressive'),
                    ('poster', 'Poster'),
                    ('vinyl', 'Vinyl Disc'),
                    ('minimal', 'Minimal'),
                  ].map((entry) {
                    final selected = _playerLayoutStyle == entry.$1;
                    return ChoiceChip(
                      label: Text(entry.$2),
                      selected: selected,
                      selectedColor: _effectiveAccent,
                      labelStyle: TextStyle(
                        color: selected ? Colors.black : Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                      onSelected: (_) async {
                        final prefs = await SharedPreferences.getInstance();
                        await prefs.setString('beatbox_player_layout', entry.$1);
                        setState(() => _playerLayoutStyle = entry.$1);
                        setModalState(() {});
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeColor: _effectiveAccent,
                  title: const Text(
                    'Dynamic Color from Album Art',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  value: _dynamicThemeFromArt,
                  onChanged: (val) async {
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.setBool('beatbox_dynamic_art', val);
                    setState(() => _dynamicThemeFromArt = val);
                    setModalState(() {});
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeColor: _effectiveAccent,
                  title: const Text(
                    'Low Data Mode',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    'Reduce extra background feeds on mobile data',
                    style: TextStyle(fontSize: 11, color: Colors.white54),
                  ),
                  value: _lowDataMode,
                  onChanged: (val) async {
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.setBool('beatbox_low_data', val);
                    setState(() => _lowDataMode = val);
                    setModalState(() {});
                  },
                ),
                const Text(
                  'Player Background Style',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    ('dynamic', 'Dynamic'),
                    ('transparent', 'Transparent Glass'),
                    ('amoled', 'AMOLED'),
                    ('midnight', 'Midnight'),
                  ].map((entry) {
                    final selected = _playerBgStyle == entry.$1;
                    return ChoiceChip(
                      label: Text(entry.$2),
                      selected: selected,
                      selectedColor: _accentColor,
                      labelStyle: TextStyle(
                        color: selected ? Colors.black : Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                      onSelected: (_) async {
                        final prefs = await SharedPreferences.getInstance();
                        await prefs.setString('beatbox_player_bg', entry.$1);
                        setState(() => _playerBgStyle = entry.$1);
                        setModalState(() {});
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                const Text(
                  'App Accent Color',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Row(
                  children: _themeChoices.map((c) {
                    final isSel = c.toARGB32() == _accentColor.toARGB32();
                    return GestureDetector(
                      onTap: () async {
                        await _setAccentColor(c);
                        setModalState(() {});
                      },
                      child: Container(
                        margin: const EdgeInsets.only(right: 12),
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: isSel
                              ? Border.all(color: Colors.white, width: 3)
                              : null,
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showCreatePlaylistDialog({SongItem? initialSong}) {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text('New Playlist'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Playlist name...'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _accentColor,
              foregroundColor: Colors.black,
            ),
            onPressed: () {
              final name = controller.text.trim();
              if (name.isEmpty) return;
              final newPl = UserPlaylist(
                id: 'pl_${DateTime.now().millisecondsSinceEpoch}',
                name: name,
                songs: initialSong != null ? [initialSong] : [],
              );
              setState(() => _playlists.insert(0, newPl));
              _saveList(
                'beatbox_playlists_v1',
                _playlists.map((p) => jsonEncode(p.toJson())).toList(),
              );
              Navigator.pop(ctx);
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }

  void _showAddToPlaylistSheet(SongItem song) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E1E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: CircleAvatar(
                backgroundColor: _accentColor,
                child: const Icon(Icons.add, color: Colors.black),
              ),
              title: const Text(
                'Create New Playlist',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              onTap: () {
                Navigator.pop(ctx);
                _showCreatePlaylistDialog(initialSong: song);
              },
            ),
            const Divider(color: Colors.white12),
            if (_playlists.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'No playlists yet. Create one above!',
                  style: TextStyle(color: Colors.white60),
                ),
              )
            else
              ..._playlists.map(
                (pl) => ListTile(
                  leading: const Icon(Icons.queue_music, color: Colors.white70),
                  title: Text(pl.name),
                  subtitle: Text('${pl.songs.length} songs'),
                  onTap: () {
                    if (!pl.songs.any((s) => s.id == song.id)) {
                      setState(() => pl.songs.add(song));
                      _saveList(
                        'beatbox_playlists_v1',
                        _playlists.map((p) => jsonEncode(p.toJson())).toList(),
                      );
                    }
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Added to "${pl.name}"'),
                        backgroundColor: _accentColor,
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _showCrossfadeSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E1E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        final options = [0, 3, 5, 8, 12];
        return StatefulBuilder(
          builder: (context, setModalState) => Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.graphic_eq, color: _accentColor),
                    const SizedBox(width: 10),
                    const Text(
                      'Crossfade Playback',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'Smoothly fades out the current song and fades in the next song.',
                  style: TextStyle(color: Colors.white60, fontSize: 13),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  children: options.map((sec) {
                    final selected = _crossfadeSeconds == sec;
                    return ChoiceChip(
                      label: Text(sec == 0 ? 'Off' : '${sec}s'),
                      selected: selected,
                      selectedColor: _accentColor,
                      labelStyle: TextStyle(
                        color: selected ? Colors.black : Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                      onSelected: (_) {
                        _setCrossfadeSeconds(sec);
                        setModalState(() {});
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showSleepTimerSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E1E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        final options = [0, 15, 30, 45, 60];
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.bedtime_outlined, color: _accentColor),
                  const SizedBox(width: 10),
                  const Text(
                    'Sleep Timer',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                children: options.map((m) {
                  return ActionChip(
                    label: Text(m == 0 ? 'Turn Off' : '$m min'),
                    backgroundColor: const Color(0xFF282828),
                    onPressed: () {
                      _startSleepTimer(m);
                      Navigator.pop(ctx);
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );
  }

  void _showQueueSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E1E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSheetState) => Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Up Next Queue',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  TextButton(
                    onPressed: () async {
                      if (_currentSong != null && _queue.length > 1) {
                        final cur = _currentSong!;
                        final curIdx = _currentIndex;
                        setState(() {
                          _queue = [cur];
                          _currentIndex = 0;
                        });
                        if (curIdx + 1 < _playlistSource.length) {
                          await _playlistSource.removeRange(
                              curIdx + 1, _playlistSource.length);
                        }
                        if (curIdx > 0) {
                          await _playlistSource.removeRange(0, curIdx);
                        }
                      }
                      setSheetState(() {});
                    },
                    child: const Text('Clear Up Next'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ReorderableListView.builder(
                  itemCount: _queue.length,
                  onReorder: (oldIdx, newIdx) async {
                    if (newIdx > oldIdx) newIdx--;
                    setState(() {
                      final item = _queue.removeAt(oldIdx);
                      _queue.insert(newIdx, item);
                      if (_currentIndex == oldIdx) {
                        _currentIndex = newIdx;
                      } else if (oldIdx < _currentIndex &&
                          newIdx >= _currentIndex) {
                        _currentIndex--;
                      } else if (oldIdx > _currentIndex &&
                          newIdx <= _currentIndex) {
                        _currentIndex++;
                      }
                    });
                    await _playlistSource.move(oldIdx, newIdx);
                    setSheetState(() {});
                  },
                  itemBuilder: (_, i) {
                    final s = _queue[i];
                    final isCurrent = i == _currentIndex;
                    return ListTile(
                      key: ValueKey('${s.id}_$i'),
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: Image.network(
                          s.thumbnail,
                          width: 44,
                          height: 44,
                          fit: BoxFit.cover,
                        ),
                      ),
                      title: Text(
                        s.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isCurrent ? _effectiveAccent : Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        s.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: const Icon(Icons.drag_handle, color: Colors.white38),
                      onTap: () {
                        Navigator.pop(ctx);
                        _player.seek(Duration.zero, index: i);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _sleepTimer?.cancel();
    _player.dispose();
    _searchController.dispose();
    super.dispose();
  }

  List<SongItem> _sortedSongs(List<SongItem> list) {
    if (!_sortAlpha) return list;
    final copy = List<SongItem>.from(list);
    copy.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return copy;
  }

  void _showSongOptionsSheet(
    SongItem song, {
    bool isOfflineTab = false,
    VoidCallback? onRemoveFromPlaylist,
  }) {
    final isPinned = _speedDialPins.any((p) => p.id == song.id);
    final isDownloaded = _findDownloaded(song.id) != null;
    final liked = _isLiked(song.id);

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF181818),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              ListTile(
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.network(
                    song.thumbnail,
                    width: 52,
                    height: 52,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Icon(
                      Icons.music_note,
                      color: _effectiveAccent,
                    ),
                  ),
                ),
                title: Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: Text(
                  song.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                ),
              ),
              const Divider(color: Colors.white10),
              ListTile(
                leading: Icon(Icons.playlist_play_rounded, color: _effectiveAccent),
                title: const Text('Play Next'),
                onTap: () {
                  Navigator.pop(ctx);
                  _playNextInQueue(song);
                },
              ),
              ListTile(
                leading: const Icon(Icons.queue_music_rounded, color: Colors.white70),
                title: const Text('Add to Queue'),
                onTap: () {
                  Navigator.pop(ctx);
                  _addToQueue(song);
                },
              ),
              ListTile(
                leading: Icon(
                  liked ? Icons.favorite : Icons.favorite_border,
                  color: liked ? _effectiveAccent : Colors.white70,
                ),
                title: Text(liked ? 'Remove from Liked' : 'Like Song'),
                onTap: () {
                  Navigator.pop(ctx);
                  _toggleLike(song);
                },
              ),
              if (!isOfflineTab)
                ListTile(
                  leading: Icon(
                    isDownloaded
                        ? Icons.download_done_rounded
                        : Icons.download_for_offline_outlined,
                    color: isDownloaded ? _effectiveAccent : Colors.white70,
                  ),
                  title: Text(isDownloaded ? 'Downloaded Offline' : 'Download Offline'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _downloadSong(song);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.playlist_add_rounded, color: Colors.white70),
                title: const Text('Add to Playlist'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showAddToPlaylistSheet(song);
                },
              ),
              ListTile(
                leading: Icon(
                  isPinned ? Icons.push_pin : Icons.push_pin_outlined,
                  color: isPinned ? _effectiveAccent : Colors.white70,
                ),
                title: Text(isPinned ? 'Unpin from Speed Dial' : 'Pin to Speed Dial'),
                onTap: () {
                  Navigator.pop(ctx);
                  _toggleSpeedDialPin(song);
                },
              ),
              ListTile(
                leading: const Icon(Icons.person_search_rounded, color: Colors.white70),
                title: const Text('View Artist Songs'),
                onTap: () {
                  Navigator.pop(ctx);
                  _searchArtistSongs(song.artist);
                },
              ),
              ListTile(
                leading: const Icon(Icons.info_outline_rounded, color: Colors.white70),
                title: const Text('Media Info'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showMediaInfoDialog(song);
                },
              ),
              ListTile(
                leading: const Icon(Icons.block_rounded, color: Colors.redAccent),
                title: const Text('Block Artist'),
                onTap: () {
                  Navigator.pop(ctx);
                  _blockArtist(song.artist);
                },
              ),
              if (onRemoveFromPlaylist != null)
                ListTile(
                  leading: const Icon(Icons.remove_circle_outline, color: Colors.redAccent),
                  title: const Text('Remove from Playlist'),
                  onTap: () {
                    Navigator.pop(ctx);
                    onRemoveFromPlaylist();
                  },
                ),
              if (isOfflineTab)
                ListTile(
                  leading: const Icon(Icons.delete_outline, color: Colors.redAccent),
                  title: const Text('Delete Offline Download'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _deleteDownload(song);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSongTile(
    SongItem song,
    List<SongItem> list, {
    bool isOfflineTab = false,
    bool isFromSearch = false,
    VoidCallback? onRemoveFromPlaylist,
  }) {
    final isCurrent = _currentSong?.id == song.id;
    final liked = _isLiked(song.id);
    final isDownloaded = _findDownloaded(song.id) != null;
    final isDownloading = _downloadingIds.contains(song.id);

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      decoration: BoxDecoration(
        color: isCurrent
            ? _effectiveAccent.withOpacity(0.12)
            : Colors.white.withOpacity(0.03),
        borderRadius: BorderRadius.circular(14),
        border: isCurrent
            ? Border.all(color: _effectiveAccent.withOpacity(0.4))
            : null,
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.network(
            song.thumbnail,
            width: 52,
            height: 52,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => Container(
              width: 52,
              height: 52,
              color: const Color(0xFF282828),
              child: Icon(Icons.music_note, color: _effectiveAccent),
            ),
          ),
        ),
        title: Text(
          song.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 14,
            color: isCurrent ? _effectiveAccent : Colors.white,
          ),
        ),
        subtitle: Text(
          song.artist,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white60, fontSize: 12),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isDownloading)
              SizedBox(
                width: 30,
                height: 30,
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: _effectiveAccent,
                  ),
                ),
              )
            else if (isDownloaded && !isOfflineTab)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Icon(
                  Icons.download_done_rounded,
                  color: _effectiveAccent,
                  size: 18,
                ),
              ),
            IconButton(
              icon: Icon(
                liked ? Icons.favorite : Icons.favorite_border,
                color: liked ? _effectiveAccent : Colors.white54,
                size: 20,
              ),
              onPressed: () => _toggleLike(song),
            ),
            IconButton(
              icon: const Icon(Icons.more_vert_rounded, color: Colors.white60, size: 20),
              onPressed: () => _showSongOptionsSheet(
                song,
                isOfflineTab: isOfflineTab,
                onRemoveFromPlaylist: onRemoveFromPlaylist,
              ),
            ),
          ],
        ),
        onTap: () => _playSongFromList(song, list, isFromSearch: isFromSearch),
      ),
    );
  }

  Widget _buildHorizontalCarousel(String title, List<SongItem> songs) {
    if (songs.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
          child: Text(
            title,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
        ),
        SizedBox(
          height: 190,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: songs.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (_, i) {
              final s = songs[i];
              return GestureDetector(
                onTap: () => _playSongFromList(s, songs),
                child: SizedBox(
                  width: 136,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.network(
                          s.thumbnail,
                          width: 136,
                          height: 136,
                          fit: BoxFit.cover,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        s.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        s.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildHomeTab() {
    final moods = ['All', 'Trending', 'Romantic', 'Lo-Fi', 'Punjabi', '90s'];
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Text(
            _greetingText(),
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900),
          ),
        ),
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: moods.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final m = moods[i];
              final sel = _selectedMood == m;
              return ChoiceChip(
                label: Text(m),
                selected: sel,
                selectedColor: _effectiveAccent,
                backgroundColor: const Color(0xFF242424),
                side: BorderSide.none,
                labelStyle: TextStyle(
                  color: sel ? Colors.black : Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
                onSelected: (_) async {
                  setState(() => _selectedMood = m);
                  if (m != 'All') {
                    final list = await JioSaavnService.searchSongs('$m Hindi Songs');
                    if (mounted && list.isNotEmpty) {
                      setState(() => _trendingSongs = list);
                    }
                  } else {
                    _loadHomeFeeds();
                  }
                },
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        if (_trendingSongs.isNotEmpty)
          GestureDetector(
            onTap: () => _playSongFromList(_trendingSongs.first, _trendingSongs),
            child: Container(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              height: 145,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: LinearGradient(
                  colors: [
                    _effectiveAccent.withOpacity(0.32),
                    const Color(0xFF1D1D1D),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                border: Border.all(color: Colors.white12),
              ),
              child: Row(
                children: [
                  const SizedBox(width: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.network(
                      _trendingSongs.first.thumbnail,
                      width: 118,
                      height: 118,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: _effectiveAccent,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const Text(
                            'FEATURED PICK',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w900,
                              color: Colors.black,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _trendingSongs.first.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _trendingSongs.first.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.white60,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: CircleAvatar(
                      radius: 22,
                      backgroundColor: _effectiveAccent,
                      child: const Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.black,
                        size: 28,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 3.1,
            children: [
              _quickGridCard(
                title: 'Liked Songs',
                icon: Icons.favorite,
                gradient: [const Color(0xFF4F46E5), _accentColor],
                onTap: () => setState(() {
                  _tabIndex = 3;
                  _libraryFilter = 1;
                  _selectedPlaylist = null;
                }),
              ),
              _quickGridCard(
                title: 'Offline (${_downloadedSongs.length})',
                icon: Icons.offline_pin,
                gradient: [_accentColor, const Color(0xFF10B981)],
                onTap: () => setState(() {
                  _tabIndex = 3;
                  _libraryFilter = 2;
                  _selectedPlaylist = null;
                }),
              ),
              ..._trendingSongs.take(2).map(
                    (s) => GestureDetector(
                      onTap: () => _playSongFromList(s, _trendingSongs),
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF242424),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: const BorderRadius.horizontal(
                                left: Radius.circular(6),
                              ),
                              child: Image.network(
                                s.thumbnail,
                                width: 52,
                                height: 52,
                                fit: BoxFit.cover,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                s.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                        ),
                      ),
                    ),
                  ),
            ],
          ),
        ),
        if (_isLoadingHome)
          Padding(
            padding: const EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator(color: _accentColor)),
          )
        else ...[
          _buildHorizontalCarousel('Speed Dial Pins', _speedDialPins),
          _buildHorizontalCarousel('Recently Played', _recentlyPlayed),
          _buildHorizontalCarousel('Trending Now', _trendingSongs),
          if (!_lowDataMode) _buildHorizontalCarousel('Romantic Hits', _romanticSongs),
          if (!_lowDataMode) _buildRadioCarousel(),
        ],
      ],
    );
  }

  Widget _buildRadioCarousel() {
    if (_radioStations.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 18, 16, 10),
          child: Row(
            children: [
              Icon(Icons.radio_rounded, size: 20, color: Color(0xFF1DB954)),
              SizedBox(width: 8),
              Text(
                'Live Radio Stations',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 156,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _radioStations.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (_, i) {
              final st = _radioStations[i];
              return GestureDetector(
                onTap: () {
                  final radioAsSong = SongItem(
                    id: 'radio_${st.id}',
                    title: st.name,
                    artist: st.country.isNotEmpty ? st.country : 'Live FM',
                    album: 'Live Radio',
                    thumbnail: st.favicon,
                    streamUrl: st.streamUrl,
                    durationSeconds: 0,
                  );
                  _playSongFromList(radioAsSong, [radioAsSong]);
                },
                child: Container(
                  width: 132,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF202020),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: st.favicon.isNotEmpty
                            ? Image.network(
                                st.favicon,
                                width: 64,
                                height: 64,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Container(
                                  width: 64,
                                  height: 64,
                                  color: const Color(0xFF2A2A2A),
                                  child: Icon(Icons.radio, color: _effectiveAccent),
                                ),
                              )
                            : Container(
                                width: 64,
                                height: 64,
                                color: const Color(0xFF2A2A2A),
                                child: Icon(Icons.radio, color: _effectiveAccent),
                              ),
                      ),
                      const Spacer(),
                      Text(
                        st.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        'LIVE',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: _effectiveAccent,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _quickGridCard({
    required String title,
    required IconData icon,
    required List<Color> gradient,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF242424),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            Container(
              width: 52,
              height: double.infinity,
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: gradient),
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(6),
                ),
              ),
              child: Icon(icon, color: Colors.white, size: 22),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            controller: _searchController,
            textInputAction: TextInputAction.search,
            onSubmitted: _performSearch,
            decoration: InputDecoration(
              hintText: 'What do you want to listen to?',
              hintStyle: const TextStyle(color: Colors.white54, fontSize: 13),
              prefixIcon: const Icon(Icons.search, color: Colors.white70),
              suffixIcon: IconButton(
                icon: Icon(Icons.arrow_forward, color: _accentColor),
                onPressed: () => _performSearch(_searchController.text),
              ),
              filled: true,
              fillColor: const Color(0xFF242424),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(30),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(vertical: 0),
            ),
          ),
        ),
        SizedBox(
          height: 42,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _quickQueries.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final q = _quickQueries[i];
              return ActionChip(
                label: Text(q, style: const TextStyle(fontSize: 12)),
                backgroundColor: const Color(0xFF282828),
                side: BorderSide.none,
                onPressed: () {
                  _searchController.text = q;
                  _performSearch(q);
                },
              );
            },
          ),
        ),
        if (_searchHistory.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(
              children: [
                const Text(
                  'Recent:',
                  style: TextStyle(fontSize: 11, color: Colors.white54),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: _searchHistory.map((h) {
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: InputChip(
                            label: Text(h, style: const TextStyle(fontSize: 11)),
                            backgroundColor: const Color(0xFF1E1E1E),
                            side: BorderSide.none,
                            onPressed: () {
                              _searchController.text = h;
                              _performSearch(h);
                            },
                            onDeleted: () {
                              setState(() => _searchHistory.remove(h));
                              _saveList('beatbox_search_history', _searchHistory);
                            },
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (_errorMsg != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              _errorMsg!,
              style: const TextStyle(color: Colors.amber, fontSize: 12),
            ),
          ),
        const SizedBox(height: 4),
        Expanded(
          child: _isSearching
              ? Center(child: CircularProgressIndicator(color: _accentColor))
              : ListView.builder(
                  itemCount: _searchResults.length,
                  itemBuilder: (_, i) => _buildSongTile(
                    _searchResults[i],
                    _searchResults,
                    isFromSearch: true,
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildPlayAllHeader(List<SongItem> songs) {
    if (songs.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: _effectiveAccent,
              foregroundColor: Colors.black,
            ),
            onPressed: () => _playSongFromList(songs.first, songs),
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('Play All'),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
            onPressed: () async {
              setState(() => _shuffle = true);
              final idx = Random().nextInt(songs.length);
              await _playSongFromList(songs[idx], songs);
              await _player.setShuffleModeEnabled(true);
            },
            icon: const Icon(Icons.shuffle_rounded, size: 18),
            label: const Text('Shuffle'),
          ),
          const Spacer(),
          IconButton(
            icon: Icon(
              Icons.sort_by_alpha,
              color: _sortAlpha ? _effectiveAccent : Colors.white54,
            ),
            tooltip: _sortAlpha ? 'Sorted A-Z' : 'Sort A-Z',
            onPressed: () => setState(() => _sortAlpha = !_sortAlpha),
          ),
        ],
      ),
    );
  }

  void _showRecapDialog() {
    final mins = (_totalSecondsListened / 60).floor();
    final topArtist = _recentlyPlayed.isNotEmpty
        ? _recentlyPlayed.first.artist
        : 'None yet';
    final topSong =
        _recentlyPlayed.isNotEmpty ? _recentlyPlayed.first.title : 'None yet';

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1C1C1C),
        title: Row(
          children: [
            Icon(Icons.auto_awesome, color: _effectiveAccent),
            const SizedBox(width: 8),
            const Text('BeatBox Listening Recap'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Total Songs Played: $_totalPlays'),
            const SizedBox(height: 6),
            Text('Listening Time: $mins minutes'),
            const SizedBox(height: 6),
            Text('Liked Songs: ${_likedSongs.length}'),
            const SizedBox(height: 6),
            Text('Offline Saved: ${_downloadedSongs.length}'),
            const Divider(height: 20, color: Colors.white12),
            Text(
              'Latest Vibe: $topSong',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: _effectiveAccent, fontWeight: FontWeight.bold),
            ),
            Text(
              'Artist: $topArtist',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _buildStatsCard() {
    final mins = (_totalSecondsListened / 60).floor();
    return GestureDetector(
      onTap: _showRecapDialog,
      child: Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1C),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white10),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          Column(
            children: [
              Text(
                '$_totalPlays',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: _accentColor,
                ),
              ),
              const Text(
                'Songs Played',
                style: TextStyle(fontSize: 11, color: Colors.white60),
              ),
            ],
          ),
          Column(
            children: [
              Text(
                '${mins}m',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: _accentColor,
                ),
              ),
              const Text(
                'Listening Time',
                style: TextStyle(fontSize: 11, color: Colors.white60),
              ),
            ],
          ),
          Column(
            children: [
              Text(
                '${_downloadedSongs.length}',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: _accentColor,
                ),
              ),
              const Text(
                'Offline Saved',
                style: TextStyle(fontSize: 11, color: Colors.white60),
              ),
            ],
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildLibraryTab() {
    if (_selectedPlaylist != null) {
      final pl = _selectedPlaylist!;
      final displayed = _sortedSongs(pl.songs);
      return Column(
        children: [
          ListTile(
            leading: IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: () => setState(() => _selectedPlaylist = null),
            ),
            title: Text(
              pl.name,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            subtitle: Text('${pl.songs.length} songs'),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
              onPressed: () {
                setState(() {
                  _playlists.removeWhere((p) => p.id == pl.id);
                  _selectedPlaylist = null;
                });
                _saveList(
                  'beatbox_playlists_v1',
                  _playlists.map((p) => jsonEncode(p.toJson())).toList(),
                );
              },
            ),
          ),
          _buildPlayAllHeader(displayed),
          Expanded(
            child: displayed.isEmpty
                ? const Center(
                    child: Text(
                      'Empty playlist. Tap ⋮ on any song to add!',
                      style: TextStyle(color: Colors.white60),
                    ),
                  )
                : ListView.builder(
                    itemCount: displayed.length,
                    itemBuilder: (_, i) => _buildSongTile(
                      displayed[i],
                      displayed,
                      onRemoveFromPlaylist: () {
                        setState(() => pl.songs.remove(displayed[i]));
                        _saveList(
                          'beatbox_playlists_v1',
                          _playlists.map((p) => jsonEncode(p.toJson())).toList(),
                        );
                      },
                    ),
                  ),
          ),
        ],
      );
    }

    final likedDisplayed = _sortedSongs(_likedSongs);
    final offlineDisplayed = _sortedSongs(_downloadedSongs);

    return Column(
      children: [
        _buildStatsCard(),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('Playlists'),
                  selected: _libraryFilter == 0,
                  selectedColor: _accentColor,
                  labelStyle: TextStyle(
                    color: _libraryFilter == 0 ? Colors.black : Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                  onSelected: (_) => setState(() => _libraryFilter = 0),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: Text('Liked (${_likedSongs.length})'),
                  selected: _libraryFilter == 1,
                  selectedColor: _accentColor,
                  labelStyle: TextStyle(
                    color: _libraryFilter == 1 ? Colors.black : Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                  onSelected: (_) => setState(() => _libraryFilter = 1),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: Text('Offline (${_downloadedSongs.length})'),
                  selected: _libraryFilter == 2,
                  selectedColor: _accentColor,
                  labelStyle: TextStyle(
                    color: _libraryFilter == 2 ? Colors.black : Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                  onSelected: (_) => setState(() => _libraryFilter = 2),
                ),
                const SizedBox(width: 6),
                IconButton(
                  icon: Icon(Icons.add_circle, color: _accentColor),
                  tooltip: 'New Playlist',
                  onPressed: () => _showCreatePlaylistDialog(),
                ),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.ios_share_rounded, color: Colors.white70),
                  color: const Color(0xFF242424),
                  onSelected: (v) {
                    if (v == 'export') _exportLibraryBackup();
                    if (v == 'restore') _restoreLibraryBackup();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'export',
                      child: Text('Backup Library (Copy)'),
                    ),
                    PopupMenuItem(
                      value: 'restore',
                      child: Text('Restore Library (Paste)'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (_libraryFilter == 1) _buildPlayAllHeader(likedDisplayed),
        if (_libraryFilter == 2) _buildPlayAllHeader(offlineDisplayed),
        Expanded(
          child: _libraryFilter == 0
              ? (_playlists.isEmpty
                  ? Center(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _accentColor,
                          foregroundColor: Colors.black,
                        ),
                        onPressed: () => _showCreatePlaylistDialog(),
                        icon: const Icon(Icons.add),
                        label: const Text('Create Your First Playlist'),
                      ),
                    )
                  : ListView.builder(
                      itemCount: _playlists.length,
                      itemBuilder: (_, i) {
                        final pl = _playlists[i];
                        return ListTile(
                          leading: Container(
                            width: 50,
                            height: 50,
                            decoration: BoxDecoration(
                              color: const Color(0xFF282828),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(Icons.queue_music, color: _accentColor),
                          ),
                          title: Text(
                            pl.name,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text('${pl.songs.length} songs'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => setState(() => _selectedPlaylist = pl),
                        );
                      },
                    ))
              : _libraryFilter == 1
                  ? (likedDisplayed.isEmpty
                      ? const Center(
                          child: Text(
                            'No liked songs yet.',
                            style: TextStyle(color: Colors.white60),
                          ),
                        )
                      : ListView.builder(
                          itemCount: likedDisplayed.length,
                          itemBuilder: (_, i) =>
                              _buildSongTile(likedDisplayed[i], likedDisplayed),
                        ))
                  : (offlineDisplayed.isEmpty
                      ? const Center(
                          child: Text(
                            'No offline downloads yet.',
                            style: TextStyle(color: Colors.white60),
                          ),
                        )
                      : ListView.builder(
                          itemCount: offlineDisplayed.length,
                          itemBuilder: (_, i) => _buildSongTile(
                            offlineDisplayed[i],
                            offlineDisplayed,
                            isOfflineTab: true,
                          ),
                        )),
        ),
      ],
    );
  }

  Widget _buildMiniPlayer() {
    final song = _currentSong;
    if (song == null) return const SizedBox.shrink();

    final maxSec =
        _duration.inSeconds > 0 ? _duration.inSeconds.toDouble() : 1.0;
    final curSec = _position.inSeconds.toDouble().clamp(0.0, maxSec);

    return GestureDetector(
      onTap: () => setState(() => _isFullPlayerOpen = true),
      child: Container(
        margin: const EdgeInsets.fromLTRB(10, 4, 10, 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.5),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
            child: Container(
              decoration: BoxDecoration(
                color: (_amoledMode
                        ? const Color(0xFF141414)
                        : const Color(0xFF242424))
                    .withOpacity(0.86),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: _effectiveAccent.withOpacity(0.35)),
              ),
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 5),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.network(
                    song.thumbnail,
                    width: 44,
                    height: 44,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      width: 44,
                      height: 44,
                      color: const Color(0xFF282828),
                      child: Icon(Icons.music_note, color: _effectiveAccent),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white60, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.skip_previous_rounded, color: Colors.white),
                  onPressed: _playPrev,
                ),
                _isLoadingAudio
                    ? SizedBox(
                        width: 28,
                        height: 28,
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: _effectiveAccent,
                          ),
                        ),
                      )
                    : IconButton.filled(
                        style: IconButton.styleFrom(
                          backgroundColor: _effectiveAccent,
                          foregroundColor: Colors.black,
                        ),
                        icon: Icon(
                          _isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        ),
                        onPressed: _togglePlayPause,
                      ),
                IconButton(
                  icon: const Icon(Icons.skip_next_rounded, color: Colors.white),
                  onPressed: () => _playNext(),
                ),
              ],
            ),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: (curSec / maxSec).clamp(0.0, 1.0),
                minHeight: 2.5,
                backgroundColor: Colors.white12,
                valueColor: AlwaysStoppedAnimation<Color>(_effectiveAccent),
              ),
            ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _openSettingsScreen() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SettingsScreen(
          accentColor: _effectiveAccent,
          dynamicThemeFromArt: _dynamicThemeFromArt,
          amoledMode: _amoledMode,
          playerBgStyle: _playerBgStyle,
          playerLayoutStyle: _playerLayoutStyle,
          crossfadeSeconds: _crossfadeSeconds,
          eqPreset: _eqPreset,
          volumeBoostDb: _volumeBoostDb,
          playbackSpeed: _playbackSpeed,
          playbackPitch: _playbackPitch,
          skipSilence: _skipSilence,
          lowDataMode: _lowDataMode,
          blockedArtists: _blockedArtists,
          totalPlays: _totalPlays,
          totalMinutes: (_totalSecondsListened / 60).floor(),
          themeChoices: _themeChoices,
          onSelectAccentColor: _setAccentColor,
          onToggleDynamicTheme: (val) async {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setBool('beatbox_dynamic_art', val);
            setState(() => _dynamicThemeFromArt = val);
          },
          onToggleAmoled: (val) async {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setBool('beatbox_amoled', val);
            setState(() => _amoledMode = val);
          },
          onSelectPlayerBg: (bg) async {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString('beatbox_player_bg', bg);
            setState(() => _playerBgStyle = bg);
          },
          onSelectPlayerLayout: (layout) async {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString('beatbox_player_layout', layout);
            setState(() => _playerLayoutStyle = layout);
          },
          onOpenCrossfade: _showCrossfadeSheet,
          onSelectEqPreset: _applyEqPreset,
          onChangeVolumeBoost: (val) async {
            setState(() => _volumeBoostDb = val);
            try {
              await _loudnessEnhancer.setEnabled(val > 0);
              await _loudnessEnhancer.setTargetGain(val);
            } catch (_) {}
          },
          onSelectSpeed: (s) async {
            await _player.setSpeed(s);
            setState(() => _playbackSpeed = s);
          },
          onSelectPitch: (p) async {
            await _player.setPitch(p);
            setState(() => _playbackPitch = p);
          },
          onToggleSkipSilence: (val) async {
            await _player.setSkipSilenceEnabled(val);
            setState(() => _skipSilence = val);
          },
          onToggleLowData: (val) async {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setBool('beatbox_low_data', val);
            setState(() => _lowDataMode = val);
          },
          onUnblockArtist: (artist) {
            setState(() => _blockedArtists.remove(artist));
            _saveList('beatbox_blocked_artists', _blockedArtists);
          },
          onBackupLibrary: _exportLibraryBackup,
          onRestoreLibrary: _restoreLibraryBackup,
          onResetStats: () async {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setInt('beatbox_total_plays', 0);
            await prefs.setInt('beatbox_total_sec', 0);
            await prefs.remove('beatbox_play_counts');
            setState(() {
              _totalPlays = 0;
              _totalSecondsListened = 0;
              _songPlayCounts = {};
            });
          },
        ),
      ),
    );
  }

  Widget _buildExploreTab() {
    final genres = [
      ('Bollywood Hits', 'Bollywood Top Hits', const [Color(0xFFEC4899), Color(0xFFBE185D)]),
      ('Punjabi Tadka', 'Punjabi Hits', const [Color(0xFFF59E0B), Color(0xFFD97706)]),
      ('Lo-Fi & Chill', 'Lo-Fi Hindi Chill', const [Color(0xFF6366F1), Color(0xFF4338CA)]),
      ('Workout Energy', 'Workout Gym Hindi', const [Color(0xFFEF4444), Color(0xFFB91C1C)]),
      ('Party Anthems', 'Party Dance Bollywood', const [Color(0xFF10B981), Color(0xFF047857)]),
      ('90s Retro', '90s Bollywood Evergreen', const [Color(0xFF8B5CF6), Color(0xFF6D28D9)]),
      ('Romantic', 'Romantic Love Songs', const [Color(0xFFF43F5E), Color(0xFFE11D48)]),
      ('Devotional', 'Bhakti Aarti Songs', const [Color(0xFF0EA5E9), Color(0xFF0369A1)]),
    ];

    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Text(
            'Explore Moods & Genres',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: genres.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 2.1,
            ),
            itemBuilder: (_, i) {
              final g = genres[i];
              return GestureDetector(
                onTap: () {
                  _searchController.text = g.$2;
                  setState(() => _tabIndex = 2);
                  _performSearch(g.$2);
                },
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: g.$3,
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Align(
                    alignment: Alignment.bottomLeft,
                    child: Text(
                      g.$1,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 22, 16, 8),
          child: Text(
            'Top Charts',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
        ),
        ..._trendingSongs.take(10).map((s) => _buildSongTile(s, _trendingSongs)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget bodyTab;
    if (_tabIndex == 0) {
      bodyTab = _buildHomeTab();
    } else if (_tabIndex == 1) {
      bodyTab = _buildExploreTab();
    } else if (_tabIndex == 2) {
      bodyTab = _buildSearchTab();
    } else {
      bodyTab = _buildLibraryTab();
    }

    final bgColor = _amoledMode ? Colors.black : const Color(0xFF121212);

    return PopScope(
      canPop: !(_isFullPlayerOpen && _currentSong != null),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isFullPlayerOpen) {
          setState(() => _isFullPlayerOpen = false);
        }
      },
      child: Stack(
        children: [
          Scaffold(
            backgroundColor: bgColor,
            appBar: AppBar(
              backgroundColor: bgColor,
              title: BeatBoxLogo(accentColor: _effectiveAccent),
              actions: [
                IconButton(
                  icon: Icon(Icons.settings_outlined, color: _effectiveAccent),
                  tooltip: 'Settings',
                  onPressed: _openSettingsScreen,
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: ActionChip(
                    avatar: Icon(Icons.graphic_eq, size: 15, color: _effectiveAccent),
                    label: Text(
                      _crossfadeSeconds > 0 ? '${_crossfadeSeconds}s' : 'Off',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                    backgroundColor: const Color(0xFF242424),
                    side: BorderSide.none,
                    onPressed: _showCrossfadeSheet,
                  ),
                ),
              ],
            ),
            body: Column(
              children: [
                Expanded(child: bodyTab),
                _buildMiniPlayer(),
              ],
            ),
            bottomNavigationBar: NavigationBar(
              backgroundColor: bgColor,
              indicatorColor: _effectiveAccent.withOpacity(0.24),
              selectedIndex: _tabIndex,
              onDestinationSelected: (idx) => setState(() {
                _tabIndex = idx;
                if (idx != 3) _selectedPlaylist = null;
              }),
              destinations: [
                NavigationDestination(
                  icon: const Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home_filled, color: _effectiveAccent),
                  label: 'Home',
                ),
                NavigationDestination(
                  icon: const Icon(Icons.explore_outlined),
                  selectedIcon: Icon(Icons.explore, color: _effectiveAccent),
                  label: 'Explore',
                ),
                NavigationDestination(
                  icon: const Icon(Icons.search_rounded),
                  selectedIcon: Icon(Icons.search_rounded, color: _effectiveAccent),
                  label: 'Search',
                ),
                NavigationDestination(
                  icon: const Icon(Icons.library_music_outlined),
                  selectedIcon: Icon(Icons.library_music, color: _effectiveAccent),
                  label: 'Library',
                ),
              ],
            ),
          ),
          if (_currentSong != null)
            AnimatedSlide(
              offset: _isFullPlayerOpen ? Offset.zero : const Offset(0, 1),
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              child: IgnorePointer(
                ignoring: !_isFullPlayerOpen,
                child: NowPlayingScreen(
                  song: _currentSong!,
                  accentThemeColor: _effectiveAccent,
                  playerBgStyle: _playerBgStyle,
                  playerLayoutStyle: _playerLayoutStyle,
                  isPlaying: _isPlaying,
                  isLoadingAudio: _isLoadingAudio,
                  position: _position,
                  duration: _duration,
                  isLiked: _isLiked(_currentSong!.id),
                  isDownloaded: _findDownloaded(_currentSong!.id) != null,
                  isDownloading: _downloadingIds.contains(_currentSong!.id),
                  shuffle: _shuffle,
                  repeat: _repeat,
                  crossfadeSeconds: _crossfadeSeconds,
                  playbackSpeed: _playbackSpeed,
                  sleepTimerMinutesLeft: _sleepTimerMinutesLeft,
                  onClose: () => setState(() => _isFullPlayerOpen = false),
                  onTogglePlay: _togglePlayPause,
                  onPrev: _playPrev,
                  onNext: () => _playNext(),
                  onSeek: (dur) => _player.seek(dur),
                  onToggleLike: () => _toggleLike(_currentSong!),
                  onDownload: () => _downloadSong(_currentSong!),
                  onToggleShuffle: () async {
                    final next = !_shuffle;
                    setState(() => _shuffle = next);
                    await _player.setShuffleModeEnabled(next);
                  },
                  onToggleRepeat: () async {
                    final next = !_repeat;
                    setState(() => _repeat = next);
                    await _player.setLoopMode(next ? LoopMode.one : LoopMode.all);
                  },
                  onOpenCrossfadeSettings: _showCrossfadeSheet,
                  onOpenSoundSettings: _showSoundAndThemeSheet,
                  onOpenQueue: _showQueueSheet,
                  onOpenSleepTimer: _showSleepTimerSheet,
                  onAddToPlaylist: () => _showAddToPlaylistSheet(_currentSong!),
                  onShowMediaInfo: () => _showMediaInfoDialog(_currentSong!),
                  onTapArtist: () => _searchArtistSongs(_currentSong!.artist),
                  onAlbumColorExtracted: (c) {
                    if (mounted && _dynamicAlbumColor != c) {
                      setState(() => _dynamicAlbumColor = c);
                    }
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}
