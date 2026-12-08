/*
 *     Copyright (C) 2026 Valeri Gokadze & PixelPlayer contributors
 *
 *     BeatBox is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     BeatBox is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 */

import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:beatbox/extensions/l10n.dart';
import 'package:beatbox/main.dart' show logger;
import 'package:beatbox/services/common_services.dart';
import 'package:beatbox/services/lyrics/lyrics_models.dart';
import 'package:beatbox/services/lyrics/lyrics_query.dart';
import 'package:beatbox/services/lyrics/pixel_lyrics_service.dart';
import 'package:beatbox/utilities/flutter_toast.dart';
import 'package:beatbox/widgets/spinner.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Opens a PixelPlayer-style candidate switcher and manual search sheet so
/// users can switch between lyrics versions, providers, or languages.
Future<void> showLyricsPickerSheet(
  BuildContext context, {
  required MediaItem metadata,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _LyricsPickerSheet(metadata: metadata),
  );
}

class _LyricsPickerSheet extends StatefulWidget {
  const _LyricsPickerSheet({required this.metadata});

  final MediaItem metadata;

  @override
  State<_LyricsPickerSheet> createState() => _LyricsPickerSheetState();
}

class _LyricsPickerSheetState extends State<_LyricsPickerSheet> {
  late final TextEditingController _titleController;
  late final TextEditingController _artistController;

  List<LyricsSearchCandidate> _candidates = const <LyricsSearchCandidate>[];
  bool _isLoading = true;
  bool _syncedOnly = false;
  int _searchGeneration = 0;

  String? get _ytid => widget.metadata.extras?['ytid']?.toString();
  String get _originalArtist => widget.metadata.artist ?? '';
  String get _originalTitle => widget.metadata.title;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(
      text: cleanTitle(_originalTitle),
    );
    _artistController = TextEditingController(
      text: cleanArtist(_originalArtist),
    );
    unawaited(_runInitialSearch());
  }

  @override
  void dispose() {
    _titleController.dispose();
    _artistController.dispose();
    super.dispose();
  }

  Future<void> _runInitialSearch() async {
    await _performSearch(useInitialTrack: true);
  }

  Future<void> _runManualSearch() async {
    FocusScope.of(context).unfocus();
    await _performSearch(useInitialTrack: false);
  }

  Future<void> _performSearch({required bool useInitialTrack}) async {
    final generation = ++_searchGeneration;
    if (mounted) {
      setState(() => _isLoading = true);
    }

    try {
      final results = useInitialTrack
          ? await pixelLyricsService.searchLyricsCandidates(
              TrackInfo(
                title: _originalTitle,
                artist: _originalArtist,
                album: widget.metadata.album,
                duration: widget.metadata.duration,
              ),
            )
          : await pixelLyricsService.searchLyricsManual(
              title: _titleController.text,
              artist: _artistController.text,
              duration: widget.metadata.duration,
            );

      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _candidates = results;
        _isLoading = false;
      });
    } catch (e, stackTrace) {
      logger.log(
        'Error searching lyrics candidates',
        error: e,
        stackTrace: stackTrace,
      );
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _candidates = const <LyricsSearchCandidate>[];
        _isLoading = false;
      });
    }
  }

  Future<void> _selectCandidate(LyricsSearchCandidate candidate) async {
    await applySelectedLyricsCandidate(
      candidate,
      artist: _originalArtist,
      title: _originalTitle,
      ytid: _ytid,
    );
    if (!mounted) return;
    showToast(context, context.l10n!.lyricsUpdatedMsg);
    Navigator.of(context).pop();
  }

  Future<void> _resetToAuto() async {
    await resetSelectedLyrics(
      artist: _originalArtist,
      title: _originalTitle,
      ytid: _ytid,
    );
    if (!mounted) return;
    showToast(context, context.l10n!.lyricsResetMsg);
    Navigator.of(context).pop();
  }

  String _formatDuration(int? seconds) {
    if (seconds == null || seconds <= 0) return '';
    final mins = seconds ~/ 60;
    final secs = (seconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = context.l10n!;
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final screenHeight = MediaQuery.sizeOf(context).height;

    final filtered = _syncedOnly
        ? _candidates.where((c) => c.hasSynced).toList()
        : _candidates;

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: screenHeight * 0.85),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.switchLyrics,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          '$_originalTitle • $_originalArtist',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _resetToAuto,
                    icon: const Icon(
                      FluentIcons.arrow_clockwise_24_regular,
                      size: 18,
                    ),
                    label: Text(l10n.lyricsAutoMatch),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  TextField(
                    controller: _titleController,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: l10n.lyricsSearchTitleHint,
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      suffixIcon: IconButton(
                        icon: const Icon(FluentIcons.dismiss_24_regular, size: 18),
                        onPressed: _titleController.clear,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _artistController,
                          textInputAction: TextInputAction.search,
                          onSubmitted: (_) => unawaited(_runManualSearch()),
                          decoration: InputDecoration(
                            labelText: l10n.lyricsSearchArtistHint,
                            isDense: true,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            suffixIcon: IconButton(
                              icon: const Icon(
                                FluentIcons.dismiss_24_regular,
                                size: 18,
                              ),
                              onPressed: () {
                                _artistController.clear();
                                unawaited(_runManualSearch());
                              },
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: _runManualSearch,
                        icon: const Icon(FluentIcons.search_24_regular, size: 18),
                        label: Text(l10n.search),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
              child: Row(
                children: [
                  FilterChip(
                    selected: !_syncedOnly,
                    label: Text('${l10n.allSongs} (${_candidates.length})'),
                    onSelected: (_) => setState(() => _syncedOnly = false),
                  ),
                  const SizedBox(width: 8),
                  FilterChip(
                    selected: _syncedOnly,
                    label: Text(
                      '${l10n.lyricsSyncedBadge} (${_candidates.where((c) => c.hasSynced).length})',
                    ),
                    onSelected: (_) => setState(() => _syncedOnly = true),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _isLoading
                  ? const Center(child: Spinner())
                  : filtered.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              FluentIcons.text_quote_24_regular,
                              size: 40,
                              color: colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              l10n.lyricsNoMatches,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final candidate = filtered[index];
                        final durationLabel =
                            _formatDuration(candidate.durationSeconds);
                        final metaParts = <String>[
                          candidate.artistName,
                          if (candidate.albumName != null &&
                              candidate.albumName!.isNotEmpty)
                            candidate.albumName!,
                          if (durationLabel.isNotEmpty) durationLabel,
                          candidate.source,
                        ];

                        return Card(
                          margin: EdgeInsets.zero,
                          color: colorScheme.surfaceContainerLow,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(
                              color: colorScheme.outlineVariant
                                  .withValues(alpha: 0.4),
                            ),
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () => unawaited(_selectCandidate(candidate)),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          candidate.trackName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 15,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: candidate.hasSynced
                                              ? colorScheme.primaryContainer
                                              : colorScheme
                                                    .surfaceContainerHighest,
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (candidate.hasSynced) ...[
                                              Icon(
                                                FluentIcons
                                                    .checkmark_circle_20_filled,
                                                size: 13,
                                                color: colorScheme
                                                    .onPrimaryContainer,
                                              ),
                                              const SizedBox(width: 4),
                                            ],
                                            Text(
                                              candidate.hasSynced
                                                  ? l10n.lyricsSyncedBadge
                                                  : l10n.lyricsPlainBadge,
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: candidate.hasSynced
                                                    ? colorScheme
                                                          .onPrimaryContainer
                                                    : colorScheme
                                                          .onSurfaceVariant,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    metaParts.join(' • '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  if (candidate.previewSnippet.isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    Text(
                                      candidate.previewSnippet,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        height: 1.35,
                                        color: colorScheme.onSurface
                                            .withValues(alpha: 0.78),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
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
}
