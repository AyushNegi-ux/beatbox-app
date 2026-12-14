/*
 *     Copyright (C) 2026 Valeri Gokadze
 *
 *     Musify is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     Musify is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 *
 *
 *     For more information about Musify, including how to contribute,
 *     please visit: https://github.com/AyushNegi-ux/beatbox-app
 */

import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:beatbox/extensions/l10n.dart';
import 'package:beatbox/main.dart';
import 'package:beatbox/services/common_services.dart';
import 'package:beatbox/services/lyrics/lyrics_models.dart';
import 'package:beatbox/services/settings_manager.dart';
import 'package:beatbox/utilities/async_loader.dart';
import 'package:beatbox/widgets/flip_card.dart';
import 'package:beatbox/widgets/frosted_glass.dart';
import 'package:beatbox/widgets/now_playing/lyrics_picker_sheet.dart';
import 'package:beatbox/widgets/now_playing/synced_lyrics_view.dart';
import 'package:beatbox/widgets/player/player_designs.dart';
import 'package:beatbox/widgets/song_artwork.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';

class NowPlayingArtwork extends StatelessWidget {
  const NowPlayingArtwork({
    super.key,
    required this.size,
    required this.metadata,
    required this.lyricsController,
  });
  final Size size;
  final MediaItem metadata;
  final FlipCardController lyricsController;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final screenWidth = size.width;
    final screenHeight = size.height;
    final isLandscape = screenWidth > screenHeight;
    final isDesktop = screenWidth > 800;
    final imageSize = isDesktop
        ? screenHeight * 0.38
        : isLandscape
        ? screenHeight * 0.45
        : screenWidth < 360
        ? screenWidth * 0.75
        : screenWidth < 600
        ? screenWidth * 0.80
        : screenWidth * 0.65;

    const borderRadius = 24.0;
    final mediaKey = metadata.extras?['ytid']?.toString() ?? metadata.id;

    return ValueListenableBuilder<PlayerDesignStyle>(
      valueListenable: playerDesignStyle,
      builder: (context, design, _) {
        return ValueListenableBuilder<bool>(
          valueListenable: playerAnimationsEnabled,
          builder: (context, animate, _) {
            return StreamBuilder<PlaybackState>(
              stream: audioHandler.playbackStateStream,
              initialData: audioHandler.playbackState.valueOrNull,
              builder: (context, playbackSnapshot) {
                final isPlaying = playbackSnapshot.data?.playing ?? false;
                final queueIndex = playbackSnapshot.data?.queueIndex ?? 0;

                final coverWidget = switch (design) {
                  PlayerDesignStyle.modern => DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(borderRadius),
                      boxShadow: [
                        BoxShadow(
                          color: colorScheme.shadow.withValues(alpha: 0.20),
                          blurRadius: 28,
                          offset: const Offset(0, 10),
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                    child: Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(borderRadius),
                          child: LivingArtMotion(
                            isPlaying: isPlaying,
                            enabled: animate,
                            child: SongArtworkWidget(
                              metadata: metadata,
                              size: imageSize,
                              errorWidgetIconSize: size.width / 8,
                              borderRadius: borderRadius,
                            ),
                          ),
                        ),
                        Positioned(
                          right: 10,
                          bottom: 10,
                          child: _AudioQualityBadge(metadata: metadata),
                        ),
                      ],
                    ),
                  ),
                  PlayerDesignStyle.vinyl => Stack(
                    alignment: Alignment.center,
                    children: [
                      VinylArtworkView(
                        metadata: metadata,
                        size: imageSize,
                        isPlaying: isPlaying,
                        animate: animate,
                      ),
                      Positioned(
                        right: 10,
                        bottom: 10,
                        child: _AudioQualityBadge(metadata: metadata),
                      ),
                    ],
                  ),
                  PlayerDesignStyle.cassette => CassetteArtworkView(
                    metadata: metadata,
                    width: imageSize * 1.05,
                    isPlaying: isPlaying,
                    animate: animate,
                  ),
                  PlayerDesignStyle.halo => Stack(
                    alignment: Alignment.center,
                    children: [
                      HaloArtworkView(
                        metadata: metadata,
                        size: imageSize,
                        isPlaying: isPlaying,
                        animate: animate,
                      ),
                      Positioned(
                        right: 10,
                        bottom: 10,
                        child: _AudioQualityBadge(metadata: metadata),
                      ),
                    ],
                  ),
                  PlayerDesignStyle.polaroid => PolaroidArtworkView(
                    metadata: metadata,
                    size: imageSize,
                    isPlaying: isPlaying,
                    animate: animate,
                  ),
                };

                return FlipCard(
                  rotateSide: RotateSide.right,
                  onTapFlipping:
                      !offlineMode.value &&
                      !(metadata.extras?['isLive'] ?? false),
                  controller: lyricsController,
                  frontWidget: CoverSwapTransition(
                    mediaKey: '${mediaKey}_${design.name}',
                    queueIndex: queueIndex,
                    animate: animate,
                    child: coverWidget,
                  ),
                  backWidget: SizedBox(
                    width: imageSize,
                    height: imageSize,
                    child: FrostedSurface(
                      borderRadius: borderRadius,
                      blurSigma: 26,
                      tint: colorScheme.secondaryContainer.withValues(
                        alpha: colorScheme.brightness == Brightness.dark
                            ? 0.56
                            : 0.74,
                      ),
                      child: _LyricsView(metadata: metadata),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}

/// Fetches and caches lyrics lazily per song.
class _LyricsView extends StatefulWidget {
  const _LyricsView({required this.metadata});
  final MediaItem metadata;

  @override
  State<_LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<_LyricsView> {
  String? _resolvedKey;
  late Future<Lyrics?> _lyricsFuture;

  String? get _ytid => widget.metadata.extras?['ytid']?.toString();

  @override
  void initState() {
    super.initState();
    lyricsSelectionRevision.addListener(_onSelectionChanged);
    _resolveIfNeeded();
  }

  @override
  void didUpdateWidget(_LyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _resolveIfNeeded();
  }

  @override
  void dispose() {
    lyricsSelectionRevision.removeListener(_onSelectionChanged);
    super.dispose();
  }

  void _onSelectionChanged() {
    if (!mounted) return;
    setState(() {
      _resolveIfNeeded(forceRefresh: true);
    });
  }

  void _resolveIfNeeded({bool forceRefresh = false}) {
    final key = '${_ytid ?? ''}|${widget.metadata.artist} - ${widget.metadata.title}';
    if (!forceRefresh && key == _resolvedKey) return;
    _resolvedKey = key;
    _lyricsFuture = getSongLyricsResult(
      widget.metadata.artist,
      widget.metadata.title,
      duration: widget.metadata.duration,
      album: widget.metadata.album,
      ytid: _ytid,
      forceRefresh: forceRefresh,
    );
  }

  Widget _buildHeader(BuildContext context, Lyrics lyrics) {
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = context.l10n!;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: colorScheme.onSecondaryContainer.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                lyrics.isSynced
                    ? '${lyrics.source} • ${l10n.lyricsSyncedBadge}'
                    : '${lyrics.source} • ${l10n.lyricsPlainBadge}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSecondaryContainer.withValues(
                    alpha: 0.8,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          TextButton.icon(
            onPressed: () =>
                showLyricsPickerSheet(context, metadata: widget.metadata),
            style: TextButton.styleFrom(
              foregroundColor: colorScheme.onSecondaryContainer,
              backgroundColor: colorScheme.onSecondaryContainer.withValues(
                alpha: 0.12,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(FluentIcons.arrow_sync_24_regular, size: 15),
            label: Text(
              l10n.switchLyrics,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = context.l10n!;

    Widget unavailable() => Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              FluentIcons.text_quote_24_regular,
              size: 48,
              color: colorScheme.onSecondaryContainer.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 16),
            Text(
              l10n.lyricsNotAvailable,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w500,
                color: colorScheme.onSecondaryContainer,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.tonalIcon(
              onPressed: () =>
                  showLyricsPickerSheet(context, metadata: widget.metadata),
              icon: const Icon(FluentIcons.search_24_regular, size: 18),
              label: Text(l10n.searchLyrics),
            ),
          ],
        ),
      ),
    );

    return AsyncLoader<Lyrics?>(
      future: _lyricsFuture,
      emptyWidget: unavailable(),
      errorBuilder: (ctx, error, stack) => unavailable(),
      builder: (context, lyrics) {
        if (lyrics == null || lyrics.isEmpty) return unavailable();

        // Re-evaluated when the setting changes, so toggling it takes effect
        // without reloading the lyrics.
        return ValueListenableBuilder<bool>(
          valueListenable: syncedLyricsEnabled,
          builder: (context, syncedEnabled, _) {
            return Column(
              children: [
                _buildHeader(context, lyrics),
                Expanded(
                  child: (lyrics.isSynced && syncedEnabled)
                      ? SyncedLyricsView(lyrics: lyrics)
                      : SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                          physics: const BouncingScrollPhysics(),
                          child: Text(
                            formatPlainLyrics(lyrics),
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w500,
                              color: colorScheme.onSecondaryContainer,
                              height: 1.6,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

typedef _AudioQualityInfo = ({int bitrateKbps, String codec});

String _normalizeCodec(String codec) => switch (codec) {
  final c when c.startsWith('opus') => 'Opus',
  final c when c.startsWith('mp4a') => 'AAC',
  final c => c,
};

/// Resolves a song's stored or playback audio quality, or null if unavailable.
Future<_AudioQualityInfo?> _resolveAudioQuality(String ytid) async {
  final offlineSong = getOfflineSongByYtid(ytid);
  final offlineBitrate = offlineSong['audioBitrateKbps'] as int?;
  final offlineCodec = offlineSong['audioCodec'] as String?;
  if (offlineBitrate != null && offlineCodec != null) {
    return (bitrateKbps: offlineBitrate, codec: _normalizeCodec(offlineCodec));
  }
  if (offlineSong.isNotEmpty || offlineMode.value) return null;

  // Free for a song that is playing: the stream it picked is already resolved
  // and cached, so this reads it back instead of asking YouTube again.
  final stream = await fetchBestAudioStream(ytid);
  if (stream == null) return null;

  return (
    bitrateKbps: stream.bitrate.kiloBitsPerSecond.round(),
    codec: _normalizeCodec(stream.audioCodec),
  );
}

/// Shows the current song's resolved audio bitrate and codec.
class _AudioQualityBadge extends StatefulWidget {
  const _AudioQualityBadge({required this.metadata});
  final MediaItem metadata;

  @override
  State<_AudioQualityBadge> createState() => _AudioQualityBadgeState();
}

class _AudioQualityBadgeState extends State<_AudioQualityBadge> {
  String? _resolvedYtid;
  Future<_AudioQualityInfo?>? _infoFuture;

  @override
  void initState() {
    super.initState();
    _resolveIfNeeded();
  }

  @override
  void didUpdateWidget(_AudioQualityBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    _resolveIfNeeded();
  }

  void _resolveIfNeeded() {
    final ytid = widget.metadata.extras?['ytid']?.toString();
    if (ytid == _resolvedYtid) return;
    _resolvedYtid = ytid;

    final shouldResolve =
        showAudioQualityBadge.value && ytid != null && ytid.isNotEmpty;
    _infoFuture = shouldResolve ? _resolveAudioQuality(ytid) : null;
  }

  @override
  Widget build(BuildContext context) {
    final infoFuture = _infoFuture;
    if (infoFuture == null) return const SizedBox.shrink();

    return FutureBuilder<_AudioQualityInfo?>(
      future: infoFuture,
      builder: (context, snapshot) {
        final info = snapshot.data;
        if (info == null) return const SizedBox.shrink();

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            '${info.bitrateKbps} kbps • ${info.codec}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
      },
    );
  }
}
