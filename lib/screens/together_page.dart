/*
 *     Copyright (C) 2026 OpenTune & BeatBox contributors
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
import 'dart:math' as math;

import 'package:beatbox/extensions/l10n.dart';
import 'package:beatbox/services/settings_manager.dart';
import 'package:beatbox/services/together/room_code.dart';
import 'package:beatbox/services/together/together_models.dart';
import 'package:beatbox/services/together/together_service.dart';
import 'package:beatbox/utilities/flutter_toast.dart';
import 'package:beatbox/widgets/no_artwork_cube.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

class TogetherPage extends StatefulWidget {
  const TogetherPage({super.key, this.initialCode});

  final String? initialCode;

  @override
  State<TogetherPage> createState() => _TogetherPageState();
}

class _TogetherPageState extends State<TogetherPage> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _codeController = TextEditingController();
  final TextEditingController _chatController = TextEditingController();
  final ScrollController _chatScrollController = ScrollController();

  bool _joining = false;
  bool _opening = false;
  bool _invalidCharEntered = false;
  RoomCode? _promptedSwitchCode;

  @override
  void initState() {
    super.initState();
    final saved = TogetherService.instance.savedName;
    if (saved.isNotEmpty) {
      _nameController.text = saved;
    }

    final parsedInvite = RoomCode.parse(widget.initialCode);
    if (parsedInvite != null) {
      _joining = true;
      _codeController.text = parsedInvite.pretty;
      if (_nameController.text.trim().isEmpty) {
        _nameController.text = 'Listener';
      }
      final existingRoom = TogetherService.instance.room.value;
      if (existingRoom != null && existingRoom.code != parsedInvite) {
        _promptedSwitchCode = parsedInvite;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _promptedSwitchCode != null) {
            _showSwitchRoomDialog(_promptedSwitchCode!);
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _codeController.dispose();
    _chatController.dispose();
    _chatScrollController.dispose();
    super.dispose();
  }

  void _showSwitchRoomDialog(RoomCode invite) {
    final l10n = context.l10n!;
    unawaited(
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(l10n.joinInvitedRoomTitle),
          content: Text(l10n.joinInvitedRoomMessage),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(l10n.stayHere),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                final name = _nameController.text.trim().isEmpty
                    ? 'Listener'
                    : _nameController.text.trim();
                TogetherService.instance.joinRoom(invite, name);
              },
              child: Text(l10n.joinRoom),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _startHostRoom() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      showToast(context, context.l10n!.enterYourNameFirst);
      return;
    }
    setState(() => _opening = true);
    TogetherService.instance.createRoom(name);
    await Future<void>.delayed(const Duration(milliseconds: 550));
    if (mounted) setState(() => _opening = false);
  }

  void _joinEnteredRoom() {
    final parsed = RoomCode.parse(_codeController.text);
    final name = _nameController.text.trim();
    if (parsed == null) {
      showToast(context, context.l10n!.enterValidRoomCode);
      return;
    }
    if (name.isEmpty) {
      showToast(context, context.l10n!.enterYourNameFirst);
      return;
    }
    TogetherService.instance.joinRoom(parsed, name);
  }

  Future<void> _pasteRoomCode() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (!mounted) return;
    if (text.trim().isEmpty) {
      showToast(context, context.l10n!.nothingToPaste);
      return;
    }
    final sanitized = RoomCode.sanitizeEntry(_codeController.text, text);
    final parsed = RoomCode.parse(sanitized.raw);
    setState(() {
      _codeController.text = parsed?.pretty ?? sanitized.raw;
      _invalidCharEntered = sanitized.rejected && parsed == null;
    });
  }

  void _handleCodeChanged(String value) {
    final sanitized = RoomCode.sanitizeEntry(_codeController.text, value);
    final raw = sanitized.raw;
    final formatted = _formatRawCode(raw);
    if (formatted != _codeController.text) {
      _codeController.value = TextEditingValue(
        text: formatted,
        selection: TextSelection.collapsed(offset: formatted.length),
      );
    }
    setState(() {
      _invalidCharEntered = sanitized.rejected;
    });
  }

  String _formatRawCode(String raw) {
    final buf = StringBuffer();
    for (var i = 0; i < raw.length; i++) {
      if (i > 0 && i % 4 == 0) buf.write('-');
      buf.write(raw[i]);
    }
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = context.l10n!;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.listenTogether),
        leading: IconButton(
          icon: const Icon(FluentIcons.arrow_left_24_regular),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: ValueListenableBuilder<TogetherRoom?>(
        valueListenable: TogetherService.instance.room,
        builder: (context, room, _) {
          if (room == null || (_opening && room.hosting)) {
            return _buildLobby(context, colorScheme);
          }
          return _buildLiveRoom(context, colorScheme, room);
        },
      ),
    );
  }

  Widget _buildLobby(BuildContext context, ColorScheme colorScheme) {
    final l10n = context.l10n!;
    final parsedCode = RoomCode.parse(_codeController.text);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        const _TogetherHero(),
        const SizedBox(height: 8),
        Text(
          l10n.listenTogetherHeroDescription,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 22),
        _ModeSegmentedSwitch(
          joining: _joining,
          enabled: !_opening,
          onChanged: (value) => setState(() => _joining = value),
        ),
        const SizedBox(height: 20),
        Text(
          l10n.yourName,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _nameController,
          enabled: !_opening,
          maxLength: 30,
          textInputAction: _joining ? TextInputAction.next : TextInputAction.done,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            counterText: '',
            prefixIcon: const Icon(FluentIcons.person_24_regular),
            hintText: l10n.yourNameHint,
            filled: true,
            fillColor: colorScheme.surfaceContainerLow,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 20),
        if (!_joining) ...[
          SizedBox(
            height: 54,
            child: FilledButton.icon(
              onPressed: _opening || _nameController.text.trim().isEmpty
                  ? null
                  : _startHostRoom,
              icon: _opening
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colorScheme.onPrimary,
                      ),
                    )
                  : const Icon(FluentIcons.channel_share_24_regular),
              label: Text(
                _opening ? l10n.openingRoom : l10n.startRoom,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ] else ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.roomCode,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _opening ? null : _pasteRoomCode,
                icon: const Icon(FluentIcons.document_add_24_regular, size: 18),
                label: Text(l10n.paste),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _codeController,
            enabled: !_opening,
            textCapitalization: TextCapitalization.characters,
            onChanged: _handleCodeChanged,
            onSubmitted: (_) => _joinEnteredRoom(),
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 18,
              fontWeight: FontWeight.w700,
              letterSpacing: 2,
            ),
            textAlign: TextAlign.center,
            decoration: InputDecoration(
              prefixIcon: const Icon(FluentIcons.link_24_regular),
              hintText: 'K7QX-M2PA-9DTE',
              filled: true,
              fillColor: colorScheme.surfaceContainerLow,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _invalidCharEntered
                ? l10n.roomCodeInvalidChars
                : parsedCode != null
                ? l10n.readyToJoinCode(parsedCode.pretty)
                : l10n.roomCodeInputHint,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: _invalidCharEntered
                  ? colorScheme.error
                  : parsedCode != null
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 54,
            child: FilledButton.icon(
              onPressed: parsedCode == null ||
                      _nameController.text.trim().isEmpty ||
                      _opening
                  ? null
                  : _joinEnteredRoom,
              icon: const Icon(FluentIcons.arrow_right_24_regular),
              label: Text(
                l10n.joinRoom,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 28),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Icon(
                FluentIcons.shield_checkmark_24_regular,
                color: colorScheme.primary,
                size: 22,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  l10n.listenTogetherPrivacyNote,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLiveRoom(
    BuildContext context,
    ColorScheme colorScheme,
    TogetherRoom room,
  ) {
    final l10n = context.l10n!;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        Center(child: _LiveStatusPill(room: room)),
        const SizedBox(height: 14),
        _buildCodeCard(context, colorScheme, room),
        const SizedBox(height: 12),
        _buildNowInRoomCard(context, colorScheme, room),
        if (room.hosting && room.requests.isNotEmpty) ...[
          const SizedBox(height: 12),
          _buildRequestsCard(context, colorScheme, room),
        ],
        const SizedBox(height: 12),
        _buildMembersCard(context, colorScheme, room),
        const SizedBox(height: 12),
        _buildRoomSettingsCard(context, colorScheme, room),
        const SizedBox(height: 12),
        _buildChatCard(context, colorScheme, room),
      ],
    );
  }

  Widget _buildCodeCard(
    BuildContext context,
    ColorScheme colorScheme,
    TogetherRoom room,
  ) {
    final l10n = context.l10n!;
    final isEnded = room.phase == TogetherPhase.ended;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        children: [
          Text(
            l10n.roomCode,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          SelectableText(
            room.code.pretty,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              fontFamily: 'monospace',
              fontWeight: FontWeight.w800,
              letterSpacing: 3,
              color: colorScheme.primary,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              if (!isEnded)
                FilledButton.tonalIcon(
                  onPressed: () {
                    unawaited(
                      Clipboard.setData(ClipboardData(text: room.code.pretty)),
                    );
                    showToast(context, l10n.roomCodeCopied);
                  },
                  icon: const Icon(FluentIcons.document_24_regular, size: 18),
                  label: Text(l10n.copyCode),
                ),
              if (!isEnded)
                FilledButton.icon(
                  onPressed: () {
                    final inviteText =
                        'Join my BeatBox Listen Together room (${room.code.pretty}): ${room.code.inviteUri}';
                    unawaited(
                      SharePlus.instance.share(
                        ShareParams(
                          text: inviteText,
                          subject: 'BeatBox Listen Together',
                        ),
                      ),
                    );
                  },
                  icon: const Icon(FluentIcons.share_24_regular, size: 18),
                  label: Text(l10n.shareInvite),
                ),
              OutlinedButton.icon(
                onPressed: () {
                  if (room.hosting && !isEnded) {
                    _confirmEndRoom(context);
                  } else {
                    TogetherService.instance.leave();
                  }
                },
                icon: const Icon(FluentIcons.dismiss_24_regular, size: 18),
                label: Text(
                  isEnded
                      ? l10n.close
                      : room.hosting
                      ? l10n.endRoom
                      : l10n.leaveRoom,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _confirmEndRoom(BuildContext context) {
    final l10n = context.l10n!;
    unawaited(
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(l10n.endRoomQuestion),
          content: Text(l10n.endRoomMessage),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                TogetherService.instance.leave();
              },
              child: Text(l10n.endRoom),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNowInRoomCard(
    BuildContext context,
    ColorScheme colorScheme,
    TogetherRoom room,
  ) {
    final l10n = context.l10n!;
    final t = room.track;
    final artUrl = t?.thumb;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: artUrl != null && artUrl.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: artUrl,
                        width: 56,
                        height: 56,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => const NullArtworkWidget(
                          size: 56,
                          iconSize: 24,
                        ),
                      )
                    : const NullArtworkWidget(size: 56, iconSize: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.playingInRoom,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      t != null
                          ? t.title
                          : room.hostPrivate
                          ? l10n.hostPrivateTrack
                          : l10n.nothingPlayingYet,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (t != null)
                      Text(
                        t.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (room.hosting && t == null && !room.hostPrivate) ...[
            const SizedBox(height: 8),
            Text(
              l10n.hostPlayPrompt,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ] else if (!room.hosting) ...[
            const SizedBox(height: 8),
            Text(
              l10n.guestAddSongHint,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRequestsCard(
    BuildContext context,
    ColorScheme colorScheme,
    TogetherRoom room,
  ) {
    final l10n = context.l10n!;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.waitingToJoin,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          for (final req in room.requests)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      req.name,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ),
                  OutlinedButton(
                    onPressed: () =>
                        TogetherService.instance.rejectGuest(req.id),
                    child: Text(l10n.reject),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () =>
                        TogetherService.instance.approveGuest(req.id),
                    child: Text(l10n.letIn),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMembersCard(
    BuildContext context,
    ColorScheme colorScheme,
    TogetherRoom room,
  ) {
    final l10n = context.l10n!;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${l10n.listeners} (${room.members.length})',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in room.members)
                Chip(
                  avatar: Icon(
                    m.host
                        ? FluentIcons.person_24_filled
                        : FluentIcons.person_24_regular,
                    size: 16,
                  ),
                  label: Text(
                    m.host
                        ? '${m.name} (${l10n.host})'
                        : m.id == room.myId
                        ? '${m.name} (${l10n.you})'
                        : m.name,
                  ),
                  deleteIcon: (room.hosting && !m.host)
                      ? const Icon(FluentIcons.dismiss_24_regular, size: 16)
                      : null,
                  onDeleted: (room.hosting && !m.host)
                      ? () => TogetherService.instance.removeMember(m.id)
                      : null,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRoomSettingsCard(
    BuildContext context,
    ColorScheme colorScheme,
    TogetherRoom room,
  ) {
    final l10n = context.l10n!;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
      ),
      child: room.hosting
          ? Column(
              children: [
                SwitchListTile(
                  value: room.open,
                  onChanged: TogetherService.instance.setOpen,
                  title: Text(l10n.everyoneControlsPlayback),
                  subtitle: Text(l10n.everyoneControlsPlaybackDesc),
                ),
                SwitchListTile(
                  value: room.askToJoin,
                  onChanged: TogetherService.instance.setAskToJoin,
                  title: Text(l10n.askBeforeLettingIn),
                  subtitle: Text(l10n.askBeforeLettingInDesc),
                ),
              ],
            )
          : ValueListenableBuilder<bool>(
              valueListenable: togetherPicksPlayNow,
              builder: (_, playNow, __) {
                return SwitchListTile(
                  value: playNow,
                  onChanged: TogetherService.instance.setPicksPlayNow,
                  title: Text(l10n.pickingSongPlaysNow),
                  subtitle: Text(l10n.pickingSongPlaysNowDesc),
                );
              },
            ),
    );
  }

  Widget _buildChatCard(
    BuildContext context,
    ColorScheme colorScheme,
    TogetherRoom room,
  ) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n!.roomChat,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: ListView.builder(
              controller: _chatScrollController,
              shrinkWrap: true,
              itemCount: room.chat.length,
              itemBuilder: (context, index) {
                final line = room.chat[index];
                if (line.system) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      line.text,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  );
                }
                return Align(
                  alignment: line.mine
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 3),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: line.mine
                          ? colorScheme.primaryContainer
                          : colorScheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!line.mine)
                          Text(
                            line.sender,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: colorScheme.primary,
                                ),
                          ),
                        Text(
                          line.text,
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: line.mine
                                ? colorScheme.onPrimaryContainer
                                : colorScheme.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _chatController,
                  enabled: room.phase == TogetherPhase.live,
                  maxLength: 300,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _submitChat(),
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: context.l10n!.saySomething,
                    filled: true,
                    fillColor: colorScheme.surfaceContainerHigh,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: room.phase == TogetherPhase.live ? _submitChat : null,
                icon: const Icon(FluentIcons.arrow_right_24_regular),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _submitChat() {
    final text = _chatController.text.trim();
    if (text.isEmpty) return;
    TogetherService.instance.sendChat(text);
    _chatController.clear();
  }
}

class _ModeSegmentedSwitch extends StatelessWidget {
  const _ModeSegmentedSwitch({
    required this.joining,
    required this.enabled,
    required this.onChanged,
  });

  final bool joining;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = context.l10n!;

    return Container(
      height: 46,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          _buildTab(
            context,
            label: l10n.hostMode,
            selected: !joining,
            onTap: enabled ? () => onChanged(false) : null,
          ),
          _buildTab(
            context,
            label: l10n.joinMode,
            selected: joining,
            onTap: enabled ? () => onChanged(true) : null,
          ),
        ],
      ),
    );
  }

  Widget _buildTab(
    BuildContext context, {
    required String label,
    required bool selected,
    VoidCallback? onTap,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          decoration: BoxDecoration(
            color: selected
                ? colorScheme.primary.withValues(alpha: 0.18)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class _LiveStatusPill extends StatelessWidget {
  const _LiveStatusPill({required this.room});

  final TogetherRoom room;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = context.l10n!;
    final isLive = room.phase == TogetherPhase.live;
    final isBusy =
        room.phase == TogetherPhase.connecting ||
        room.phase == TogetherPhase.findingHost ||
        room.phase == TogetherPhase.waiting ||
        room.phase == TogetherPhase.lostHost;

    final statusLabel = switch (room.phase) {
      TogetherPhase.connecting => l10n.togetherConnecting,
      TogetherPhase.findingHost => l10n.togetherFindingHost,
      TogetherPhase.waiting => l10n.togetherWaitingForHost(
        room.hostName ?? l10n.host,
      ),
      TogetherPhase.live => room.hosting
          ? l10n.togetherLiveHost(math.max(0, room.members.length - 1))
          : l10n.togetherInStepWith(room.hostName ?? l10n.host),
      TogetherPhase.lostHost => l10n.togetherLostHost,
      TogetherPhase.ended => room.endedReason ?? l10n.togetherRoomEnded,
    };

    const liveColor = Color(0xFF4CAF50);
    final tone = isLive
        ? liveColor
        : room.phase == TogetherPhase.lostHost
        ? colorScheme.error
        : colorScheme.onSurfaceVariant;

    final relaySuffix =
        room.relays > 0 && room.phase != TogetherPhase.ended
        ? ' · ${room.relays} relays'
        : '';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isBusy)
            SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(strokeWidth: 1.8, color: tone),
            )
          else
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
            ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              '$statusLabel$relaySuffix',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: tone,
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}

class _TogetherHero extends StatefulWidget {
  const _TogetherHero();

  @override
  State<_TogetherHero> createState() => _TogetherHeroState();
}

class _TogetherHeroState extends State<_TogetherHero>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 148,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          return CustomPaint(
            painter: _RingsPainter(
              progress: _controller.value,
              primaryColor: colorScheme.primary,
            ),
            child: child,
          );
        },
        child: Center(
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: colorScheme.primaryContainer,
              shape: BoxShape.circle,
            ),
            child: Icon(
              FluentIcons.channel_share_24_regular,
              size: 36,
              color: colorScheme.onPrimaryContainer,
            ),
          ),
        ),
      ),
    );
  }
}

class _RingsPainter extends CustomPainter {
  _RingsPainter({required this.progress, required this.primaryColor});

  final double progress;
  final Color primaryColor;

  static const List<Color> _orbitColors = [
    Color(0xFF4FC3F7),
    Color(0xFFFFD54F),
    Color(0xFFF06292),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    const inner = 38;
    const outer = 72;

    for (var i = 0; i < 3; i++) {
      final f = (progress + i / 3) % 1;
      final alpha = (f < 0.15 ? f / 0.15 : (1 - f) / 0.85) * 0.28;
      final paint = Paint()
        ..color = primaryColor.withValues(alpha: alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;
      canvas.drawCircle(center, inner + (outer - inner) * f, paint);
    }

    const orbit = inner + (outer - inner) * 0.56;
    final startAngle = progress * 2 * math.pi;
    for (var i = 0; i < _orbitColors.length; i++) {
      final a = startAngle + i * (2 * math.pi / 3);
      final pos = Offset(
        center.dx + orbit * math.cos(a),
        center.dy + orbit * math.sin(a),
      );
      final dotPaint = Paint()
        ..color = _orbitColors[i].withValues(alpha: 0.9);
      canvas.drawCircle(pos, (5 + i).toDouble(), dotPaint);
    }
  }

  @override
  bool shouldRepaint(_RingsPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.primaryColor != primaryColor;
}
