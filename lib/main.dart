import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// Streams audio bytes through youtube_explode_dart's own HTTP client
/// so Android ExoPlayer doesn't stall or get 403-blocked by googlevideo.com.
class YouTubeAudioSource extends StreamAudioSource {
  final YoutubeExplode yt;
  final AudioOnlyStreamInfo streamInfo;

  YouTubeAudioSource(this.yt, this.streamInfo);

  @override
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    final total = streamInfo.size.totalBytes;
    final rangeStart = start ?? 0;
    final rangeEnd = end ?? total;

    final rawStream = yt.videos.streamsClient.get(streamInfo);
    final slicedStream = _sliceStream(rawStream, rangeStart, rangeEnd);

    return StreamAudioResponse(
      sourceLength: total,
      contentLength: rangeEnd - rangeStart,
      offset: rangeStart,
      stream: slicedStream,
      contentType: streamInfo.codec.mimeType,
    );
  }

  Stream<List<int>> _sliceStream(
    Stream<List<int>> source,
    int start,
    int end,
  ) async* {
    int currentPos = 0;
    await for (final chunk in source) {
      final chunkEnd = currentPos + chunk.length;
      if (chunkEnd <= start) {
        currentPos = chunkEnd;
        continue;
      }
      if (currentPos >= end) {
        break;
      }
      final sliceStart = start > currentPos ? start - currentPos : 0;
      final sliceEnd = end < chunkEnd ? end - currentPos : chunk.length;
      yield chunk.sublist(sliceStart, sliceEnd);
      currentPos = chunkEnd;
      if (currentPos >= end) break;
    }
  }
}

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

class SongItem {
  final String id;
  final String title;
  final String artist;
  final String thumbnail;
  final int durationSeconds;

  SongItem({
    required this.id,
    required this.title,
    required this.artist,
    required this.thumbnail,
    required this.durationSeconds,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artist': artist,
        'thumbnail': thumbnail,
        'durationSeconds': durationSeconds,
      };

  factory SongItem.fromJson(Map<String, dynamic> json) => SongItem(
        id: json['id'] as String,
        title: json['title'] as String,
        artist: json['artist'] as String,
        thumbnail: json['thumbnail'] as String,
        durationSeconds: (json['durationSeconds'] as num?)?.toInt() ?? 0,
      );
}

class BeatBoxHome extends StatefulWidget {
  const BeatBoxHome({super.key});

  @override
  State<BeatBoxHome> createState() => _BeatBoxHomeState();
}

class _BeatBoxHomeState extends State<BeatBoxHome> {
  final YoutubeExplode _yt = YoutubeExplode();
  final AudioPlayer _player = AudioPlayer();
  final TextEditingController _searchController = TextEditingController();

  int _tabIndex = 0;
  bool _isSearching = false;
  bool _isLoadingAudio = false;
  String? _errorMsg;

  List<SongItem> _searchResults = [];
  List<SongItem> _likedSongs = [];
  List<SongItem> _queue = [];
  int _currentIndex = -1;

  bool _isPlaying = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  final List<String> _quickQueries = [
    'Arijit Singh Hits',
    'Lo-Fi Chill Beats',
    'Punjabi Top Songs',
    'Alan Walker',
    'Bollywood Romantic',
    'English Pop Hits',
  ];

  SongItem? get _currentSong =>
      (_currentIndex >= 0 && _currentIndex < _queue.length)
          ? _queue[_currentIndex]
          : null;

  @override
  void initState() {
    super.initState();
    _loadLikedSongs();
    _setupPlayerListeners();
    _performSearch('Trending Hindi Songs');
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
            _errorMsg = 'Audio stream error: ${e.toString()}';
          });
        }
      },
    );
  }

  Future<void> _loadLikedSongs() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList('beatbox_liked_songs') ?? [];
    setState(() {
      _likedSongs = raw
          .map((s) => SongItem.fromJson(jsonDecode(s) as Map<String, dynamic>))
          .toList();
    });
  }

  Future<void> _saveLikedSongs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      'beatbox_liked_songs',
      _likedSongs.map((s) => jsonEncode(s.toJson())).toList(),
    );
  }

  bool _isLiked(String id) => _likedSongs.any((s) => s.id == id);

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

  Future<void> _performSearch(String query) async {
    final clean = query.trim();
    if (clean.isEmpty) return;

    setState(() {
      _isSearching = true;
      _errorMsg = null;
    });

    try {
      final results = await _yt.search.search(clean);
      final mapped = results
          .take(20)
          .map(
            (v) => SongItem(
              id: v.id.value,
              title: v.title,
              artist: v.author,
              thumbnail: v.thumbnails.highResUrl,
              durationSeconds: v.duration?.inSeconds ?? 0,
            ),
          )
          .toList();

      if (mounted) {
        setState(() {
          _searchResults = mapped;
          if (mapped.isEmpty) {
            _errorMsg = 'No songs found. Try another keyword.';
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMsg = 'Search failed. Check your internet connection.';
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
        await _player.play();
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

      StreamManifest manifest;
      try {
        manifest = await _yt.videos.streams
            .getManifest(
              song.id,
              ytClients: [YoutubeApiClient.androidVr],
            )
            .timeout(const Duration(seconds: 12));
      } catch (_) {
        manifest = await _yt.videos.streams
            .getManifest(
              song.id,
              ytClients: [YoutubeApiClient.ios],
            )
            .timeout(const Duration(seconds: 12));
      }

      if (manifest.audioOnly.isEmpty) {
        throw Exception('No audio stream available for this video');
      }

      final audioInfo = manifest.audioOnly.withHighestBitrate();
      await _player
          .setAudioSource(YouTubeAudioSource(_yt, audioInfo))
          .timeout(const Duration(seconds: 15));
      unawaited(_player.play());
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoadingAudio = false;
          _errorMsg = 'Playback error: ${e.toString()}';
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
    _yt.close();
    _player.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Widget _buildSongTile(SongItem song, List<SongItem> list) {
    final isCurrent = _currentSong?.id == song.id;
    final liked = _isLiked(song.id);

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
            child: const Icon(Icons.music_note, color: Colors.white54),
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
              hintText: 'Search any song or artist...',
              hintStyle: const TextStyle(color: Colors.white54),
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

  Widget _buildMiniPlayer() {
    final song = _currentSong;
    if (song == null) return const SizedBox.shrink();

    final maxSec = _duration.inSeconds > 0 ? _duration.inSeconds.toDouble() : 1.0;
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
                  errorBuilder: (_, __, ___) => const Icon(Icons.music_note),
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
                            : Icons.play_circle_filled,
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
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.album, color: Color(0xFF1DB954)),
            SizedBox(width: 8),
            Text(
              'BeatBox',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: _tabIndex == 0 ? _buildDiscoverTab() : _buildLikedTab(),
          ),
          _buildMiniPlayer(),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        backgroundColor: const Color(0xFF121212),
        selectedItemColor: const Color(0xFF1DB954),
        unselectedItemColor: Colors.white54,
        currentIndex: _tabIndex,
        onTap: (idx) => setState(() => _tabIndex = idx),
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.explore),
            label: 'Discover',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.favorite),
            label: 'Liked',
          ),
        ],
      ),
    );
  }
}
