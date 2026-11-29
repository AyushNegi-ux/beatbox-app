import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'screens/now_playing_screen.dart';
import 'services/jiosaavn_service.dart';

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
  const BeatBoxLogo({super.key});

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
            gradient: const LinearGradient(
              colors: [Color(0xFF1DB954), Color(0xFF10B981)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF1DB954).withOpacity(0.45),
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
          text: const TextSpan(
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.5,
            ),
            children: [
              TextSpan(text: 'Beat', style: TextStyle(color: Colors.white)),
              TextSpan(
                text: 'Box',
                style: TextStyle(color: Color(0xFF1DB954)),
              ),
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
  final AudioPlayer _player = AudioPlayer();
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
  final Set<String> _downloadingIds = {};

  List<SongItem> _queue = [];
  int _currentIndex = -1;

  bool _isPlaying = false;
  bool _shuffle = false;
  bool _repeat = false;
  int _crossfadeSeconds = 5;
  int _crossfadeTriggeredIndex = -1;
  bool _isCrossfading = false;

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

  SongItem? get _currentSong =>
      (_currentIndex >= 0 && _currentIndex < _queue.length)
          ? _queue[_currentIndex]
          : null;

  @override
  void initState() {
    super.initState();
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
      if (mounted) {
        setState(() {
          _trendingSongs = results[0];
          _romanticSongs = results[1];
          if (_searchResults.isEmpty) {
            _searchResults = results[0];
          }
          _isLoadingHome = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingHome = false);
    }
  }

  void _setupPlayerListeners() {
    _player.positionStream.listen((pos) {
      if (!mounted) return;
      setState(() => _position = pos);

      // Smooth fade-out -> switch -> fade-in crossfade before song ends
      if (_crossfadeSeconds > 0 &&
          _isPlaying &&
          !_isCrossfading &&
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

      if (state.processingState == ProcessingState.completed && !_isCrossfading) {
        if (_repeat) {
          _player.seek(Duration.zero);
          unawaited(_player.play());
        } else {
          _playNext(allowCrossfade: false);
        }
      }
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
  }

  Future<void> _setCrossfadeSeconds(int seconds) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('beatbox_crossfade_sec', seconds);
    if (mounted) setState(() => _crossfadeSeconds = seconds);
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
            backgroundColor: const Color(0xFF1DB954),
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
    });

    try {
      final results = await JioSaavnService.searchSongs(clean);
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

  int _getNextIndex() {
    if (_queue.isEmpty) return -1;
    if (_shuffle && _queue.length > 1) {
      var next = Random().nextInt(_queue.length);
      if (next == _currentIndex) next = (_currentIndex + 1) % _queue.length;
      return next;
    }
    return (_currentIndex + 1) % _queue.length;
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
    final nextIdx = _getNextIndex();
    if (nextIdx < 0) return;

    _isCrossfading = true;
    final fadeMs = max(600, (_crossfadeSeconds * 500));
    try {
      await _fadeVolume(1.0, 0.05, fadeMs);
      final nextSong = _queue[nextIdx];
      setState(() {
        _currentIndex = nextIdx;
        _crossfadeTriggeredIndex = -1;
        _position = Duration.zero;
        _duration = Duration(seconds: nextSong.durationSeconds);
      });
      _recordRecentlyPlayed(nextSong);
      await _player.setAudioSource(await _buildAudioSource(nextSong));
      unawaited(_player.play());
      await _fadeVolume(0.05, 1.0, fadeMs);
    } catch (_) {
      await _player.setVolume(1.0);
    } finally {
      _isCrossfading = false;
    }
  }

  Future<void> _playSongFromList(
    SongItem song,
    List<SongItem> list, {
    bool openFullPlayer = true,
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

    final idx = list.indexWhere((s) => s.id == song.id);
    setState(() {
      _queue = List.from(list);
      _currentIndex = idx >= 0 ? idx : 0;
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
      final source = await _buildAudioSource(song);
      await _player.setAudioSource(source).timeout(const Duration(seconds: 15));
      unawaited(_player.play());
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
    final nextIdx = _getNextIndex();
    if (nextIdx >= 0) {
      await _playSongFromList(_queue[nextIdx], _queue, openFullPlayer: false);
    }
  }

  Future<void> _playPrev() async {
    if (_queue.isEmpty) return;
    if (_position.inSeconds > 3) {
      await _player.seek(Duration.zero);
      return;
    }
    final prevIdx = (_currentIndex - 1 + _queue.length) % _queue.length;
    await _playSongFromList(_queue[prevIdx], _queue, openFullPlayer: false);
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
              backgroundColor: const Color(0xFF1DB954),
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
              leading: const CircleAvatar(
                backgroundColor: Color(0xFF1DB954),
                child: Icon(Icons.add, color: Colors.black),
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
                        backgroundColor: const Color(0xFF1DB954),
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
                const Row(
                  children: [
                    Icon(Icons.graphic_eq, color: Color(0xFF1DB954)),
                    SizedBox(width: 10),
                    Text(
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
                      selectedColor: const Color(0xFF1DB954),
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
              const Row(
                children: [
                  Icon(Icons.bedtime_outlined, color: Color(0xFF1DB954)),
                  SizedBox(width: 10),
                  Text(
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
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Up Next Queue',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView.builder(
                itemCount: _queue.length,
                itemBuilder: (_, i) {
                  final s = _queue[i];
                  final isCurrent = i == _currentIndex;
                  return ListTile(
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
                        color: isCurrent ? const Color(0xFF1DB954) : Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      s.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      _playSongFromList(s, _queue, openFullPlayer: false);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatDuration(Duration d) {
    final mins = d.inMinutes.remainder(60).toString().padLeft(1, '0');
    final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  void dispose() {
    _sleepTimer?.cancel();
    _player.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Widget _buildSongTile(
    SongItem song,
    List<SongItem> list, {
    bool isOfflineTab = false,
    VoidCallback? onRemoveFromPlaylist,
  }) {
    final isCurrent = _currentSong?.id == song.id;
    final liked = _isLiked(song.id);
    final isDownloaded = _findDownloaded(song.id) != null;
    final isDownloading = _downloadingIds.contains(song.id);

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.network(
          song.thumbnail,
          width: 52,
          height: 52,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Container(
            width: 52,
            height: 52,
            color: const Color(0xFF282828),
            child: const Icon(Icons.music_note, color: Color(0xFF1DB954)),
          ),
        ),
      ),
      title: Text(
        song.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: 14,
          color: isCurrent ? const Color(0xFF1DB954) : Colors.white,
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
            const SizedBox(
              width: 34,
              height: 34,
              child: Padding(
                padding: EdgeInsets.all(8),
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Color(0xFF1DB954),
                ),
              ),
            )
          else if (!isOfflineTab)
            IconButton(
              icon: Icon(
                isDownloaded
                    ? Icons.download_done_rounded
                    : Icons.download_for_offline_outlined,
                color: isDownloaded ? const Color(0xFF1DB954) : Colors.white54,
                size: 20,
              ),
              onPressed: () => _downloadSong(song),
            ),
          IconButton(
            icon: Icon(
              liked ? Icons.favorite : Icons.favorite_border,
              color: liked ? const Color(0xFF1DB954) : Colors.white54,
              size: 20,
            ),
            onPressed: () => _toggleLike(song),
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: Colors.white54, size: 20),
            color: const Color(0xFF242424),
            onSelected: (val) {
              if (val == 'playlist') _showAddToPlaylistSheet(song);
              if (val == 'remove' && onRemoveFromPlaylist != null) {
                onRemoveFromPlaylist();
              }
              if (val == 'delete_dl') _deleteDownload(song);
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'playlist',
                child: Text('Add to Playlist'),
              ),
              if (onRemoveFromPlaylist != null)
                const PopupMenuItem(
                  value: 'remove',
                  child: Text('Remove from Playlist'),
                ),
              if (isOfflineTab)
                const PopupMenuItem(
                  value: 'delete_dl',
                  child: Text('Delete Download'),
                ),
            ],
          ),
        ],
      ),
      onTap: () => _playSongFromList(song, list),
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
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Text(
            _greetingText(),
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
          ),
        ),
        // 2-Column Spotify Quick-Pick Grid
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
                gradient: const [Color(0xFF4F46E5), Color(0xFF1DB954)],
                onTap: () => setState(() {
                  _tabIndex = 2;
                  _libraryFilter = 1;
                  _selectedPlaylist = null;
                }),
              ),
              _quickGridCard(
                title: 'Offline (${_downloadedSongs.length})',
                icon: Icons.offline_pin,
                gradient: const [Color(0xFF059669), Color(0xFF10B981)],
                onTap: () => setState(() {
                  _tabIndex = 2;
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
          const Padding(
            padding: EdgeInsets.all(32),
            child: Center(
              child: CircularProgressIndicator(color: Color(0xFF1DB954)),
            ),
          )
        else ...[
          _buildHorizontalCarousel('Recently Played', _recentlyPlayed),
          _buildHorizontalCarousel('Trending Now', _trendingSongs),
          _buildHorizontalCarousel('Romantic Hits', _romanticSongs),
        ],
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
                icon: const Icon(Icons.arrow_forward, color: Color(0xFF1DB954)),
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
              ? const Center(
                  child: CircularProgressIndicator(color: Color(0xFF1DB954)),
                )
              : ListView.builder(
                  itemCount: _searchResults.length,
                  itemBuilder: (_, i) =>
                      _buildSongTile(_searchResults[i], _searchResults),
                ),
        ),
      ],
    );
  }

  Widget _buildLibraryTab() {
    if (_selectedPlaylist != null) {
      final pl = _selectedPlaylist!;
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
          Expanded(
            child: pl.songs.isEmpty
                ? const Center(
                    child: Text(
                      'Empty playlist. Tap ⋮ on any song to add!',
                      style: TextStyle(color: Colors.white60),
                    ),
                  )
                : ListView.builder(
                    itemCount: pl.songs.length,
                    itemBuilder: (_, i) => _buildSongTile(
                      pl.songs[i],
                      pl.songs,
                      onRemoveFromPlaylist: () {
                        setState(() => pl.songs.removeAt(i));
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

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              ChoiceChip(
                label: const Text('Playlists'),
                selected: _libraryFilter == 0,
                selectedColor: const Color(0xFF1DB954),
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
                selectedColor: const Color(0xFF1DB954),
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
                selectedColor: const Color(0xFF1DB954),
                labelStyle: TextStyle(
                  color: _libraryFilter == 2 ? Colors.black : Colors.white,
                  fontWeight: FontWeight.bold,
                ),
                onSelected: (_) => setState(() => _libraryFilter = 2),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.add_circle, color: Color(0xFF1DB954)),
                tooltip: 'New Playlist',
                onPressed: () => _showCreatePlaylistDialog(),
              ),
            ],
          ),
        ),
        Expanded(
          child: _libraryFilter == 0
              ? (_playlists.isEmpty
                  ? Center(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF1DB954),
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
                            child: const Icon(
                              Icons.queue_music,
                              color: Color(0xFF1DB954),
                            ),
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
                  ? (_likedSongs.isEmpty
                      ? const Center(
                          child: Text(
                            'No liked songs yet.',
                            style: TextStyle(color: Colors.white60),
                          ),
                        )
                      : ListView.builder(
                          itemCount: _likedSongs.length,
                          itemBuilder: (_, i) =>
                              _buildSongTile(_likedSongs[i], _likedSongs),
                        ))
                  : (_downloadedSongs.isEmpty
                      ? const Center(
                          child: Text(
                            'No offline downloads yet.',
                            style: TextStyle(color: Colors.white60),
                          ),
                        )
                      : ListView.builder(
                          itemCount: _downloadedSongs.length,
                          itemBuilder: (_, i) => _buildSongTile(
                            _downloadedSongs[i],
                            _downloadedSongs,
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
        decoration: const BoxDecoration(
          color: Color(0xFF1E1E1E),
          border: Border(top: BorderSide(color: Colors.white12)),
        ),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.network(
                    song.thumbnail,
                    width: 44,
                    height: 44,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      width: 44,
                      height: 44,
                      color: const Color(0xFF282828),
                      child: const Icon(Icons.music_note, color: Color(0xFF1DB954)),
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
                  icon: const Icon(Icons.skip_previous, color: Colors.white),
                  onPressed: _playPrev,
                ),
                _isLoadingAudio
                    ? const SizedBox(
                        width: 28,
                        height: 28,
                        child: Padding(
                          padding: EdgeInsets.all(4),
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Color(0xFF1DB954),
                          ),
                        ),
                      )
                    : IconButton(
                        icon: Icon(
                          _isPlaying
                              ? Icons.pause_circle_filled
                              : Icons.play_circle_fill,
                          color: const Color(0xFF1DB954),
                          size: 36,
                        ),
                        onPressed: _togglePlayPause,
                      ),
                IconButton(
                  icon: const Icon(Icons.skip_next, color: Colors.white),
                  onPressed: () => _playNext(),
                ),
              ],
            ),
            LinearProgressIndicator(
              value: (curSec / maxSec).clamp(0.0, 1.0),
              minHeight: 2.5,
              backgroundColor: Colors.white12,
              valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF1DB954)),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isFullPlayerOpen && _currentSong != null) {
      final song = _currentSong!;
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) setState(() => _isFullPlayerOpen = false);
        },
        child: NowPlayingScreen(
          song: song,
          isPlaying: _isPlaying,
          isLoadingAudio: _isLoadingAudio,
          position: _position,
          duration: _duration,
          isLiked: _isLiked(song.id),
          isDownloaded: _findDownloaded(song.id) != null,
          isDownloading: _downloadingIds.contains(song.id),
          shuffle: _shuffle,
          repeat: _repeat,
          crossfadeSeconds: _crossfadeSeconds,
          sleepTimerMinutesLeft: _sleepTimerMinutesLeft,
          onClose: () => setState(() => _isFullPlayerOpen = false),
          onTogglePlay: _togglePlayPause,
          onPrev: _playPrev,
          onNext: () => _playNext(),
          onSeek: (dur) => _player.seek(dur),
          onToggleLike: () => _toggleLike(song),
          onDownload: () => _downloadSong(song),
          onToggleShuffle: () => setState(() => _shuffle = !_shuffle),
          onToggleRepeat: () => setState(() => _repeat = !_repeat),
          onOpenCrossfadeSettings: _showCrossfadeSheet,
          onOpenQueue: _showQueueSheet,
          onOpenSleepTimer: _showSleepTimerSheet,
          onAddToPlaylist: () => _showAddToPlaylistSheet(song),
        ),
      );
    }

    Widget bodyTab;
    if (_tabIndex == 0) {
      bodyTab = _buildHomeTab();
    } else if (_tabIndex == 1) {
      bodyTab = _buildSearchTab();
    } else {
      bodyTab = _buildLibraryTab();
    }

    return Scaffold(
      appBar: AppBar(
        title: const BeatBoxLogo(),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: ActionChip(
              avatar: const Icon(
                Icons.graphic_eq,
                size: 16,
                color: Color(0xFF1DB954),
              ),
              label: Text(
                _crossfadeSeconds > 0
                    ? 'Crossfade ${_crossfadeSeconds}s'
                    : 'Crossfade Off',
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
      bottomNavigationBar: BottomNavigationBar(
        backgroundColor: const Color(0xFF121212),
        selectedItemColor: const Color(0xFF1DB954),
        unselectedItemColor: Colors.white54,
        currentIndex: _tabIndex,
        onTap: (idx) => setState(() {
          _tabIndex = idx;
          if (idx != 2) _selectedPlaylist = null;
        }),
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.home_filled),
            label: 'Home',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.search),
            label: 'Search',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.library_music),
            label: 'Your Library',
          ),
        ],
      ),
    );
  }
}
