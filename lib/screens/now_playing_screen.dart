import 'package:flutter/material.dart';
import '../services/jiosaavn_service.dart';

class NowPlayingScreen extends StatelessWidget {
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
  });

  String _formatDuration(Duration d) {
    final mins = d.inMinutes.remainder(60).toString().padLeft(1, '0');
    final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final maxSec =
        duration.inSeconds > 0 ? duration.inSeconds.toDouble() : 1.0;
    final curSec = position.inSeconds.toDouble().clamp(0.0, maxSec);

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFF1F3B2C),
              Color(0xFF121212),
              Color(0xFF0A0A0A),
            ],
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
            child: Column(
              children: [
                // Top Bar with Downward Arrow + Crossfade Pill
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
                      onPressed: onClose,
                    ),
                    Column(
                      children: [
                        const Text(
                          'NOW PLAYING',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.5,
                            color: Colors.white60,
                          ),
                        ),
                        if (song.album.isNotEmpty)
                          SizedBox(
                            width: 180,
                            child: Text(
                              song.album,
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
                      onTap: onOpenCrossfadeSettings,
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: crossfadeSeconds > 0
                              ? const Color(0xFF1DB954).withOpacity(0.2)
                              : Colors.white10,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: crossfadeSeconds > 0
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
                              color: crossfadeSeconds > 0
                                  ? const Color(0xFF1DB954)
                                  : Colors.white70,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              crossfadeSeconds > 0
                                  ? '${crossfadeSeconds}s'
                                  : 'Off',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: crossfadeSeconds > 0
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

                // Large Album Artwork
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 340),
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
                          song.thumbnail,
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
                ),

                const Spacer(),

                // Song Title, Artist, Like & Download Actions
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (isDownloading)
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
                          isDownloaded
                              ? Icons.download_done_rounded
                              : Icons.download_for_offline_outlined,
                          color: isDownloaded
                              ? const Color(0xFF1DB954)
                              : Colors.white70,
                          size: 26,
                        ),
                        onPressed: onDownload,
                      ),
                    IconButton(
                      icon: Icon(
                        isLiked ? Icons.favorite : Icons.favorite_border,
                        color: isLiked ? const Color(0xFF1DB954) : Colors.white70,
                        size: 28,
                      ),
                      onPressed: onToggleLike,
                    ),
                  ],
                ),

                const SizedBox(height: 16),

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
                    onChanged: (val) => onSeek(Duration(seconds: val.toInt())),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _formatDuration(position),
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.white60,
                        ),
                      ),
                      Text(
                        _formatDuration(duration),
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.white60,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // Main Playback Controls: Shuffle, Back, Pause/Play, Next, Repeat
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      icon: Icon(
                        Icons.shuffle_rounded,
                        color: shuffle
                            ? const Color(0xFF1DB954)
                            : Colors.white54,
                        size: 24,
                      ),
                      onPressed: onToggleShuffle,
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.skip_previous_rounded,
                        color: Colors.white,
                        size: 40,
                      ),
                      onPressed: onPrev,
                    ),
                    GestureDetector(
                      onTap: onTogglePlay,
                      child: Container(
                        width: 68,
                        height: 68,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white,
                        ),
                        child: isLoadingAudio
                            ? const Padding(
                                padding: EdgeInsets.all(20),
                                child: CircularProgressIndicator(
                                  strokeWidth: 3,
                                  color: Colors.black,
                                ),
                              )
                            : Icon(
                                isPlaying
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
                      onPressed: onNext,
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.repeat_rounded,
                        color: repeat
                            ? const Color(0xFF1DB954)
                            : Colors.white54,
                        size: 24,
                      ),
                      onPressed: onToggleRepeat,
                    ),
                  ],
                ),

                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
