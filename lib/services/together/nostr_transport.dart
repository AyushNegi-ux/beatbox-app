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
import 'dart:io';

import 'package:beatbox/services/together/room_code.dart';
import 'package:beatbox/services/together/schnorr.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

/// NIP-01 Nostr event container with BIP-340 Schnorr signing and verification.
class NostrEvent {
  const NostrEvent({
    required this.id,
    required this.pubkey,
    required this.createdAt,
    required this.kind,
    required this.tags,
    required this.content,
    required this.sig,
  });

  final String id;
  final String pubkey;
  final int createdAt;
  final int kind;
  final List<List<String>> tags;
  final String content;
  final String sig;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'pubkey': pubkey,
    'created_at': createdAt,
    'kind': kind,
    'tags': tags,
    'content': content,
    'sig': sig,
  };

  static NostrEvent signed({
    required Uint8List privateKey,
    required int kind,
    required List<List<String>> tags,
    required String content,
    int? createdAt,
  }) {
    final ts = createdAt ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final pubBytes = Schnorr.publicKey(privateKey);
    final pubHex = bytesToHex(pubBytes);
    final serialized = _serializeForId(pubHex, ts, kind, tags, content);
    final digest = Uint8List.fromList(
      sha256.convert(utf8.encode(serialized)).bytes,
    );
    final sigHex = bytesToHex(Schnorr.sign(digest, privateKey));
    return NostrEvent(
      id: bytesToHex(digest),
      pubkey: pubHex,
      createdAt: ts,
      kind: kind,
      tags: tags,
      content: content,
      sig: sigHex,
    );
  }

  static NostrEvent? parse(Map<String, dynamic> map) {
    try {
      final id = map['id']?.toString();
      final pubkey = map['pubkey']?.toString();
      final createdAt = map['created_at'] is int
          ? map['created_at'] as int
          : int.tryParse(map['created_at']?.toString() ?? '');
      final kind = map['kind'] is int
          ? map['kind'] as int
          : int.tryParse(map['kind']?.toString() ?? '');
      final rawTags = map['tags'];
      final content = map['content']?.toString();
      final sig = map['sig']?.toString();
      if (id == null ||
          pubkey == null ||
          createdAt == null ||
          kind == null ||
          rawTags is! List ||
          content == null ||
          sig == null) {
        return null;
      }

      final parsedTags = <List<String>>[
        for (final t in rawTags)
          if (t is List) [for (final item in t) item.toString()],
      ];
      return NostrEvent(
        id: id,
        pubkey: pubkey,
        createdAt: createdAt,
        kind: kind,
        tags: parsedTags,
        content: content,
        sig: sig,
      );
    } catch (_) {
      return null;
    }
  }

  bool verifySignature() {
    try {
      if (id.length != 64 || pubkey.length != 64 || sig.length != 128) {
        return false;
      }
      final expectedIdBytes = sha256
          .convert(utf8.encode(_serializeForId(pubkey, createdAt, kind, tags, content)))
          .bytes;
      if (bytesToHex(expectedIdBytes) != id) return false;
      return Schnorr.verify(
        Uint8List.fromList(expectedIdBytes),
        hexToBytes(pubkey),
        hexToBytes(sig),
      );
    } catch (_) {
      return false;
    }
  }

  static String _serializeForId(
    String pubkey,
    int createdAt,
    int kind,
    List<List<String>> tags,
    String content,
  ) => jsonEncode([0, pubkey, createdAt, kind, tags, content]);
}

/// Persistent multi-relay WebSocket client ported from OpenTune's `RelayPool`.
class RelayPool {
  RelayPool({
    required this.urls,
    required this.filter,
  });

  static const String _subId = 'room';
  static const int _maxSeenIds = 2000;

  final List<String> urls;
  final Map<String, dynamic> filter;

  final Map<String, WebSocket> _sockets = {};
  final Set<String> _openUrls = {};
  final LinkedHashMap<String, bool> _seenIds = LinkedHashMap<String, bool>();
  final StreamController<NostrEvent> _eventsController =
      StreamController<NostrEvent>.broadcast();

  final ValueNotifier<int> connectedCount = ValueNotifier<int>(0);
  Stream<NostrEvent> get events => _eventsController.stream;

  bool _closed = false;
  final List<Completer<void>> _wakeupCompleters = [];

  void start() {
    _closed = false;
    for (final url in urls) {
      unawaited(_keepConnected(url));
    }
  }

  Future<void> _keepConnected(String url) async {
    var backoffMs = 2000;
    while (!_closed) {
      WebSocket? ws;
      try {
        ws = await WebSocket.connect(url).timeout(const Duration(seconds: 8));
        if (_closed) {
          await ws.close();
          break;
        }
        ws.pingInterval = const Duration(seconds: 25);
        _sockets[url] = ws;
        _openUrls.add(url);
        connectedCount.value = _openUrls.length;
        backoffMs = 2000;

        ws.add(jsonEncode(['REQ', _subId, filter]));

        final done = Completer<void>();
        final sub = ws.listen(
          (dynamic data) {
            if (data is String) _handleFrame(data);
          },
          onError: (Object _) {
            if (!done.isCompleted) done.complete();
          },
          onDone: () {
            if (!done.isCompleted) done.complete();
          },
          cancelOnError: true,
        );
        await done.future;
        await sub.cancel();
      } catch (_) {
        // Relay unavailable or timed out; reconnect with backoff.
      } finally {
        _sockets.remove(url);
        if (_openUrls.remove(url)) {
          connectedCount.value = _openUrls.length;
        }
        try {
          await ws?.close();
        } catch (_) {}
      }

      if (_closed) break;
      final woken = await _waitOrWakeup(Duration(milliseconds: backoffMs));
      backoffMs = woken ? 2000 : (backoffMs * 2).clamp(2000, 60000);
    }
  }

  Future<bool> _waitOrWakeup(Duration delay) async {
    final c = Completer<void>();
    _wakeupCompleters.add(c);
    final timer = Timer(delay, () {
      if (!c.isCompleted) c.complete();
    });
    await c.future;
    final wasWoken = timer.isActive;
    timer.cancel();
    _wakeupCompleters.remove(c);
    return wasWoken;
  }

  void _handleFrame(String text) {
    try {
      final decoded = jsonDecode(text);
      if (decoded is! List || decoded.isEmpty) return;
      if (decoded[0] == 'EVENT' && decoded.length >= 3 && decoded[2] is Map) {
        final rawMap = Map<String, dynamic>.from(decoded[2] as Map);
        final event = NostrEvent.parse(rawMap);
        if (event == null || !event.verifySignature()) return;
        if (_seenIds.containsKey(event.id)) return;
        _seenIds[event.id] = true;
        if (_seenIds.length > _maxSeenIds) {
          _seenIds.remove(_seenIds.keys.first);
        }
        if (!_eventsController.isClosed) {
          _eventsController.add(event);
        }
      }
    } catch (_) {}
  }

  bool publish(NostrEvent event) {
    if (_closed) return false;
    _seenIds[event.id] = true;
    final frame = jsonEncode(['EVENT', event.toJson()]);
    var sent = 0;
    for (final url in _openUrls.toList()) {
      final ws = _sockets[url];
      if (ws == null) continue;
      try {
        ws.add(frame);
        sent++;
      } catch (_) {}
    }
    return sent > 0;
  }

  void wake() {
    for (final c in _wakeupCompleters.toList()) {
      if (!c.isCompleted) c.complete();
    }
  }

  Future<void> close() async {
    _closed = true;
    wake();
    for (final ws in _sockets.values.toList()) {
      try {
        await ws.close();
      } catch (_) {}
    }
    _sockets.clear();
    _openUrls.clear();
    connectedCount.value = 0;
    await _eventsController.close();
  }
}
