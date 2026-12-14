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
import 'package:beatbox/screens/together_page.dart';
import 'package:beatbox/services/data_manager.dart';
import 'package:beatbox/services/settings_manager.dart';
import 'package:beatbox/services/together/together_models.dart';
import 'package:beatbox/services/together/together_service.dart';
import 'package:beatbox/utilities/flutter_bottom_sheet.dart';
import 'package:beatbox/widgets/flip_card.dart';
import 'package:beatbox/widgets/frosted_glass.dart';
import 'package:beatbox/widgets/now_playing/bottom_actions_row.dart';
import 'package:beatbox/widgets/now_playing/now_playing_artwork.dart';
import 'package:beatbox/widgets/now_playing/now_playing_controls.dart';
import 'package:beatbox/widgets/player/ambient_lights.dart';
import 'package:beatbox/widgets/queue_list_view.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';

class NowPlayingPage extends StatefulWidget {
  const NowPlayingPage({super.key});

  @override
  State<NowPlayingPage> createState() => _NowPlayingPageState();
}

class _NowPlayingPageState extends State<NowPlayingPage> {
  final _lyricsController = FlipCardController();

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isLargeScreen = size.width > 800 && size.height > 600;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final screenWidth = size.width;
    final baseIconSize = (screenWidth < 360
            ? 36
            : screenWidth < 400
            ? 40
            : 44)
        .toDouble();
    final miniIconSize = (screenWidth < 360 ? 18 : 22).toDouble();

    return Scaffold(
      backgroundColor: colorScheme.surface,
      body: StreamBuilder<MediaItem?>(
        stream: audioHandler.mediaItem,
        builder: (context, snapshot) {
          if (snapshot.data == null || !snapshot.hasData) {
            return const SafeArea(
              child: Center(child: CircularProgressIndicator()),
            );
          }
          final metadata = snapshot.data!;
          return Stack(
            fit: StackFit.expand,
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: playerAnimationsEnabled,
                builder: (context, animate, _) {
                  return StreamBuilder<PlaybackState>(
                    stream: audioHandler.playbackStateStream,
                    initialData: audioHandler.playbackState.valueOrNull,
                    builder: (context, playbackSnap) {
                      final isPlaying = playbackSnap.data?.playing ?? false;
                      return AmbientLightsBackdrop(
                        metadata: metadata,
                        isPlaying: isPlaying,
                        animate: animate,
                      );
                    },
                  );
                },
              ),
              SafeArea(
                child: Column(
                  children: [
                    _buildAppBar(context, colorScheme),
                    Expanded(
                      child: isLargeScreen
                          ? _DesktopLayout(
                              metadata: metadata,
                              size: size,
                              adjustedIconSize: baseIconSize,
                              adjustedMiniIconSize: miniIconSize,
                              lyricsController: _lyricsController,
                            )
                          : _MobileLayout(
                              metadata: metadata,
                              size: size,
                              adjustedIconSize: baseIconSize,
                              adjustedMiniIconSize: miniIconSize,
                              isLargeScreen: isLargeScreen,
                              lyricsController: _lyricsController,
                            ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _openPlayerDesignPicker(BuildContext context) {
    final l10n = context.l10n!;
    final colorScheme = Theme.of(context).colorScheme;
    final options = [
      (
        style: PlayerDesignStyle.modern,
        label: l10n.playerDesignModern,
        icon: FluentIcons.sparkle_24_regular,
      ),
      (
        style: PlayerDesignStyle.vinyl,
        label: l10n.playerDesignVinyl,
        icon: FluentIcons.cd_16_regular,
      ),
      (
        style: PlayerDesignStyle.cassette,
        label: l10n.playerDesignCassette,
        icon: FluentIcons.tape_24_regular,
      ),
      (
        style: PlayerDesignStyle.halo,
        label: l10n.playerDesignHalo,
        icon: FluentIcons.radio_button_24_regular,
      ),
      (
        style: PlayerDesignStyle.polaroid,
        label: l10n.playerDesignPolaroid,
        icon: FluentIcons.image_24_regular,
      ),
    ];

    showCustomBottomSheet(
      context,
      ValueListenableBuilder<PlayerDesignStyle>(
        valueListenable: playerDesignStyle,
        builder: (context, activeStyle, _) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
                child: Text(
                  l10n.playerDesign,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              for (final option in options)
                ListTile(
                  leading: Icon(
                    option.icon,
                    color: activeStyle == option.style
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                  ),
                  title: Text(
                    option.label,
                    style: TextStyle(
                      fontWeight: activeStyle == option.style
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
                  trailing: activeStyle == option.style
                      ? Icon(
                          FluentIcons.checkmark_24_filled,
                          color: colorScheme.primary,
                        )
                      : null,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  onTap: () {
                    playerDesignStyle.value = option.style;
                    unawaited(
                      addOrUpdateData<String>(
                        'settings',
                        'playerDesignStyle',
                        option.style.name,
                      ),
                    );
                    Navigator.pop(context);
                  },
                ),
            ],
          );
        },
      ),
    );
  }

  void _openTogetherPage(BuildContext context) {
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const TogetherPage()),
      ),
    );
  }

  Widget _buildAppBar(BuildContext context, ColorScheme colorScheme) {
    final l10n = context.l10n!;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Row(
        children: [
          FrostedPress(
            onTap: () => Navigator.pop(context),
            child: FrostedSurface(
              borderRadius: 14,
              blurSigma: 18,
              padding: const EdgeInsets.all(10),
              child: Icon(
                FluentIcons.chevron_down_24_regular,
                size: 24,
                color: colorScheme.onSurface,
              ),
            ),
          ),
          Expanded(
            child: ValueListenableBuilder<TogetherRoom?>(
              valueListenable: TogetherService.instance.room,
              builder: (context, room, _) {
                if (room == null) return const SizedBox.shrink();
                final label = room.hosting
                    ? l10n.togetherPlayerRoomPillHost(room.members.length)
                    : room.holding
                    ? l10n.togetherPlayerPausedPill(
                        room.hostName ?? l10n.host,
                      )
                    : room.phase == TogetherPhase.live
                    ? l10n.togetherPlayerRoomPillGuest(
                        room.hostName ?? l10n.host,
                        room.members.length,
                      )
                    : l10n.listenTogether;
                return Center(
                  child: FrostedPress(
                    onTap: () => _openTogetherPage(context),
                    child: FrostedSurface(
                      borderRadius: 20,
                      blurSigma: 18,
                      tint: colorScheme.primaryContainer.withValues(
                        alpha: 0.72,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            FluentIcons.channel_share_24_regular,
                            size: 16,
                            color: colorScheme.onPrimaryContainer,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colorScheme.onPrimaryContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          FrostedPress(
            onTap: () => _openPlayerDesignPicker(context),
            child: Tooltip(
              message: l10n.playerDesign,
              child: FrostedSurface(
                borderRadius: 14,
                blurSigma: 18,
                padding: const EdgeInsets.all(10),
                child: Icon(
                  FluentIcons.design_ideas_24_regular,
                  size: 21,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          if (!offlineMode.value) ...[
            const SizedBox(width: 8),
            ValueListenableBuilder<TogetherRoom?>(
              valueListenable: TogetherService.instance.room,
              builder: (context, room, _) {
                final inRoom = room != null;
                return FrostedPress(
                  onTap: () => _openTogetherPage(context),
                  child: Tooltip(
                    message: l10n.listenTogether,
                    child: FrostedSurface(
                      borderRadius: 14,
                      blurSigma: 18,
                      tint: inRoom
                          ? colorScheme.primary.withValues(alpha: 0.24)
                          : null,
                      padding: const EdgeInsets.all(10),
                      child: Icon(
                        FluentIcons.channel_share_24_regular,
                        size: 21,
                        color: inRoom
                            ? colorScheme.primary
                            : colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _DesktopLayout extends StatelessWidget {
  const _DesktopLayout({
    required this.metadata,
    required this.size,
    required this.adjustedIconSize,
    required this.adjustedMiniIconSize,
    required this.lyricsController,
  });
  final MediaItem metadata;
  final Size size;
  final double adjustedIconSize;
  final double adjustedMiniIconSize;
  final FlipCardController lyricsController;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              children: [
                const SizedBox(height: 16),
                Expanded(
                  flex: 5,
                  child: Center(
                    child: NowPlayingArtwork(
                      size: size,
                      metadata: metadata,
                      lyricsController: lyricsController,
                    ),
                  ),
                ),
                if (!(metadata.extras?['isLive'] ?? false))
                  Expanded(
                    flex: 4,
                    child: NowPlayingControls(
                      size: size,
                      audioId: metadata.extras?['ytid'],
                      adjustedIconSize: adjustedIconSize,
                      adjustedMiniIconSize: adjustedMiniIconSize,
                      metadata: metadata,
                    ),
                  ),
                BottomActionsRow(
                  metadata: metadata,
                  iconSize: adjustedMiniIconSize,
                  isLargeScreen: true,
                  lyricsController: lyricsController,
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
        const Expanded(child: QueueWidget()),
      ],
    );
  }
}

class _MobileLayout extends StatelessWidget {
  const _MobileLayout({
    required this.metadata,
    required this.size,
    required this.adjustedIconSize,
    required this.adjustedMiniIconSize,
    required this.isLargeScreen,
    required this.lyricsController,
  });
  final MediaItem metadata;
  final Size size;
  final double adjustedIconSize;
  final double adjustedMiniIconSize;
  final bool isLargeScreen;
  final FlipCardController lyricsController;

  @override
  Widget build(BuildContext context) {
    final isLandscape = size.width > size.height;

    if (isLandscape) {
      return _buildLandscapeLayout(context);
    }
    return _buildPortraitLayout(context);
  }

  Widget _buildPortraitLayout(BuildContext context) {
    final isLive = metadata.extras?['isLive'] ?? false;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        children: [
          const SizedBox(height: 8),
          Expanded(
            flex: 5,
            child: Center(
              child: NowPlayingArtwork(
                size: size,
                metadata: metadata,
                lyricsController: lyricsController,
              ),
            ),
          ),
          if (!isLive)
            Expanded(
              flex: 4,
              child: NowPlayingControls(
                size: size,
                audioId: metadata.extras?['ytid'],
                adjustedIconSize: adjustedIconSize,
                adjustedMiniIconSize: adjustedMiniIconSize,
                metadata: metadata,
              ),
            ),
          BottomActionsRow(
            metadata: metadata,
            iconSize: adjustedMiniIconSize,
            isLargeScreen: isLargeScreen,
            lyricsController: lyricsController,
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  Widget _buildLandscapeLayout(BuildContext context) {
    final isLive = metadata.extras?['isLive'] ?? false;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Center(
              child: NowPlayingArtwork(
                size: size,
                metadata: metadata,
                lyricsController: lyricsController,
              ),
            ),
          ),
          const SizedBox(width: 24),
          Expanded(
            flex: 5,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (!isLive)
                  Expanded(
                    child: NowPlayingControls(
                      size: size,
                      audioId: metadata.extras?['ytid'],
                      adjustedIconSize: adjustedIconSize,
                      adjustedMiniIconSize: adjustedMiniIconSize,
                      metadata: metadata,
                    ),
                  ),
                BottomActionsRow(
                  metadata: metadata,
                  iconSize: adjustedMiniIconSize,
                  isLargeScreen: isLargeScreen,
                  lyricsController: lyricsController,
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
