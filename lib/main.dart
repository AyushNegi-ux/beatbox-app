import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'services/jiosaavn_service.dart';

void main() {
  runApp(const BeatBoxApp());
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

/// Custom glowing BeatBox logo widget for the header
class BeatBoxLogo extends StatelessWidget {
  const BeatBoxLogo({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 36,
          height: 36,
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
            size: 22,
          ),
        ),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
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
            const Text(
              '320KBPS · OFFLINE READY',
              style: TextStyle(
                fontSize: 8.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.1,
                color: Colors.white54,
              ),
            ),
          ],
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

  int _tabIndex = 0; // 0 = Discover, 1 = Liked, 2 = Offline
  bool _isSearching = false;
  bool _isLoadingAudio = false;
  String? _errorMsg;

  List<SongItem> _searchResults = [];
  List<SongItem> _likedSongs = [];
  List<SongItem> _downloadedSongs = [];
  final Set<String> _downloadingIds = {};

  List<SongItem> _queue = [];
  int _currentIndex = -1;

  bool _isPlaying = false;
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
    _performSearch('Trending Hindi');
  }

  void _setupPlayerListeners() {
    _player.positionStream.listen((pos) {
      if (mounted) setState(() => _position = pos);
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
      if (state.processingState == ProcessingState.completed) {
        _playNext();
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

    final validDownloads = <SongItem>[];
    for (final raw in downloadedRaw) {
      final song = SongItem.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      if (song.localPath != null && await File(song.localPath!).exists()) {
        validDownloads.add(song);
      }
    }

    if (mounted) {
      setState(() {
        _likedSongs = likedRaw
            .map((s) => SongItem.fromJson(jsonDecode(s) as Map<String, dynamic>))
            .toList();
        _downloadedSongs = validDownloads;
      });
    }
  }

  Future<void> _saveLikedSongs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      'beatbox_liked_v2',
      _likedSongs.map((s) => jsonEncode(s.toJson())).toList(),
    );
  }

  Future<void> _saveDownloadedSongs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      'beatbox_downloaded_v1',
      _downloadedSongs.map((s) => jsonEncode(s.toJson())).toList(),
    );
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
    _saveLikedSongs();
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
        setState(() {
          _downloadedSongs.insert(0, savedSong);
        });
        await _saveDownloadedSongs();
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
        setState(() {
          _errorMsg = 'Download failed: ${e.toString()}';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _downloadingIds.remove(song.id));
      }
    }
  }

  Future<void> _deleteDownload(SongItem song) async {
    if (song.localPath != null) {
      final f = File(song.localPath!);
      if (await f.exists()) {
        await f.delete();
      }
    }
    setState(() {
      _downloadedSongs.removeWhere((s) => s.id == song.id);
    });
    await _saveDownloadedSongs();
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
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMsg = 'Search failed. Check internet or try Offline tab.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isSearching = false);
      }
    }
  }

  Future<void> _playSongFromList(SongItem song, List<SongItem> list) async {
    if (_currentSong?.id == song.id) {
      if (_isPlaying) {
        await _player.pause();
      } else {
        unawaited(_player.play());
      }
      return;
    }

    final idx = list.indexWhere((s) => s.id == song.id);
    setState(() {
      _queue = List.from(list);
      _currentIndex = idx >= 0 ? idx : 0;
      _isLoadingAudio = true;
      _errorMsg = null;
      _position = Duration.zero;
      _duration = Duration(seconds: song.durationSeconds);
    });

    try {
      await _player.stop();
      final offlineVersion = _findDownloaded(song.id);
      if (offlineVersion?.localPath != null &&
          await File(offlineVersion!.localPath!).exists()) {
        await _player.setFilePath(offlineVersion.localPath!);
      } else {
        await _player
            .setUrl(song.streamUrl)
            .timeout(const Duration(seconds: 15));
      }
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

  Future<void> _playNext() async {
    if (_queue.isEmpty) return;
    final nextIdx = (_currentIndex + 1) % _queue.length;
    await _playSongFromList(_queue[nextIdx], _queue);
  }

  Future<void> _playPrev() async {
    if (_queue.isEmpty) return;
    final prevIdx = (_currentIndex - 1 + _queue.length) % _queue.length;
    await _playSongFromList(_queue[prevIdx], _queue);
  }

  String _formatDuration(Duration d) {
    final mins = d.inMinutes.remainder(60).toString().padLeft(1, '0');
    final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  void dispose() {
    _player.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Widget _buildSongTile(
    SongItem song,
    List<SongItem> list, {
    bool isOfflineTab = false,
  }) {
    final isCurrent = _currentSong?.id == song.id;
    final liked = _isLiked(song.id);
    final isDownloaded = _findDownloaded(song.id) != null;
    final isDownloading = _downloadingIds.contains(song.id);

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.network(
          song.thumbnail,
          width: 54,
          height: 54,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Container(
            width: 54,
            height: 54,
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
          if (isOfflineTab)
            IconButton(
              icon: const Icon(Icons.delete_outline, color: Colors.white54, size: 20),
              tooltip: 'Remove download',
              onPressed: () => _deleteDownload(song),
            )
          else if (isDownloading)
            const SizedBox(
              width: 36,
              height: 36,
              child: Padding(
                padding: EdgeInsets.all(9),
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Color(0xFF1DB954),
                ),
              ),
            )
          else
            IconButton(
              icon: Icon(
                isDownloaded
                    ? Icons.download_done_rounded
                    : Icons.download_for_offline_outlined,
                color: isDownloaded ? const Color(0xFF1DB954) : Colors.white54,
                size: 21,
              ),
              tooltip: isDownloaded ? 'Saved offline' : 'Download for offline',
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
          IconButton(
            icon: Icon(
              isCurrent && _isPlaying
                  ? Icons.pause_circle_filled
                  : Icons.play_circle_fill,
              color: const Color(0xFF1DB954),
              size: 32,
            ),
            onPressed: () => _playSongFromList(song, list),
          ),
        ],
      ),
      onTap: () => _playSongFromList(song, list),
    );
  }

  Widget _buildDiscoverTab() {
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
              hintText: 'Search Bollywood, Punjabi, English songs...',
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
        const SizedBox(height: 6),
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

  Widget _buildLikedTab() {
    if (_likedSongs.isEmpty) {
      return const Center(
        child: Text(
          'No liked songs yet.\nTap the heart icon on any song!',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white60, fontSize: 14),
        ),
      );
    }

    return ListView.builder(
      itemCount: _likedSongs.length,
      itemBuilder: (_, i) => _buildSongTile(_likedSongs[i], _likedSongs),
    );
  }

  Widget _buildOfflineTab() {
    if (_downloadedSongs.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.offline_pin_outlined, size: 52, color: Colors.white30),
              SizedBox(height: 12),
              Text(
                'No offline songs yet',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              SizedBox(height: 6),
              Text(
                'Tap the download icon on any song to listen offline without internet!',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white60, fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      itemCount: _downloadedSongs.length,
      itemBuilder: (_, i) => _buildSongTile(
        _downloadedSongs[i],
        _downloadedSongs,
        isOfflineTab: true,
      ),
    );
  }

  Widget _buildMiniPlayer() {
    final song = _currentSong;
    if (song == null) return const SizedBox.shrink();

    final maxSec =
        _duration.inSeconds > 0 ? _duration.inSeconds.toDouble() : 1.0;
    final curSec = _position.inSeconds.toDouble().clamp(0.0, maxSec);

    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF1E1E1E),
        border: Border(top: BorderSide(color: Colors.white12)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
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
                      onPressed: () => _playSongFromList(song, _queue),
                    ),
              IconButton(
                icon: const Icon(Icons.skip_next, color: Colors.white),
                onPressed: _playNext,
              ),
            ],
          ),
          Row(
            children: [
              Text(
                _formatDuration(_position),
                style: const TextStyle(fontSize: 10, color: Colors.white60),
              ),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 2.5,
                    thumbShape:
                        const RoundSliderThumbShape(enabledThumbRadius: 6),
                  ),
                  child: Slider(
                    activeColor: const Color(0xFF1DB954),
                    inactiveColor: Colors.white24,
                    min: 0,
                    max: maxSec,
                    value: curSec,
                    onChanged: (val) =>
                        _player.seek(Duration(seconds: val.toInt())),
                  ),
                ),
              ),
              Text(
                _formatDuration(_duration),
                style: const TextStyle(fontSize: 10, color: Colors.white60),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget bodyTab;
    if (_tabIndex == 0) {
      bodyTab = _buildDiscoverTab();
    } else if (_tabIndex == 1) {
      bodyTab = _buildLikedTab();
    } else {
      bodyTab = _buildOfflineTab();
    }

    return Scaffold(
      appBar: AppBar(
        title: const BeatBoxLogo(),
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
        onTap: (idx) => setState(() => _tabIndex = idx),
        items: [
          const BottomNavigationBarItem(
            icon: Icon(Icons.explore),
            label: 'Discover',
          ),
          const BottomNavigationBarItem(
            icon: Icon(Icons.favorite),
            label: 'Liked',
          ),
          BottomNavigationBarItem(
            icon: Badge(
              isLabelVisible: _downloadedSongs.isNotEmpty,
              label: Text('${_downloadedSongs.length}'),
              backgroundColor: const Color(0xFF1DB954),
              textColor: Colors.black,
              child: const Icon(Icons.offline_pin),
            ),
            label: 'Offline',
          ),
        ],
      ),
    );
  }
}
