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
  final VoidCallback onTapArtist;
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
    required this.onTapArtist,
    this.onAlbumColorExtracted,
  });

  @override
  State<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends State<NowPlayingScreen> {
  Color _albumColor = const Color(0xFF1F3B2C);
  bool _showLyrics = false;
  bool _loadingLyrics = false;
  List<LyricsResult> _lyricsOptions = [];
  int _selectedLyricsIndex = 0;
  String? _loadedSongId;
  int _lastScrolledLine = -1;
  int _lyricsOffsetMs = 0;
  bool _centerLyrics = true;
  double _lyricsScale = 1.0;
  final ScrollController _lyricsScrollController = ScrollController();

  LyricsResult? get _lyrics => (_lyricsOptions.isNotEmpty &&
          _selectedLyricsIndex >= 0 &&
          _selectedLyricsIndex < _lyricsOptions.length)
      ? _lyricsOptions[_selectedLyricsIndex]
      : null;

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

  Future<void> _loadSongExtras({String? customLyricsQuery}) async {
    final currentId = widget.song.id;
    _loadedSongId = currentId;

    if (customLyricsQuery == null && widget.song.thumbnail.isNotEmpty) {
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
        _lyricsOptions = [];
        _selectedLyricsIndex = 0;
      });
    }
    final results = await LyricsService.fetchAllLyrics(
      songId: widget.song.id,
      title: widget.song.title,
      artist: widget.song.artist,
      customQuery: customLyricsQuery,
    );
    if (mounted && _loadedSongId == currentId) {
      setState(() {
        _lyricsOptions = results;
        _selectedLyricsIndex = 0;
        _loadingLyrics = false;
      });
    }
  }

  void _showCustomLyricsSearch() {
    final controller = TextEditingController(text: widget.song.title);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text('Search Lyrics Manually'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Enter song name...'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: widget.accentThemeColor,
              foregroundColor: Colors.black,
            ),
            onPressed: () {
              final q = controller.text.trim();
              Navigator.pop(ctx);
              if (q.isNotEmpty) {
                _loadSongExtras(customLyricsQuery: q);
              }
            },
            child: const Text('Search'),
          ),
        ],
      ),
    );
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
      final double maxW = isMinimal ? 245 : (isPoster ? 345 : 315);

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
          scale: widget.isPlaying ? 1.0 : 0.90,
          duration: const Duration(milliseconds: 350),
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
                      : Border.all(color: Colors.white10, width: 1),
                  boxShadow: [
                    BoxShadow(
                      color: widget.isPlaying
                          ? _albumColor.withOpacity(0.55)
                          : Colors.black.withOpacity(0.6),
                      blurRadius: widget.isPlaying ? 40 : 20,
                      spreadRadius: widget.isPlaying ? 2 : 0,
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
                            width: 48,
                            height: 48,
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
      height: 315,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.45),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Switch between Lyrics Providers / Versions
              Flexible(
                child: InkWell(
                  onTap: _lyricsOptions.length > 1
                      ? () => setState(() {
                            _selectedLyricsIndex =
                                (_selectedLyricsIndex + 1) % _lyricsOptions.length;
                            _lastScrolledLine = -1;
                          })
                      : _showCustomLyricsSearch,
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: primary.withOpacity(0.18),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: primary.withOpacity(0.5)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.swap_horiz_rounded, size: 13, color: primary),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            _lyricsOptions.isEmpty
                                ? 'NO LYRICS'
                                : '${_lyrics?.provider ?? 'LYRICS'} (${_selectedLyricsIndex + 1}/${_lyricsOptions.length})',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  InkWell(
                    onTap: _showCustomLyricsSearch,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4),
                      child: Icon(Icons.search, size: 15, color: Colors.white70),
                    ),
                  ),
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
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text(
                              'No lyrics found for this title.',
                              style: TextStyle(color: Colors.white60, fontSize: 14),
                            ),
                            const SizedBox(height: 10),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: primary,
                                foregroundColor: Colors.black,
                              ),
                              onPressed: _showCustomLyricsSearch,
                              icon: const Icon(Icons.search, size: 16),
                              label: const Text('Search Lyrics Manually'),
                            ),
                          ],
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
          if ((details.primaryVelocity ?? 0) > 360) {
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
                filter: ImageFilter.blur(sigmaX: 46, sigmaY: 46),
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        _albumColor.withOpacity(0.42),
                        Colors.black.withOpacity(0.72),
                        Colors.black.withOpacity(0.92),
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
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 6),
                child: Column(
                  children: [
                    // Drag handle pill
                    Center(
                      child: Container(
                        width: 38,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: Colors.white30,
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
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
                              'PLAYING FROM',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.5,
                                color: Colors.white60,
                              ),
                            ),
                            SizedBox(
                              width: 165,
                              child: Text(
                                widget.song.album.isNotEmpty
                                    ? widget.song.album
                                    : 'BeatBox Radio',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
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
                                  letterSpacing: -0.3,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 3),
                              GestureDetector(
                                onTap: widget.onTapArtist,
                                child: Text(
                                  widget.song.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w500,
                                    color: Colors.white.withOpacity(0.78),
                                  ),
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
                              size: 24,
                            ),
                            onPressed: widget.onDownload,
                          ),
                        IconButton(
                          icon: const Icon(
                            Icons.playlist_add_rounded,
                            color: Colors.white70,
                            size: 25,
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

                    const SizedBox(height: 10),

                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 4.5,
                        thumbShape:
                            const RoundSliderThumbShape(enabledThumbRadius: 6.5),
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
                                  color: primary.withOpacity(0.45),
                                  blurRadius: 18,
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

                    ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.08),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              TextButton.icon(
                                onPressed: () =>
                                    setState(() => _showLyrics = !_showLyrics),
                                icon: Icon(
                                  Icons.lyrics_outlined,
                                  size: 16,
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
                                  size: 16,
                                  color: widget.playbackSpeed != 1.0
                                      ? primary
                                      : Colors.white70,
                                ),
                                label: Text(
                                  widget.playbackSpeed != 1.0
                                      ? '${widget.playbackSpeed}x'
                                      : 'Audio',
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
                                  size: 16,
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
                                  size: 16,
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
                              IconButton(
                                icon: const Icon(
                                  Icons.info_outline_rounded,
                                  size: 18,
                                  color: Colors.white70,
                                ),
                                onPressed: widget.onShowMediaInfo,
                              ),
                            ],
                          ),
                        ),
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
