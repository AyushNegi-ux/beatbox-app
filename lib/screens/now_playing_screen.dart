import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:palette_generator/palette_generator.dart';
import '../services/jiosaavn_service.dart';
import '../services/lyrics_service.dart';

class NowPlayingScreen extends StatefulWidget {
  final SongItem song;
  final Color accentThemeColor;
  final String playerBgStyle; // 'transparent', 'dynamic', 'amoled', 'midnight'
  final String playerLayoutStyle; // 'expressive', 'poster', 'vinyl', 'minimal'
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
  final double playbackSpeed;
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
  final VoidCallback onOpenSoundSettings;
  final VoidCallback onOpenQueue;
  final VoidCallback onOpenSleepTimer;
  final VoidCallback onAddToPlaylist;
  final VoidCallback onShowMediaInfo;
  final ValueChanged<Color>? onAlbumColorExtracted;

  const NowPlayingScreen({
    super.key,
    required this.song,
    required this.accentThemeColor,
    required this.playerBgStyle,
    required this.playerLayoutStyle,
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
    required this.playbackSpeed,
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
    required this.onOpenSoundSettings,
    required this.onOpenQueue,
    required this.onOpenSleepTimer,
    required this.onAddToPlaylist,
    required this.onShowMediaInfo,
    this.onAlbumColorExtracted,
  });

  @override
  State<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends State<NowPlayingScreen> {
  Color _albumColor = const Color(0xFF1F3B2C);
  bool _showLyrics = false;
  bool _loadingLyrics = false;
  LyricsResult? _lyrics;
  String? _loadedSongId;
  int _lastScrolledLine = -1;
  int _lyricsOffsetMs = 0; // ArchiveTune LyricsSyncOffset
  bool _centerLyrics = true;
  double _lyricsScale = 1.0;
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
      _lastScrolledLine = -1;
      _loadSongExtras();
    } else if (_showLyrics && _lyrics != null && _lyrics!.hasSynced) {
      final active = _activeLyricIndex();
      if (active >= 0 && active != _lastScrolledLine) {
        _lastScrolledLine = active;
        if (_lyricsScrollController.hasClients) {
          final targetOffset = (active * 42.0 - 95.0).clamp(
            0.0,
            _lyricsScrollController.position.maxScrollExtent,
          );
          _lyricsScrollController.animateTo(
            targetOffset,
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOut,
          );
        }
      }
    }
  }

  Future<void> _loadSongExtras() async {
    final currentId = widget.song.id;
    _loadedSongId = currentId;

    if (widget.song.thumbnail.isNotEmpty) {
      try {
        final palette = await PaletteGenerator.fromImageProvider(
          NetworkImage(widget.song.thumbnail),
          maximumColorCount: 12,
        );
        final extracted = palette.vibrantColor?.color ??
            palette.dominantColor?.color ??
            const Color(0xFF1DB954);
        if (mounted && _loadedSongId == currentId) {
          setState(() => _albumColor = extracted);
          widget.onAlbumColorExtracted?.call(extracted);
        }
      } catch (_) {}
    }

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
    final adjustedPos = widget.position + Duration(milliseconds: _lyricsOffsetMs);
    int active = -1;
    for (int i = 0; i < lines.length; i++) {
      if (adjustedPos >= lines[i].time) {
        active = i;
      } else {
        break;
      }
    }
    return active;
  }

  void _copyLyrics() {
    if (_lyrics == null || !_lyrics!.hasAny) return;
    final text = _lyrics!.hasSynced
        ? _lyrics!.syncedLines.map((l) => l.text).join('\n')
        : (_lyrics!.plainLyrics ?? '');
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Lyrics copied to clipboard'),
        backgroundColor: widget.accentThemeColor,
        behavior: SnackBarBehavior.floating,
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
    _lyricsScrollController.dispose();
    super.dispose();
  }

  List<Color> _backgroundGradientColors() {
    if (widget.playerBgStyle == 'amoled') {
      return [Colors.black, Colors.black, Colors.black];
    }
    if (widget.playerBgStyle == 'midnight') {
      return [
        const Color(0xFF0F172A),
        const Color(0xFF090D16),
        const Color(0xFF05070B),
      ];
    }
    return [
      _albumColor.withOpacity(0.85),
      const Color(0xFF121212),
      const Color(0xFF0A0A0A),
    ];
  }

  Widget _buildArtworkOrLyrics() {
    final primary = widget.accentThemeColor;
    if (!_showLyrics) {
      final isVinyl = widget.playerLayoutStyle == 'vinyl';
      final isPoster = widget.playerLayoutStyle == 'poster';
      final isMinimal = widget.playerLayoutStyle == 'minimal';

      final double radius = isVinyl ? 200 : (isPoster ? 28 : 22);
      final double maxW = isMinimal ? 250 : (isPoster ? 360 : 320);

      return GestureDetector(
        onHorizontalDragEnd: (details) {
          final v = details.primaryVelocity ?? 0;
          if (v < -250) {
            widget.onNext();
          } else if (v > 250) {
            widget.onPrev();
          }
        },
        child: AnimatedScale(
          scale: widget.isPlaying ? 1.0 : 0.91,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxW),
            child: AspectRatio(
              aspectRatio: 1,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(radius),
                  border: isVinyl
                      ? Border.all(color: Colors.white24, width: 6)
                      : null,
                  boxShadow: [
                    BoxShadow(
                      color: widget.isPlaying
                          ? _albumColor.withOpacity(0.5)
                          : Colors.black.withOpacity(0.6),
                      blurRadius: widget.isPlaying ? 36 : 20,
                      offset: const Offset(0, 14),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(radius),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.network(
                        widget.song.thumbnail,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                          color: const Color(0xFF282828),
                          child: Icon(Icons.music_note, size: 90, color: primary),
                        ),
                      ),
                      if (isVinyl)
                        Center(
                          child: Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.black87,
                              border: Border.all(color: Colors.white30, width: 3),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final activeIdx = _activeLyricIndex();
    return Container(
      width: double.infinity,
      height: 320,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.42),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _lyrics?.hasSynced == true ? 'SYNCED LYRICS' : 'LYRICS',
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                  color: Colors.white54,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_lyrics?.hasSynced == true) ...[
                    InkWell(
                      onTap: () => setState(() => _lyricsOffsetMs -= 500),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          '-0.5s',
                          style: TextStyle(fontSize: 11, color: Colors.white70),
                        ),
                      ),
                    ),
                    Text(
                      '${(_lyricsOffsetMs / 1000).toStringAsFixed(1)}s',
                      style: TextStyle(
                        fontSize: 10,
                        color: primary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    InkWell(
                      onTap: () => setState(() => _lyricsOffsetMs += 500),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          '+0.5s',
                          style: TextStyle(fontSize: 11, color: Colors.white70),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  InkWell(
                    onTap: () => setState(() => _centerLyrics = !_centerLyrics),
                    child: Icon(
                      _centerLyrics
                          ? Icons.format_align_center
                          : Icons.format_align_left,
                      size: 15,
                      color: Colors.white60,
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: () => setState(() {
                      _lyricsScale = _lyricsScale >= 1.2 ? 0.9 : _lyricsScale + 0.15;
                    }),
                    child: const Icon(
                      Icons.text_fields_rounded,
                      size: 15,
                      color: Colors.white60,
                    ),
                  ),
                  if (_lyrics?.hasAny == true) ...[
                    const SizedBox(width: 8),
                    InkWell(
                      onTap: _copyLyrics,
                      child: const Icon(
                        Icons.copy,
                        size: 14,
                        color: Colors.white60,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _loadingLyrics
                ? Center(child: CircularProgressIndicator(color: primary))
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
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 7),
                                  child: AnimatedDefaultTextStyle(
                                    duration: const Duration(milliseconds: 220),
                                    textAlign: _centerLyrics
                                        ? TextAlign.center
                                        : TextAlign.left,
                                    style: TextStyle(
                                      fontSize:
                                          (isCurrent ? 20 : 15) * _lyricsScale,
                                      fontWeight: isCurrent
                                          ? FontWeight.w900
                                          : FontWeight.w500,
                                      color: isCurrent
                                          ? Colors.white
                                          : Colors.white38,
                                    ),
                                    child: Text(line.text),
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
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = widget.accentThemeColor;
    final maxSec =
        widget.duration.inSeconds > 0 ? widget.duration.inSeconds.toDouble() : 1.0;
    final curSec = widget.position.inSeconds.toDouble().clamp(0.0, maxSec);
    final isTransparent = widget.playerBgStyle == 'transparent';

    return Scaffold(
      body: GestureDetector(
        onVerticalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) > 400) {
            widget.onClose();
          }
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (isTransparent && widget.song.thumbnail.isNotEmpty) ...[
              Image.network(
                widget.song.thumbnail,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
              BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 42, sigmaY: 42),
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        _albumColor.withOpacity(0.45),
                        Colors.black.withOpacity(0.68),
                        Colors.black.withOpacity(0.88),
                      ],
                    ),
                  ),
                ),
              ),
            ] else
              AnimatedContainer(
                duration: const Duration(milliseconds: 500),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: _backgroundGradientColors(),
                  ),
                ),
              ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        IconButton.filledTonal(
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.white12,
                          ),
                          icon: const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 28,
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
                                width: 165,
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
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: widget.crossfadeSeconds > 0
                                  ? primary.withOpacity(0.22)
                                  : Colors.white12,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: widget.crossfadeSeconds > 0
                                    ? primary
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
                                      ? primary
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
                                        ? primary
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
                                  fontSize: 22,
                                  fontWeight: FontWeight.w900,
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
                          Padding(
                            padding: const EdgeInsets.all(10),
                            child: SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: primary,
                              ),
                            ),
                          )
                        else
                          IconButton(
                            icon: Icon(
                              widget.isDownloaded
                                  ? Icons.download_done_rounded
                                  : Icons.download_for_offline_outlined,
                              color: widget.isDownloaded ? primary : Colors.white70,
                              size: 25,
                            ),
                            onPressed: widget.onDownload,
                          ),
                        IconButton(
                          icon: const Icon(
                            Icons.info_outline_rounded,
                            color: Colors.white70,
                            size: 24,
                          ),
                          tooltip: 'Media Info',
                          onPressed: widget.onShowMediaInfo,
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
                            color: widget.isLiked ? primary : Colors.white70,
                            size: 26,
                          ),
                          onPressed: widget.onToggleLike,
                        ),
                      ],
                    ),

                    const SizedBox(height: 12),

                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 4.5,
                        thumbShape:
                            const RoundSliderThumbShape(enabledThumbRadius: 7),
                        overlayShape:
                            const RoundSliderOverlayShape(overlayRadius: 14),
                      ),
                      child: Slider(
                        activeColor: primary,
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

                    // Material 3 Expressive Morphing Play/Pause + Controls
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        IconButton(
                          icon: Icon(
                            Icons.shuffle_rounded,
                            color: widget.shuffle ? primary : Colors.white54,
                            size: 24,
                          ),
                          onPressed: widget.onToggleShuffle,
                        ),
                        IconButton.filledTonal(
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.white12,
                            fixedSize: const Size(52, 52),
                          ),
                          icon: const Icon(
                            Icons.skip_previous_rounded,
                            color: Colors.white,
                            size: 32,
                          ),
                          onPressed: widget.onPrev,
                        ),
                        GestureDetector(
                          onTap: widget.onTogglePlay,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            width: widget.isPlaying ? 76 : 68,
                            height: 68,
                            decoration: BoxDecoration(
                              color: primary,
                              borderRadius: BorderRadius.circular(
                                widget.isPlaying ? 22 : 34,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: primary.withOpacity(0.4),
                                  blurRadius: 16,
                                  offset: const Offset(0, 6),
                                ),
                              ],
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
                                    size: 40,
                                  ),
                          ),
                        ),
                        IconButton.filledTonal(
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.white12,
                            fixedSize: const Size(52, 52),
                          ),
                          icon: const Icon(
                            Icons.skip_next_rounded,
                            color: Colors.white,
                            size: 32,
                          ),
                          onPressed: widget.onNext,
                        ),
                        IconButton(
                          icon: Icon(
                            Icons.repeat_rounded,
                            color: widget.repeat ? primary : Colors.white54,
                            size: 24,
                          ),
                          onPressed: widget.onToggleRepeat,
                        ),
                      ],
                    ),

                    const SizedBox(height: 12),

                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white10,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          TextButton.icon(
                            onPressed: () =>
                                setState(() => _showLyrics = !_showLyrics),
                            icon: Icon(
                              Icons.lyrics_outlined,
                              size: 17,
                              color: _showLyrics ? primary : Colors.white70,
                            ),
                            label: Text(
                              _showLyrics ? 'Cover' : 'Lyrics',
                              style: TextStyle(
                                fontSize: 11,
                                color: _showLyrics ? primary : Colors.white70,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: widget.onOpenSoundSettings,
                            icon: Icon(
                              Icons.tune_rounded,
                              size: 17,
                              color: widget.playbackSpeed != 1.0
                                  ? primary
                                  : Colors.white70,
                            ),
                            label: Text(
                              widget.playbackSpeed != 1.0
                                  ? '${widget.playbackSpeed}x'
                                  : 'Style & EQ',
                              style: TextStyle(
                                fontSize: 11,
                                color: widget.playbackSpeed != 1.0
                                    ? primary
                                    : Colors.white70,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: widget.onOpenSleepTimer,
                            icon: Icon(
                              Icons.bedtime_outlined,
                              size: 17,
                              color: widget.sleepTimerMinutesLeft != null
                                  ? primary
                                  : Colors.white70,
                            ),
                            label: Text(
                              widget.sleepTimerMinutesLeft != null
                                  ? '${widget.sleepTimerMinutesLeft}m'
                                  : 'Timer',
                              style: TextStyle(
                                fontSize: 11,
                                color: widget.sleepTimerMinutesLeft != null
                                    ? primary
                                    : Colors.white70,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: widget.onOpenQueue,
                            icon: const Icon(
                              Icons.queue_music_rounded,
                              size: 17,
                              color: Colors.white70,
                            ),
                            label: const Text(
                              'Queue',
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.white70,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
