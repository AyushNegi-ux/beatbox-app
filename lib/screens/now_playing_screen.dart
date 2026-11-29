import 'package:flutter/material.dart';
import 'package:palette_generator/palette_generator.dart';
import '../services/jiosaavn_service.dart';
import '../services/lyrics_service.dart';

class NowPlayingScreen extends StatefulWidget {
  final SongItem song;
  final bool isPlaying;
  final bool isLoadingAudio;
  final Duration position;
  final Duration duration;
  final bool isLiked;
  final bool isDownloaded;
  final bool isDownloading;
  final bool shuffle;
  final bool repeat;
  final int crossfadeSeconds;
  final int? sleepTimerMinutesLeft;
  final VoidCallback onClose;
  final VoidCallback onTogglePlay;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final ValueChanged<Duration> onSeek;
  final VoidCallback onToggleLike;
  final VoidCallback onDownload;
  final VoidCallback onToggleShuffle;
  final VoidCallback onToggleRepeat;
  final VoidCallback onOpenCrossfadeSettings;
  final VoidCallback onOpenQueue;
  final VoidCallback onOpenSleepTimer;
  final VoidCallback onAddToPlaylist;

  const NowPlayingScreen({
    super.key,
    required this.song,
    required this.isPlaying,
    required this.isLoadingAudio,
    required this.position,
    required this.duration,
    required this.isLiked,
    required this.isDownloaded,
    required this.isDownloading,
    required this.shuffle,
    required this.repeat,
    required this.crossfadeSeconds,
    required this.sleepTimerMinutesLeft,
    required this.onClose,
    required this.onTogglePlay,
    required this.onPrev,
    required this.onNext,
    required this.onSeek,
    required this.onToggleLike,
    required this.onDownload,
    required this.onToggleShuffle,
    required this.onToggleRepeat,
    required this.onOpenCrossfadeSettings,
    required this.onOpenQueue,
    required this.onOpenSleepTimer,
    required this.onAddToPlaylist,
  });

  @override
  State<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends State<NowPlayingScreen> {
  Color _accentColor = const Color(0xFF1F3B2C);
  bool _showLyrics = false;
  bool _loadingLyrics = false;
  LyricsResult? _lyrics;
  String? _loadedSongId;
  final ScrollController _lyricsScrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _loadSongExtras();
  }

  @override
  void didUpdateWidget(covariant NowPlayingScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.song.id != widget.song.id) {
      _loadSongExtras();
    }
  }

  Future<void> _loadSongExtras() async {
    final currentId = widget.song.id;
    _loadedSongId = currentId;

    // 1. Extract dynamic color from album art
    if (widget.song.thumbnail.isNotEmpty) {
      try {
        final palette = await PaletteGenerator.fromImageProvider(
          NetworkImage(widget.song.thumbnail),
          maximumColorCount: 12,
        );
        if (mounted && _loadedSongId == currentId) {
          setState(() {
            _accentColor = palette.dominantColor?.color ??
                palette.vibrantColor?.color ??
                const Color(0xFF1F3B2C);
          });
        }
      } catch (_) {
        // Keep default color
      }
    }

    // 2. Fetch synced lyrics from LRCLIB
    if (mounted) {
      setState(() {
        _loadingLyrics = true;
        _lyrics = null;
      });
    }
    final result = await LyricsService.fetchLyrics(
      title: widget.song.title,
      artist: widget.song.artist,
    );
    if (mounted && _loadedSongId == currentId) {
      setState(() {
        _lyrics = result;
        _loadingLyrics = false;
      });
    }
  }

  int _activeLyricIndex() {
    final lines = _lyrics?.syncedLines ?? [];
    if (lines.isEmpty) return -1;
    int active = -1;
    for (int i = 0; i < lines.length; i++) {
      if (widget.position >= lines[i].time) {
        active = i;
      } else {
        break;
      }
    }
    return active;
  }

  String _formatDuration(Duration d) {
    final mins = d.inMinutes.remainder(60).toString().padLeft(1, '0');
    final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  void dispose() {
    _lyricsScrollController.dispose();
    super.dispose();
  }

  Widget _buildArtworkOrLyrics() {
    if (!_showLyrics) {
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 330),
        child: AspectRatio(
          aspectRatio: 1,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.6),
                  blurRadius: 28,
                  offset: const Offset(0, 14),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Image.network(
                widget.song.thumbnail,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                  color: const Color(0xFF282828),
                  child: const Icon(
                    Icons.music_note,
                    size: 90,
                    color: Color(0xFF1DB954),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    // Synced / Plain Lyrics View
    final activeIdx = _activeLyricIndex();
    return Container(
      width: double.infinity,
      height: 320,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.35),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white12),
      ),
      child: _loadingLyrics
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFF1DB954)),
            )
          : (_lyrics == null || !_lyrics!.hasAny)
              ? const Center(
                  child: Text(
                    'No lyrics available for this song.',
                    style: TextStyle(color: Colors.white60, fontSize: 14),
                  ),
                )
              : _lyrics!.hasSynced
                  ? ListView.builder(
                      controller: _lyricsScrollController,
                      itemCount: _lyrics!.syncedLines.length,
                      itemBuilder: (_, i) {
                        final line = _lyrics!.syncedLines[i];
                        final isCurrent = i == activeIdx;
                        return GestureDetector(
                          onTap: () => widget.onSeek(line.time),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Text(
                              line.text,
                              style: TextStyle(
                                fontSize: isCurrent ? 18 : 15,
                                fontWeight: isCurrent
                                    ? FontWeight.w800
                                    : FontWeight.w500,
                                color: isCurrent
                                    ? const Color(0xFF1DB954)
                                    : Colors.white54,
                              ),
                            ),
                          ),
                        );
                      },
                    )
                  : SingleChildScrollView(
                      child: Text(
                        _lyrics!.plainLyrics ?? '',
                        style: const TextStyle(
                          fontSize: 15,
                          height: 1.6,
                          color: Colors.white70,
                        ),
                      ),
                    ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxSec =
        widget.duration.inSeconds > 0 ? widget.duration.inSeconds.toDouble() : 1.0;
    final curSec = widget.position.inSeconds.toDouble().clamp(0.0, maxSec);

    return Scaffold(
      body: AnimatedContainer(
        duration: const Duration(milliseconds: 500),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              _accentColor.withOpacity(0.85),
              const Color(0xFF121212),
              const Color(0xFF0A0A0A),
            ],
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
            child: Column(
              children: [
                // Top Bar with Downward Arrow + Album + Crossfade Pill
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      icon: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 34,
                        color: Colors.white,
                      ),
                      tooltip: 'Minimize player',
                      onPressed: widget.onClose,
                    ),
                    Column(
                      children: [
                        const Text(
                          'NOW PLAYING',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.5,
                            color: Colors.white70,
                          ),
                        ),
                        if (widget.song.album.isNotEmpty)
                          SizedBox(
                            width: 170,
                            child: Text(
                              widget.song.album,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                      ],
                    ),
                    InkWell(
                      onTap: widget.onOpenCrossfadeSettings,
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: widget.crossfadeSeconds > 0
                              ? const Color(0xFF1DB954).withOpacity(0.2)
                              : Colors.white10,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: widget.crossfadeSeconds > 0
                                ? const Color(0xFF1DB954)
                                : Colors.white24,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.graphic_eq,
                              size: 14,
                              color: widget.crossfadeSeconds > 0
                                  ? const Color(0xFF1DB954)
                                  : Colors.white70,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              widget.crossfadeSeconds > 0
                                  ? '${widget.crossfadeSeconds}s'
                                  : 'Off',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: widget.crossfadeSeconds > 0
                                    ? const Color(0xFF1DB954)
                                    : Colors.white70,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                const Spacer(),
                _buildArtworkOrLyrics(),
                const Spacer(),

                // Title, Artist, Download, Playlist, Like
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            widget.song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (widget.isDownloading)
                      const Padding(
                        padding: EdgeInsets.all(10),
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: Color(0xFF1DB954),
                          ),
                        ),
                      )
                    else
                      IconButton(
                        icon: Icon(
                          widget.isDownloaded
                              ? Icons.download_done_rounded
                              : Icons.download_for_offline_outlined,
                          color: widget.isDownloaded
                              ? const Color(0xFF1DB954)
                              : Colors.white70,
                          size: 25,
                        ),
                        onPressed: widget.onDownload,
                      ),
                    IconButton(
                      icon: const Icon(
                        Icons.playlist_add_rounded,
                        color: Colors.white70,
                        size: 26,
                      ),
                      onPressed: widget.onAddToPlaylist,
                    ),
                    IconButton(
                      icon: Icon(
                        widget.isLiked ? Icons.favorite : Icons.favorite_border,
                        color: widget.isLiked
                            ? const Color(0xFF1DB954)
                            : Colors.white70,
                        size: 26,
                      ),
                      onPressed: widget.onToggleLike,
                    ),
                  ],
                ),

                const SizedBox(height: 12),

                // Seek Bar
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 4,
                    thumbShape:
                        const RoundSliderThumbShape(enabledThumbRadius: 7),
                    overlayShape:
                        const RoundSliderOverlayShape(overlayRadius: 14),
                  ),
                  child: Slider(
                    activeColor: const Color(0xFF1DB954),
                    inactiveColor: Colors.white24,
                    min: 0,
                    max: maxSec,
                    value: curSec,
                    onChanged: (val) =>
                        widget.onSeek(Duration(seconds: val.toInt())),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _formatDuration(widget.position),
                        style: const TextStyle(fontSize: 12, color: Colors.white60),
                      ),
                      Text(
                        _formatDuration(widget.duration),
                        style: const TextStyle(fontSize: 12, color: Colors.white60),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 10),

                // Main Playback Controls
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      icon: Icon(
                        Icons.shuffle_rounded,
                        color: widget.shuffle
                            ? const Color(0xFF1DB954)
                            : Colors.white54,
                        size: 24,
                      ),
                      onPressed: widget.onToggleShuffle,
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.skip_previous_rounded,
                        color: Colors.white,
                        size: 40,
                      ),
                      onPressed: widget.onPrev,
                    ),
                    GestureDetector(
                      onTap: widget.onTogglePlay,
                      child: Container(
                        width: 66,
                        height: 66,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white,
                        ),
                        child: widget.isLoadingAudio
                            ? const Padding(
                                padding: EdgeInsets.all(20),
                                child: CircularProgressIndicator(
                                  strokeWidth: 3,
                                  color: Colors.black,
                                ),
                              )
                            : Icon(
                                widget.isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                color: Colors.black,
                                size: 42,
                              ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.skip_next_rounded,
                        color: Colors.white,
                        size: 40,
                      ),
                      onPressed: widget.onNext,
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.repeat_rounded,
                        color: widget.repeat
                            ? const Color(0xFF1DB954)
                            : Colors.white54,
                        size: 24,
                      ),
                      onPressed: widget.onToggleRepeat,
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                // Bottom Utility Row: Lyrics, Sleep Timer, Up Next Queue
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    TextButton.icon(
                      onPressed: () => setState(() => _showLyrics = !_showLyrics),
                      icon: Icon(
                        Icons.lyrics_outlined,
                        size: 18,
                        color: _showLyrics
                            ? const Color(0xFF1DB954)
                            : Colors.white70,
                      ),
                      label: Text(
                        _showLyrics ? 'Cover' : 'Lyrics',
                        style: TextStyle(
                          fontSize: 12,
                          color: _showLyrics
                              ? const Color(0xFF1DB954)
                              : Colors.white70,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: widget.onOpenSleepTimer,
                      icon: Icon(
                        Icons.bedtime_outlined,
                        size: 18,
                        color: widget.sleepTimerMinutesLeft != null
                            ? const Color(0xFF1DB954)
                            : Colors.white70,
                      ),
                      label: Text(
                        widget.sleepTimerMinutesLeft != null
                            ? '${widget.sleepTimerMinutesLeft}m'
                            : 'Timer',
                        style: TextStyle(
                          fontSize: 12,
                          color: widget.sleepTimerMinutesLeft != null
                              ? const Color(0xFF1DB954)
                              : Colors.white70,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: widget.onOpenQueue,
                      icon: const Icon(
                        Icons.queue_music_rounded,
                        size: 18,
                        color: Colors.white70,
                      ),
                      label: const Text(
                        'Queue',
                        style: TextStyle(fontSize: 12, color: Colors.white70),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
