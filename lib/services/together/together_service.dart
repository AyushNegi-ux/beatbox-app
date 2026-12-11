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
import 'dart:collection';
import 'dart:convert';

import 'package:beatbox/services/audio_service.dart';
import 'package:beatbox/services/data_manager.dart';
import 'package:beatbox/services/settings_manager.dart';
import 'package:beatbox/services/together/nostr_transport.dart';
import 'package:beatbox/services/together/room_code.dart';
import 'package:beatbox/services/together/schnorr.dart';
import 'package:beatbox/services/together/together_models.dart';
import 'package:beatbox/utilities/map_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';

/// Live Listen Together room coordinator backed by E2E-encrypted Nostr relays
/// (ported from OpenTune `Together.kt` and `RoomSession.kt`).
class TogetherService {
  TogetherService._();

  static final TogetherService instance = TogetherService._();

  static const int nostrKind = 21420;
  static const List<String> defaultRelays = [
    'wss://relay.primal.net',
    'wss://relay.snort.social',
    'wss://relay.damus.io',
    'wss://nos.lol',
    'wss://nostr.mom',
    'wss://relay.nostr.net',
    'wss://nostr-pub.wellorder.net',
    'wss://offchain.pub',
  ];

  final ValueNotifier<TogetherRoom?> room = ValueNotifier<TogetherRoom?>(null);
  final StreamController<String> _noticesController =
      StreamController<String>.broadcast();
  Stream<String> get notices => _noticesController.stream;

  BeatBoxAudioHandler? _handler;
  _TogetherSession? _session;

  String get savedName =>
      Hive.box('settings').get('togetherDisplayName', defaultValue: '')
          ?.toString() ??
      '';

  set savedName(String value) {
    unawaited(addOrUpdateData<String>('settings', 'togetherDisplayName', value));
  }

  void attach(BeatBoxAudioHandler handler) {
    _handler = handler;
    handler
      ..onTogetherStateChanged = _onPlayerStateChanged
      ..onTogetherSeek = _onPlayerSeek
      ..onTogetherIntercept = _onIntercept;
  }

  RoomCode createRoom(String name) {
    leave();
    final code = RoomCode.generate();
    _startSession(code: code, name: name, hosting: true);
    return code;
  }

  void joinRoom(RoomCode code, String name) {
    final current = room.value;
    if (_session?.code == code &&
        current != null &&
        current.phase != TogetherPhase.ended) {
      return;
    }
    leave();
    _startSession(code: code, name: name, hosting: false);
  }

  void leave() {
    _session?.stop(sayingGoodbye: true);
    _session = null;
    room.value = null;
  }

  void setOpen(bool open) => _session?.setOpen(open);

  void setAskToJoin(bool ask) {
    togetherAskToJoin.value = ask;
    unawaited(addOrUpdateData<bool>('settings', 'togetherAskToJoin', ask));
    _session?.setAskToJoin(ask);
  }

  void setPicksPlayNow(bool playNow) {
    togetherPicksPlayNow.value = playNow;
    unawaited(
      addOrUpdateData<bool>('settings', 'togetherPicksPlayNow', playNow),
    );
  }

  void approveGuest(String id) => _session?.approve(id);

  void rejectGuest(String id) => _session?.reject(id);

  void removeMember(String id) => _session?.remove(id);

  void sendChat(String text) => _session?.say(text);

  void wakeRelays() => _session?.wakeRelays();

  /// Suggests or plays a song inside the active room. Returns true if the room
  /// handled the request so the local caller shouldn't modify queue twice.
  bool suggestSong(Map song, {bool? playNow}) {
    final session = _session;
    if (session == null) return false;
    return session.suggest(song, now: playNow ?? togetherPicksPlayNow.value);
  }

  void _onPlayerStateChanged() => _session?.scheduleHostState();

  void _onPlayerSeek() => _session?.publishHostStateNow();

  bool _onIntercept(String action, {Duration? position}) =>
      _session?.intercept(action, position: position) ?? false;

  void _startSession({
    required RoomCode code,
    required String name,
    required bool hosting,
  }) {
    final handler = _handler;
    if (handler == null) return;
    final cleanName = name.trim();
    final display = cleanName.isEmpty
        ? 'Someone'
        : cleanName.length > 30
        ? cleanName.substring(0, 30)
        : cleanName;
    savedName = display;

    room.value = TogetherRoom(
      code: code,
      hosting: hosting,
      myName: display,
      askToJoin: togetherAskToJoin.value,
    );

    final sinceSec = (DateTime.now().millisecondsSinceEpoch ~/ 1000) - 10;
    final pool = RelayPool(
      urls: defaultRelays,
      filter: <String, dynamic>{
        'kinds': [nostrKind],
        '#t': [code.tag],
        'since': sinceSec,
      },
    );

    final session = _TogetherSession(
      code: code,
      myName: display,
      hosting: hosting,
      handler: handler,
      pool: pool,
      roomNotifier: room,
      emitNotice: _emitNotice,
      initialAskToJoin: togetherAskToJoin.value,
    );
    _session = session;
    session.start();
  }

  void _emitNotice(String message) {
    if (!_noticesController.isClosed) {
      _noticesController.add(message);
    }
  }
}

class _MemberRecord {
  _MemberRecord(this.name, this.lastSeenMs);

  final String name;
  int lastSeenMs;
}

class _TogetherSession {
  _TogetherSession({
    required this.code,
    required this.myName,
    required this.hosting,
    required this.handler,
    required this.pool,
    required this.roomNotifier,
    required this.emitNotice,
    required bool initialAskToJoin,
  }) : _askToJoin = initialAskToJoin;

  static const int _heartbeatMs = 2000;
  static const int _driftMs = 400;
  static const int _inStepMs = 25;
  static const double _maxNudge = 0.05;
  static const int _nudgeFullMs = 120;
  static const int _syncTickMs = 250;
  static const int _settleMs = 500;
  static const int _localMs = 1500;
  static const int _memberTimeoutMs = 45000;
  static const int _requestTimeoutMs = 30000;
  static const int _hostTimeoutMs = 25000;
  static const int _hereMs = 15000;
  static const int _maxChat = 80;

  final RoomCode code;
  final String myName;
  final bool hosting;
  final BeatBoxAudioHandler handler;
  final RelayPool pool;
  final ValueNotifier<TogetherRoom?> roomNotifier;
  final void Function(String) emitNotice;

  late final Uint8List _privateKey;
  late final String _myId;
  RoomKey? _roomKey;
  int _epoch = 1;
  bool _open = false;
  bool _askToJoin;

  bool _stopped = false;
  StreamSubscription<NostrEvent>? _eventsSub;
  VoidCallback? _relayListener;

  // Host state
  int _seq = 0;
  TogetherStateMsg? _lastSent;
  int _lastSentLocalMs = 0;
  Timer? _hostDebounce;
  Timer? _hostHeartbeatTimer;
  final Map<String, _MemberRecord> _members = {};
  final Map<String, _MemberRecord> _requests = {};
  final LinkedHashMap<String, String> _dropped = LinkedHashMap<String, String>();

  // Guest state
  String? _hostKey;
  TogetherStateMsg? _lastState;
  int _lastStateAtMs = 0;
  int _offsetMs = 0;
  int _bestRttMs = 1 << 30;
  int _seekLeadMs = 350;
  bool _measureSeek = false;
  bool _syncLoadPending = false;
  int _settleUntilMs = 0;
  int _localUntilMs = 0;
  bool _holding = false;
  double _currentRate = 1;
  Timer? _guestKnockTimer;
  Timer? _guestSyncTimer;
  Timer? _guestPingTimer;
  int _lastHereMs = 0;

  void start() {
    Schnorr.warmUp();
    _privateKey = Schnorr.newPrivateKey();
    _myId = bytesToHex(Schnorr.publicKey(_privateKey));
    if (hosting) {
      _roomKey = RoomKey.random(code.tag);
    }

    _updateRoom((r) => r.copyWith(myId: _myId));

    _relayListener = () {
      final count = pool.connectedCount.value;
      _updateRoom((r) {
        final nextPhase =
            r.phase == TogetherPhase.connecting && count > 0
            ? (hosting ? TogetherPhase.live : TogetherPhase.findingHost)
            : r.phase;
        return r.copyWith(relays: count, phase: nextPhase);
      });
    };
    pool.connectedCount.addListener(_relayListener!);

    _eventsSub = pool.events.listen((event) {
      unawaited(_onEvent(event));
    });
    pool.start();

    if (hosting) {
      _startHost();
    } else {
      _startGuest();
    }
  }

  void stop({required bool sayingGoodbye}) {
    if (_stopped) return;
    _stopped = true;
    if (sayingGoodbye) {
      unawaited(_publishMsg(hosting ? {'t': 'end'} : {'t': 'bye'}));
    }
    _setRate(1);
    _hostDebounce?.cancel();
    _hostHeartbeatTimer?.cancel();
    _guestKnockTimer?.cancel();
    _guestSyncTimer?.cancel();
    _guestPingTimer?.cancel();
    unawaited(_eventsSub?.cancel());
    if (_relayListener != null) {
      pool.connectedCount.removeListener(_relayListener!);
    }
    Timer(const Duration(milliseconds: 500), () {
      unawaited(pool.close());
    });
  }

  void wakeRelays() => pool.wake();

  void _updateRoom(TogetherRoom Function(TogetherRoom) fn) {
    final current = roomNotifier.value;
    if (current == null || current.code != code) return;
    roomNotifier.value = fn(current);
  }

  void _addChat(TogetherChatLine line) {
    _updateRoom((r) {
      final updated = [...r.chat, line];
      final trimmed = updated.length > _maxChat
          ? updated.sublist(updated.length - _maxChat)
          : updated;
      return r.copyWith(chat: trimmed);
    });
  }

  void _setRate(double rate) {
    if ((rate - _currentRate).abs() < 0.005 && !(rate == 1 && _currentRate != 1)) {
      return;
    }
    _currentRate = rate;
    unawaited(handler.setSpeedRemote(rate));
  }

  bool _isLobbyType(String? type) =>
      type == 'hello' ||
      type == 'bye' ||
      type == 'pending' ||
      type == 'admit' ||
      type == 'deny' ||
      type == 'end';

  Future<void> _publishMsg(Map<String, dynamic> msg) async {
    if (_stopped) return;
    final type = msg['t']?.toString();
    final jsonText = jsonEncode(msg);
    String? cipher;
    if (_isLobbyType(type)) {
      cipher = await code.seal(jsonText);
    } else {
      final key = _roomKey;
      if (key == null) return;
      cipher = await key.seal(jsonText);
    }
    if (_stopped) return;
    final event = NostrEvent.signed(
      privateKey: _privateKey,
      kind: TogetherService.nostrKind,
      tags: [
        ['t', code.tag],
      ],
      content: cipher,
    );
    pool.publish(event);
  }

  Future<void> _onEvent(NostrEvent event) async {
    if (_stopped || event.pubkey == _myId) return;

    Map<String, dynamic>? decoded;
    var inRoom = false;

    final rk = _roomKey;
    if (rk != null) {
      final openedRoom = await rk.open(event.content);
      if (openedRoom != null) {
        decoded = _tryDecodeMap(openedRoom);
        inRoom = decoded != null;
      }
    }
    if (decoded == null) {
      final openedLobby = await code.open(event.content);
      if (openedLobby != null) {
        decoded = _tryDecodeMap(openedLobby);
      }
    }
    if (decoded == null || _stopped) return;

    final msgType = decoded['t']?.toString();
    if (msgType == null) return;
    if (!inRoom && !_isLobbyType(msgType)) return;

    if (hosting) {
      _hostHandle(event.pubkey, msgType, decoded);
    } else {
      await _guestHandle(event.pubkey, msgType, decoded);
    }
  }

  Map<String, dynamic>? _tryDecodeMap(String text) {
    try {
      final obj = jsonDecode(text);
      if (obj is Map) return Map<String, dynamic>.from(obj);
    } catch (_) {}
    return null;
  }

  // ---------------- Host ----------------

  void _startHost() {
    _updateRoom(
      (r) => r.copyWith(
        hostName: myName,
        members: _memberList(),
        askToJoin: _askToJoin,
        phase: pool.connectedCount.value > 0
            ? TogetherPhase.live
            : TogetherPhase.connecting,
      ),
    );
    _addChat(
      TogetherChatLine(
        sender: '',
        text: 'Room open. Share the code so friends can join.',
        atMs: DateTime.now().millisecondsSinceEpoch,
        system: true,
      ),
    );

    publishHostStateNow();
    _hostHeartbeatTimer = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => _hostTick(),
    );
  }

  void scheduleHostState() {
    if (!hosting || _stopped) return;
    _hostDebounce?.cancel();
    _hostDebounce = Timer(
      const Duration(milliseconds: 45),
      publishHostStateNow,
    );
  }

  void publishHostStateNow() {
    if (!hosting || _stopped) return;
    final song = handler.currentSong;
    final track = TogetherTrack.fromSongMap(song);
    final queue = handler.queueSnapshot;
    final curIdx = handler.currentQueueIndex;
    final upcoming = <TogetherTrack>[];
    if (curIdx >= 0 && curIdx + 1 < queue.length) {
      for (var i = curIdx + 1; i < queue.length && upcoming.length < 10; i++) {
        final t = TogetherTrack.fromSongMap(queue[i]);
        if (t != null) upcoming.add(t);
      }
    }
    final isPlaying = handler.audioPlayer.playing && !handler.isBuffering;
    final posMs = handler.currentPositionData.position.inMilliseconds;
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    final state = TogetherStateMsg(
      seq: ++_seq,
      host: myName,
      track: track,
      isPrivate: song != null && track == null,
      playing: isPlaying,
      posMs: posMs < 0 ? 0 : posMs,
      atMs: nowMs,
      next: upcoming,
      members: _memberList(),
      open: _open,
    );
    _lastSent = state;
    _lastSentLocalMs = nowMs;

    _updateRoom(
      (r) => r.copyWith(
        track: track,
        clearTrack: track == null,
        hostPrivate: state.isPrivate,
        open: _open,
        members: state.members,
      ),
    );
    unawaited(_publishMsg(state.toJson()));
  }

  void _hostTick() {
    if (!hosting || _stopped) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final sent = _lastSent;
    final pos = handler.currentPositionData.position.inMilliseconds;
    final jumped =
        sent != null &&
        sent.track != null &&
        (pos - togetherTargetPositionMs(sent, now, 0)).abs() > 2000;
    if (jumped || now - _lastSentLocalMs > _heartbeatMs) {
      publishHostStateNow();
    }

    final reqBefore = _requests.length;
    _requests.removeWhere((_, rec) => now - rec.lastSeenMs > _requestTimeoutMs);
    if (_requests.length != reqBefore) {
      _updateRoom((r) => r.copyWith(requests: _requestList()));
    }

    final goneIds = <String>[];
    _members.forEach((id, rec) {
      if (now - rec.lastSeenMs > _memberTimeoutMs) goneIds.add(id);
    });
    if (goneIds.isNotEmpty) {
      for (final id in goneIds) {
        final m = _members.remove(id);
        if (m != null) {
          _dropped[id] = m.name;
          while (_dropped.length > 50) {
            _dropped.remove(_dropped.keys.first);
          }
          _addChat(
            TogetherChatLine(
              sender: '',
              text: '${m.name} left',
              atMs: now,
              system: true,
            ),
          );
        }
      }
      _updateRoom((r) => r.copyWith(members: _memberList()));
    }
  }

  List<TogetherMember> _memberList() => [
    TogetherMember(id: _myId, name: myName, host: true),
    for (final e in _members.entries)
      TogetherMember(id: e.key, name: e.value.name),
  ];

  List<TogetherMember> _requestList() => [
    for (final e in _requests.entries)
      TogetherMember(id: e.key, name: e.value.name),
  ];

  Future<void> _admit(String id) async {
    final key = _roomKey;
    if (key == null) return;
    final wrapped = await key.wrapFor(_privateKey, hexToBytes(id));
    if (wrapped == null) return;
    await _publishMsg({
      't': 'admit',
      'to': id,
      'key': wrapped,
      'epoch': _epoch,
      'host': myName,
    });
  }

  void _letIn(String id, String name, int nowMs) {
    _requests.remove(id);
    _members[id] = _MemberRecord(name, nowMs);
    unawaited(_admit(id));
    _addChat(
      TogetherChatLine(
        sender: '',
        text: '$name joined',
        atMs: nowMs,
        system: true,
      ),
    );
    _updateRoom(
      (r) => r.copyWith(members: _memberList(), requests: _requestList()),
    );
    publishHostStateNow();
  }

  void _rejoin(String id, String name, int nowMs) {
    _dropped.remove(id);
    _requests.remove(id);
    _members[id] = _MemberRecord(name, nowMs);
    unawaited(_admit(id));
    _addChat(
      TogetherChatLine(
        sender: '',
        text: '$name is back',
        atMs: nowMs,
        system: true,
      ),
    );
    _updateRoom(
      (r) => r.copyWith(members: _memberList(), requests: _requestList()),
    );
    publishHostStateNow();
  }

  void approve(String id) {
    if (!hosting) return;
    final r = _requests[id];
    if (r == null) return;
    _letIn(id, r.name, DateTime.now().millisecondsSinceEpoch);
  }

  void reject(String id) {
    if (!hosting) return;
    if (_requests.remove(id) == null) return;
    unawaited(_publishMsg({'t': 'deny', 'to': id, 'host': myName}));
    _updateRoom((r) => r.copyWith(requests: _requestList()));
  }

  void remove(String id) {
    if (!hosting) return;
    final removed = _members.remove(id);
    if (removed == null) return;
    _roomKey = RoomKey.random(code.tag);
    _epoch++;
    unawaited(
      _publishMsg({
        't': 'deny',
        'to': id,
        'removed': true,
        'host': myName,
      }),
    );
    for (final remainingId in _members.keys) {
      unawaited(_admit(remainingId));
    }
    _addChat(
      TogetherChatLine(
        sender: '',
        text: '${removed.name} was removed',
        atMs: DateTime.now().millisecondsSinceEpoch,
        system: true,
      ),
    );
    _updateRoom((r) => r.copyWith(members: _memberList()));
    publishHostStateNow();
  }

  void setAskToJoin(bool ask) {
    if (!hosting) return;
    _askToJoin = ask;
    _updateRoom((r) => r.copyWith(askToJoin: ask));
    if (!ask) {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      for (final entry in _requests.entries.toList()) {
        _letIn(entry.key, entry.value.name, nowMs);
      }
    }
  }

  void setOpen(bool open) {
    if (!hosting) return;
    _open = open;
    _updateRoom((r) => r.copyWith(open: open));
    publishHostStateNow();
  }

  void _hostHandle(String from, String type, Map<String, dynamic> msg) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (!_isLobbyType(type) && !_members.containsKey(from)) {
      final droppedName = _dropped[from];
      if (droppedName == null) return;
      _rejoin(from, droppedName, nowMs);
    }
    _members[from]?.lastSeenMs = nowMs;

    switch (type) {
      case 'hello':
        final rawName = (msg['name'] ?? 'Listener').toString().trim();
        final name = rawName.length > 30 ? rawName.substring(0, 30) : rawName;
        final existing = _members[from];
        if (existing != null) {
          existing.lastSeenMs = nowMs;
          unawaited(_admit(from));
          publishHostStateNow();
        } else if (_dropped.containsKey(from)) {
          _rejoin(from, name, nowMs);
        } else if (!_askToJoin) {
          _letIn(from, name, nowMs);
        } else {
          final pending = _requests[from];
          if (pending == null) {
            _requests[from] = _MemberRecord(name, nowMs);
            _updateRoom((r) => r.copyWith(requests: _requestList()));
            emitNotice('$name wants to join');
          } else {
            pending.lastSeenMs = nowMs;
          }
          unawaited(_publishMsg({'t': 'pending', 'to': from, 'host': myName}));
        }
        break;
      case 'here':
        _members[from]?.lastSeenMs = nowMs;
        break;
      case 'bye':
        if (_requests.remove(from) != null) {
          _updateRoom((r) => r.copyWith(requests: _requestList()));
        } else {
          final member = _members.remove(from);
          if (member != null) {
            _addChat(
              TogetherChatLine(
                sender: '',
                text: '${member.name} left',
                atMs: nowMs,
                system: true,
              ),
            );
            _updateRoom((r) => r.copyWith(members: _memberList()));
            publishHostStateNow();
          }
        }
        break;
      case 'ping':
        final c = (msg['c'] as num?)?.toInt() ?? 0;
        unawaited(_publishMsg({'t': 'pong', 'c': c, 'h': nowMs, 'to': from}));
        break;
      case 'ask':
        final who = _members[from]?.name ?? 'Someone';
        final action = msg['action']?.toString() ?? '';
        if (action == 'add' || (action == 'now' && !_open)) {
          final rawTrack = msg['track'];
          if (rawTrack is! Map) return;
          final t = TogetherTrack.fromJson(Map<String, dynamic>.from(rawTrack));
          unawaited(handler.addToQueue(t.toSongMap()));
          _addChat(
            TogetherChatLine(
              sender: '',
              text: '$who added ${t.title}',
              atMs: nowMs,
              system: true,
            ),
          );
          return;
        }
        if (action == 'now' && _open) {
          final rawTrack = msg['track'];
          if (rawTrack is! Map) return;
          final t = TogetherTrack.fromJson(Map<String, dynamic>.from(rawTrack));
          unawaited(handler.playTogetherPlaylist([t.toSongMap()]));
          _addChat(
            TogetherChatLine(
              sender: '',
              text: '$who played ${t.title}',
              atMs: nowMs,
              system: true,
            ),
          );
          return;
        }
        if (!_open) return;
        switch (action) {
          case 'play':
            unawaited(handler.playRemote());
            break;
          case 'pause':
            unawaited(handler.pauseRemote());
            break;
          case 'seek':
            final pos = (msg['pos'] as num?)?.toInt() ?? 0;
            unawaited(handler.seekRemote(Duration(milliseconds: pos)));
            break;
          case 'next':
            unawaited(handler.skipToNext());
            break;
          case 'prev':
            unawaited(handler.skipToPrevious());
            break;
        }
        break;
      case 'chat':
        final rawText = (msg['text'] ?? '').toString().trim();
        if (rawText.isEmpty) return;
        final text = rawText.length > 300 ? rawText.substring(0, 300) : rawText;
        _addChat(
          TogetherChatLine(
            sender: _members[from]?.name ?? 'Someone',
            text: text,
            atMs: nowMs,
            fromId: from,
          ),
        );
        break;
    }
  }

  // ---------------- Guest ----------------

  void _startGuest() {
    _updateRoom((r) => r.copyWith(phase: TogetherPhase.connecting));

    _guestKnockTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => _guestKnockTick(),
    );
    _guestKnockTick();

    _guestSyncTimer = Timer.periodic(
      const Duration(milliseconds: _syncTickMs),
      (_) => _guestSyncTick(),
    );
  }

  void _guestKnockTick() {
    if (hosting || _stopped) return;
    if (pool.connectedCount.value <= 0) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final listed =
        _roomKey != null &&
        (_lastState?.members.any((m) => m.id == _myId) ?? false);
    final lost = roomNotifier.value?.phase == TogetherPhase.lostHost;
    if (!listed || lost) {
      unawaited(_publishMsg({'t': 'hello', 'name': myName}));
    } else if (nowMs - _lastHereMs >= _hereMs) {
      _lastHereMs = nowMs;
      unawaited(_publishMsg({'t': 'here', 'name': myName}));
    }
  }

  void _startGuestClockPings() {
    if (_guestPingTimer != null) return;
    for (var i = 0; i < 6; i++) {
      Timer(Duration(milliseconds: i * 300), () {
        if (!_stopped) {
          unawaited(
            _publishMsg({
              't': 'ping',
              'c': DateTime.now().millisecondsSinceEpoch,
            }),
          );
        }
      });
    }
    _guestPingTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!_stopped) {
        unawaited(
          _publishMsg({'t': 'ping', 'c': DateTime.now().millisecondsSinceEpoch}),
        );
      }
    });
  }

  void _guestSyncTick() {
    if (hosting || _stopped) return;
    final r = roomNotifier.value;
    if (r == null) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (r.phase == TogetherPhase.live && nowMs - _lastStateAtMs > _hostTimeoutMs) {
      _updateRoom((cur) => cur.copyWith(phase: TogetherPhase.lostHost));
      emitNotice('Lost touch with the host');
      _setRate(1);
    }
    if (r.phase == TogetherPhase.live && _lastState != null) {
      _follow(_lastState!, fresh: false);
    }
  }

  Future<void> _guestHandle(
    String from,
    String type,
    Map<String, dynamic> msg,
  ) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    switch (type) {
      case 'pending':
        if (msg['to'] == _myId &&
            _roomKey == null &&
            (_hostKey == null || from == _hostKey)) {
          _hostKey = from;
          _startGuestClockPings();
          _updateRoom(
            (r) => r.copyWith(
              phase: TogetherPhase.waiting,
              hostName: msg['host']?.toString(),
            ),
          );
        }
        break;
      case 'admit':
        final ep = (msg['epoch'] as num?)?.toInt() ?? 0;
        if (msg['to'] == _myId &&
            (_hostKey == null || from == _hostKey) &&
            ep >= _epoch) {
          final k = await RoomKey.unwrap(
            msg['key']?.toString() ?? '',
            _privateKey,
            hexToBytes(from),
            code.tag,
          );
          if (k == null || _stopped) return;
          _hostKey = from;
          _roomKey = k;
          _epoch = ep;
          _startGuestClockPings();
          _updateRoom((r) {
            final nextPhase =
                (r.phase == TogetherPhase.waiting ||
                    r.phase == TogetherPhase.connecting)
                ? TogetherPhase.findingHost
                : r.phase;
            return r.copyWith(
              phase: nextPhase,
              hostName: msg['host']?.toString(),
            );
          });
        }
        break;
      case 'deny':
        if (msg['to'] == _myId && (_hostKey == null || from == _hostKey)) {
          final host = (msg['host']?.toString() ?? '').trim().isNotEmpty
              ? msg['host'].toString()
              : (roomNotifier.value?.hostName ?? 'The host');
          final removed = msg['removed'] == true;
          _updateRoom(
            (r) => r.copyWith(
              phase: TogetherPhase.ended,
              endedReason: removed
                  ? '$host removed you from the room'
                  : "$host didn't let you in",
            ),
          );
          stop(sayingGoodbye: false);
        }
        break;
      case 'state':
        final s = TogetherStateMsg.fromJson(msg);
        _hostKey ??= from;
        if (from != _hostKey) return;
        if ((_lastState?.seq ?? -1) >= s.seq) return;
        final isFirst = _lastState == null;
        final beforeIds = _lastState?.members.map((m) => m.id).toSet();
        _lastState = s;
        _lastStateAtMs = nowMs;

        final withMe = s.members.any((m) => m.id == _myId)
            ? s.members
            : [...s.members, TogetherMember(id: _myId, name: myName)];
        _updateRoom(
          (r) => r.copyWith(
            phase: TogetherPhase.live,
            hostName: s.host,
            members: withMe,
            open: s.open,
            track: s.track,
            clearTrack: s.track == null,
            hostPrivate: s.isPrivate,
          ),
        );
        if (isFirst) {
          _addChat(
            TogetherChatLine(
              sender: '',
              text: "You joined ${s.host}'s room",
              atMs: nowMs,
              system: true,
            ),
          );
        } else if (beforeIds != null) {
          for (final m in s.members) {
            if (!beforeIds.contains(m.id) && m.id != _myId) {
              _addChat(
                TogetherChatLine(
                  sender: '',
                  text: '${m.name} joined',
                  atMs: nowMs,
                  system: true,
                ),
              );
            }
          }
          final nowIds = s.members.map((m) => m.id).toSet();
          final previousMembers = roomNotifier.value?.members ?? const [];
          for (final m in previousMembers) {
            if (beforeIds.contains(m.id) &&
                !nowIds.contains(m.id) &&
                m.id != _myId) {
              _addChat(
                TogetherChatLine(
                  sender: '',
                  text: '${m.name} left',
                  atMs: nowMs,
                  system: true,
                ),
              );
            }
          }
        }
        _follow(s, fresh: true);
        break;
      case 'end':
        if (from == _hostKey) {
          _updateRoom(
            (r) => r.copyWith(
              phase: TogetherPhase.ended,
              endedReason: '${r.hostName ?? 'The host'} ended the room',
            ),
          );
          stop(sayingGoodbye: false);
        }
        break;
      case 'pong':
        if (from == _hostKey && msg['to'] == _myId) {
          final c = (msg['c'] as num?)?.toInt() ?? 0;
          final h = (msg['h'] as num?)?.toInt() ?? 0;
          final rtt = nowMs - c;
          if (rtt >= 0 && rtt <= 10000 && rtt <= _bestRttMs + 50) {
            if (rtt < _bestRttMs) _bestRttMs = rtt;
            _offsetMs = togetherClockOffsetMs(c, h, nowMs);
          }
        }
        break;
      case 'chat':
        final rawText = (msg['text'] ?? '').toString().trim();
        if (rawText.isEmpty) return;
        _addChat(
          TogetherChatLine(
            sender: _nameOf(from),
            text: rawText.length > 300 ? rawText.substring(0, 300) : rawText,
            atMs: nowMs,
            fromId: from,
          ),
        );
        break;
    }
  }

  void _follow(TogetherStateMsg s, {required bool fresh}) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs < _localUntilMs) {
      if (_agrees(s, nowMs)) {
        _localUntilMs = 0;
      } else {
        return;
      }
    }

    final track = s.track;
    if (track == null) {
      _setRate(1);
      if (s.isPrivate && handler.audioPlayer.playing && !_holding) {
        unawaited(handler.pauseRemote());
      }
      return;
    }

    final targetMs = togetherTargetPositionMs(s, nowMs, _offsetMs);
    final currentSongMap = handler.currentSong;
    final currentId = currentSongMap == null ? null : songYtid(currentSongMap);

    if (currentId != track.id) {
      if (_syncLoadPending || (!fresh && nowMs < _settleUntilMs)) return;
      _setRate(1);
      final startMs = s.playing ? targetMs + _seekLeadMs : targetMs;
      final startPos = Duration(milliseconds: startMs < 0 ? 0 : startMs);
      final queue = handler.queueSnapshot;
      final existingIdx = queue.indexWhere((song) => songYtid(song) == track.id);
      _syncLoadPending = true;
      if (existingIdx >= 0) {
        unawaited(
          handler
              .skipToQueueItemRemote(
                existingIdx,
                position: startPos,
                playWhenReady: s.playing && !_holding,
              )
              .whenComplete(() => _syncLoadPending = false),
        );
      } else {
        final songs = <Map>[
          track.toSongMap(),
          for (final nextTrack in s.next) nextTrack.toSongMap(),
        ];
        unawaited(
          handler
              .playTogetherPlaylist(
                songs,
                initialPosition: startPos,
                playWhenReady: s.playing && !_holding,
              )
              .whenComplete(() => _syncLoadPending = false),
        );
      }
      _settleUntilMs = nowMs + _settleMs;
      _measureSeek = s.playing;
      return;
    }

    // Same song: sync upcoming queue so next track starts cleanly in step.
    if (fresh) {
      final queue = handler.queueSnapshot;
      final curIdx = handler.currentQueueIndex;
      final afterIds = curIdx >= 0 && curIdx + 1 < queue.length
          ? queue.sublist(curIdx + 1).map(songYtid).whereType<String>().toList()
          : const <String>[];
      final targetIds = [for (final t in s.next) t.id];
      if (!listEquals(
        afterIds.take(targetIds.length).toList(),
        targetIds,
      )) {
        handler.replaceUpcomingForTogether([
          for (final t in s.next) t.toSongMap(),
        ]);
      }
    }

    if (_holding) {
      _setRate(1);
      return;
    }

    if (s.playing) {
      if (!handler.audioPlayer.playing) {
        unawaited(handler.playRemote());
      }
      if (handler.isBuffering || nowMs < _settleUntilMs) return;
      final currentPosMs = handler.currentPositionData.position.inMilliseconds;
      final drift = currentPosMs - targetMs;
      if (_measureSeek) {
        _measureSeek = false;
        _seekLeadMs = (_seekLeadMs - drift).clamp(0, 3000);
      }
      if (drift.abs() > _driftMs) {
        _setRate(1);
        final seekTarget = targetMs + _seekLeadMs;
        unawaited(
          handler.seekRemote(
            Duration(milliseconds: seekTarget < 0 ? 0 : seekTarget),
          ),
        );
        _settleUntilMs = nowMs + _settleMs;
        _measureSeek = true;
      } else if (drift.abs() > _inStepMs) {
        final norm = (drift / _nudgeFullMs).clamp(-1, 1).toDouble();
        _setRate(1 - (_maxNudge * norm));
      } else {
        _setRate(1);
      }
    } else {
      _setRate(1);
      if (handler.audioPlayer.playing) {
        unawaited(handler.pauseRemote());
      }
      final currentPosMs = handler.currentPositionData.position.inMilliseconds;
      if ((currentPosMs - s.posMs).abs() > 100) {
        unawaited(
          handler.seekRemote(
            Duration(milliseconds: s.posMs < 0 ? 0 : s.posMs),
          ),
        );
      }
    }
  }

  bool _agrees(TogetherStateMsg s, int nowMs) {
    final currentSongMap = handler.currentSong;
    final currentId = currentSongMap == null ? null : songYtid(currentSongMap);
    final posMs = handler.currentPositionData.position.inMilliseconds;
    return s.track?.id == currentId &&
        s.playing == handler.audioPlayer.playing &&
        (togetherTargetPositionMs(s, nowMs, _offsetMs) - posMs).abs() < 1500;
  }

  bool intercept(String action, {Duration? position}) {
    if (hosting) return false;
    final r = roomNotifier.value;
    if (r == null || r.phase != TogetherPhase.live) return false;
    final isPlayPause = action == 'play' || action == 'pause';

    if (r.open) {
      switch (action) {
        case 'play':
          unawaited(handler.playRemote());
          unawaited(_publishMsg({'t': 'ask', 'action': 'play'}));
          break;
        case 'pause':
          unawaited(handler.pauseRemote());
          unawaited(_publishMsg({'t': 'ask', 'action': 'pause'}));
          break;
        case 'next':
          unawaited(
            handler.skipToQueueItemRemote(handler.currentQueueIndex + 1),
          );
          unawaited(_publishMsg({'t': 'ask', 'action': 'next'}));
          break;
        case 'prev':
          if (handler.currentQueueIndex > 0) {
            unawaited(
              handler.skipToQueueItemRemote(handler.currentQueueIndex - 1),
            );
          }
          unawaited(_publishMsg({'t': 'ask', 'action': 'prev'}));
          break;
        case 'seek':
          final pos = position ?? Duration.zero;
          unawaited(handler.seekRemote(pos));
          unawaited(
            _publishMsg({'t': 'ask', 'action': 'seek', 'pos': pos.inMilliseconds}),
          );
          break;
      }
      _setRate(1);
      _localUntilMs = DateTime.now().millisecondsSinceEpoch + _localMs;
      return true;
    }

    if (isPlayPause) {
      _holding = !_holding;
      _updateRoom((cur) => cur.copyWith(holding: _holding));
      if (_holding) {
        unawaited(handler.pauseRemote());
        emitNotice('Paused for you. The room keeps playing.');
      } else {
        _settleUntilMs = 0;
        final state = _lastState;
        if (state != null) _follow(state, fresh: true);
      }
    } else {
      emitNotice('Only ${r.hostName ?? 'the host'} can change the song');
    }
    return true;
  }

  bool suggest(Map song, {required bool now}) {
    final track = TogetherTrack.fromSongMap(song);
    if (track == null) {
      emitNotice("Songs from your phone can't be shared to the room");
      return true;
    }
    if (hosting) {
      unawaited(handler.addToQueue(song));
      return true;
    }
    final r = roomNotifier.value;
    if (r == null || r.phase != TogetherPhase.live) return false;
    if (now && r.open) {
      unawaited(
        _publishMsg({'t': 'ask', 'action': 'now', 'track': track.toJson()}),
      );
      emitNotice('Playing "${track.title}" for everyone');
    } else if (now) {
      unawaited(
        _publishMsg({'t': 'ask', 'action': 'add', 'track': track.toJson()}),
      );
      emitNotice(
        'Added "${track.title}" to the queue. ${r.hostName ?? 'The host'} keeps control of playback',
      );
    } else {
      unawaited(
        _publishMsg({'t': 'ask', 'action': 'add', 'track': track.toJson()}),
      );
      emitNotice('Sent "${track.title}" to the room');
    }
    return true;
  }

  void say(String text) {
    final clean = text.trim();
    if (clean.isEmpty) return;
    final trimmed = clean.length > 300 ? clean.substring(0, 300) : clean;
    if (_roomKey == null) {
      emitNotice("You can chat once you're let in");
      return;
    }
    unawaited(_publishMsg({'t': 'chat', 'text': trimmed}));
    _addChat(
      TogetherChatLine(
        sender: myName,
        text: trimmed,
        atMs: DateTime.now().millisecondsSinceEpoch,
        mine: true,
        fromId: _myId,
      ),
    );
  }

  String _nameOf(String id) {
    if (hosting) return _members[id]?.name ?? 'Someone';
    for (final m in roomNotifier.value?.members ?? const <TogetherMember>[]) {
      if (m.id == id) return m.name;
    }
    return 'Someone';
  }
}
