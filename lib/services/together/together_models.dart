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

import 'package:beatbox/services/together/room_code.dart';

enum TogetherPhase {
  connecting,
  findingHost,
  waiting,
  live,
  lostHost,
  ended,
}

enum TogetherControlAction {
  playPause,
  next,
  previous,
  seek,
}

class TogetherTrack {
  const TogetherTrack({
    required this.id,
    required this.title,
    required this.artist,
    this.thumb,
    this.highResImage,
    this.lowResImage,
    this.album,
    this.durationSec,
    this.source,
    this.permaUrl,
  });

  factory TogetherTrack.fromJson(Map<String, dynamic> json) => TogetherTrack(
    id: (json['id'] ?? '').toString(),
    title: (json['title'] ?? '').toString(),
    artist: (json['artist'] ?? '').toString(),
    thumb: json['thumb']?.toString(),
    highResImage: json['highResImage']?.toString(),
    lowResImage: json['lowResImage']?.toString(),
    album: json['album']?.toString(),
    durationSec: json['durationSec'] is int
        ? json['durationSec'] as int
        : int.tryParse(json['durationSec']?.toString() ?? ''),
    source: json['source']?.toString(),
    permaUrl: json['permaUrl']?.toString(),
  );

  static TogetherTrack? fromSongMap(Map? song) {
    if (song == null) return null;
    if (song['isLive'] == true) return null;
    final id = (song['ytid'] ?? song['id'] ?? '').toString().trim();
    if (id.isEmpty) return null;
    final audioPath = song['audioPath']?.toString() ?? '';
    // Pure local-only audio without online ID cannot be fetched by friends.
    if (id.startsWith('local:') ||
        (audioPath.isNotEmpty && id.startsWith('file_'))) {
      return null;
    }

    final thumb = (song['highResImage'] ?? song['image'] ?? song['lowResImage'])
        ?.toString();
    final rawDuration = song['duration'];
    final durationSec = rawDuration is int
        ? rawDuration
        : int.tryParse(rawDuration?.toString() ?? '');
    return TogetherTrack(
      id: id,
      title: (song['title'] ?? 'Unknown').toString(),
      artist: (song['artist'] ?? 'Unknown').toString(),
      thumb: thumb,
      highResImage: song['highResImage']?.toString() ?? thumb,
      lowResImage: song['lowResImage']?.toString() ?? thumb,
      album: (song['album'] ?? song['albumName'])?.toString(),
      durationSec: durationSec,
      source: song['source']?.toString(),
      permaUrl: (song['permaUrl'] ?? song['url'])?.toString(),
    );
  }

  final String id;
  final String title;
  final String artist;
  final String? thumb;
  final String? highResImage;
  final String? lowResImage;
  final String? album;
  final int? durationSec;
  final String? source;
  final String? permaUrl;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'artist': artist,
    if (thumb != null) 'thumb': thumb,
    if (highResImage != null) 'highResImage': highResImage,
    if (lowResImage != null) 'lowResImage': lowResImage,
    if (album != null) 'album': album,
    if (durationSec != null) 'durationSec': durationSec,
    if (source != null) 'source': source,
    if (permaUrl != null) 'permaUrl': permaUrl,
  };

  Map<String, dynamic> toSongMap() => <String, dynamic>{
    'ytid': id,
    'id': id,
    'title': title,
    'artist': artist,
    if (thumb != null) 'image': thumb,
    'lowResImage': lowResImage ?? thumb ?? '',
    'highResImage': highResImage ?? thumb ?? '',
    if (album != null) 'album': album,
    if (durationSec != null) 'duration': durationSec,
    'source': source ?? 'jiosaavn',
    if (permaUrl != null) 'permaUrl': permaUrl,
    'isLive': false,
  };
}

class TogetherMember {
  const TogetherMember({
    required this.id,
    required this.name,
    this.host = false,
  });

  factory TogetherMember.fromJson(Map<String, dynamic> json) => TogetherMember(
    id: (json['id'] ?? '').toString(),
    name: (json['name'] ?? 'Listener').toString(),
    host: json['host'] == true,
  );

  final String id;
  final String name;
  final bool host;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    if (host) 'host': true,
  };
}

class TogetherChatLine {
  const TogetherChatLine({
    required this.sender,
    required this.text,
    required this.atMs,
    this.mine = false,
    this.system = false,
    this.fromId = '',
  });

  final String sender;
  final String text;
  final int atMs;
  final bool mine;
  final bool system;
  final String fromId;
}

class TogetherRoom {
  const TogetherRoom({
    required this.code,
    required this.hosting,
    required this.myName,
    this.myId = '',
    this.phase = TogetherPhase.connecting,
    this.relays = 0,
    this.hostName,
    this.track,
    this.hostPrivate = false,
    this.holding = false,
    this.open = false,
    this.askToJoin = true,
    this.members = const [],
    this.requests = const [],
    this.chat = const [],
    this.endedReason,
  });

  final RoomCode code;
  final bool hosting;
  final String myName;
  final String myId;
  final TogetherPhase phase;
  final int relays;
  final String? hostName;
  final TogetherTrack? track;
  final bool hostPrivate;
  final bool holding;
  final bool open;
  final bool askToJoin;
  final List<TogetherMember> members;
  final List<TogetherMember> requests;
  final List<TogetherChatLine> chat;
  final String? endedReason;

  TogetherRoom copyWith({
    String? myId,
    TogetherPhase? phase,
    int? relays,
    String? hostName,
    TogetherTrack? track,
    bool clearTrack = false,
    bool? hostPrivate,
    bool? holding,
    bool? open,
    bool? askToJoin,
    List<TogetherMember>? members,
    List<TogetherMember>? requests,
    List<TogetherChatLine>? chat,
    String? endedReason,
  }) => TogetherRoom(
    code: code,
    hosting: hosting,
    myName: myName,
    myId: myId ?? this.myId,
    phase: phase ?? this.phase,
    relays: relays ?? this.relays,
    hostName: hostName ?? this.hostName,
    track: clearTrack ? null : (track ?? this.track),
    hostPrivate: hostPrivate ?? this.hostPrivate,
    holding: holding ?? this.holding,
    open: open ?? this.open,
    askToJoin: askToJoin ?? this.askToJoin,
    members: members ?? this.members,
    requests: requests ?? this.requests,
    chat: chat ?? this.chat,
    endedReason: endedReason ?? this.endedReason,
  );
}

class TogetherStateMsg {
  const TogetherStateMsg({
    required this.seq,
    required this.host,
    this.track,
    this.isPrivate = false,
    this.playing = false,
    this.posMs = 0,
    this.atMs = 0,
    this.next = const [],
    this.members = const [],
    this.open = false,
  });

  factory TogetherStateMsg.fromJson(Map<String, dynamic> json) => TogetherStateMsg(
    seq: (json['seq'] as num?)?.toInt() ?? 0,
    host: (json['host'] ?? 'Host').toString(),
    track: json['track'] is Map
        ? TogetherTrack.fromJson(Map<String, dynamic>.from(json['track'] as Map))
        : null,
    isPrivate: json['private'] == true,
    playing: json['playing'] == true,
    posMs: (json['pos'] as num?)?.toInt() ?? 0,
    atMs: (json['at'] as num?)?.toInt() ?? 0,
    next: json['next'] is List
        ? [
            for (final item in json['next'] as List)
              if (item is Map)
                TogetherTrack.fromJson(Map<String, dynamic>.from(item)),
          ]
        : const [],
    members: json['members'] is List
        ? [
            for (final item in json['members'] as List)
              if (item is Map)
                TogetherMember.fromJson(Map<String, dynamic>.from(item)),
          ]
        : const [],
    open: json['open'] == true,
  );

  final int seq;
  final String host;
  final TogetherTrack? track;
  final bool isPrivate;
  final bool playing;
  final int posMs;
  final int atMs;
  final List<TogetherTrack> next;
  final List<TogetherMember> members;
  final bool open;

  Map<String, dynamic> toJson() => <String, dynamic>{
    't': 'state',
    'seq': seq,
    'host': host,
    if (track != null) 'track': track!.toJson(),
    if (isPrivate) 'private': true,
    if (playing) 'playing': true,
    'pos': posMs,
    'at': atMs,
    if (next.isNotEmpty) 'next': [for (final t in next) t.toJson()],
    if (members.isNotEmpty) 'members': [for (final m in members) m.toJson()],
    if (open) 'open': true,
  };
}

/// Computes expected host playback position right now in milliseconds.
int togetherTargetPositionMs(
  TogetherStateMsg state,
  int localNowMs,
  int offsetMs,
) {
  if (!state.playing) return state.posMs;
  final delta = localNowMs + offsetMs - state.atMs;
  final raw = state.posMs + delta;
  return raw < 0 ? 0 : raw;
}

/// Estimates host clock lead over local clock from a Ping/Pong RTT sample.
int togetherClockOffsetMs(int sentAtMs, int hostAtMs, int receivedAtMs) =>
    hostAtMs - (sentAtMs + ((receivedAtMs - sentAtMs) ~/ 2));
