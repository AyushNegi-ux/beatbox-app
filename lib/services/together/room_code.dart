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

import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:beatbox/services/together/schnorr.dart';
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' hide Hmac;

/// 12-character Listen Together room code (`XXXX-XXXX-XXXX`) and E2E AES-256-GCM helpers
/// ported from OpenTune's `RoomCode.kt`.
class RoomCode {
  RoomCode._(this.raw);

  static const String alphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
  static const int codeLength = 12;
  static const String inviteScheme = 'beatbox';
  static final AesGcm _aesGcm = AesGcm.with256bits();
  static final Random _random = Random.secure();

  final String raw;
  List<int>? _lobbyKeyBytes;

  String get pretty =>
      '${raw.substring(0, 4)}-${raw.substring(4, 8)}-${raw.substring(8, 12)}';

  /// Public Nostr relay `#t` filter tag (first 8 hex chars of `SHA-256("room:$raw")`).
  String get tag {
    final digest = sha256.convert(utf8.encode('room:$raw')).toString();
    return digest.substring(0, 8);
  }

  /// Deep link URI for invites (`beatbox://together/XXXX-XXXX-XXXX`).
  String get inviteUri => '$inviteScheme://together/$pretty';

  Future<List<int>> _lobbyKey() async {
    final cached = _lobbyKeyBytes;
    if (cached != null) return cached;
    final code = raw;
    final roomTag = tag;
    final derived = await Isolate.run(
      () => _pbkdf2HmacSha256(
        utf8.encode(code),
        utf8.encode('opentune/together/lobby/$roomTag'),
        40000,
        32,
      ),
    );
    _lobbyKeyBytes = derived;
    return derived;
  }

  Future<String> seal(String plain) async {
    final key = await _lobbyKey();
    return _gcmSeal(key, tag, plain);
  }

  Future<String?> open(String sealed) async {
    final key = await _lobbyKey();
    return _gcmOpen(key, tag, sealed);
  }

  static RoomCode generate() {
    final chars = List<String>.generate(
      codeLength,
      (_) => alphabet[_random.nextInt(alphabet.length)],
    );
    return RoomCode._(chars.join());
  }

  static RoomCode? parse(String? text) {
    if (text == null) return null;
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;

    // Extract code from invite links or plain formatted text.
    final fromText = findInText(trimmed);
    if (fromText != null) return fromText;

    final cleaned = trimmed
        .toUpperCase()
        .replaceAll('-', '')
        .replaceAll(' ', '');
    if (cleaned.length != codeLength) return null;
    for (var i = 0; i < cleaned.length; i++) {
      if (!alphabet.contains(cleaned[i])) return null;
    }
    return RoomCode._(cleaned);
  }

  static RoomCode? findInText(String text) {
    final pattern = RegExp(
      '([$alphabet]{4})[- ]?([$alphabet]{4})[- ]?([$alphabet]{4})',
      caseSensitive: false,
    );
    final match = pattern.firstMatch(text);
    if (match == null) return null;
    final combined =
        '${match.group(1)}${match.group(2)}${match.group(3)}'.toUpperCase();
    for (var i = 0; i < combined.length; i++) {
      if (!alphabet.contains(combined[i])) return null;
    }
    return RoomCode._(combined);
  }

  /// Sanitizes user-entered room characters, mirroring OpenTune's `CodeEntry`.
  static ({String raw, bool rejected}) sanitizeEntry(
    String previousRaw,
    String input,
  ) {
    final found = findInText(input);
    if (found != null) return (raw: found.raw, rejected: false);

    final buffer = StringBuffer();
    var rejected = false;
    final upper = input.toUpperCase();
    for (var i = 0; i < upper.length; i++) {
      final ch = upper[i];
      if (ch == '-' || ch == ' ') continue;
      if (alphabet.contains(ch)) {
        if (buffer.length < codeLength) buffer.write(ch);
      } else {
        rejected = true;
      }
    }
    final cleaned = buffer.toString();
    return (raw: cleaned, rejected: rejected && cleaned == previousRaw);
  }

  @override
  bool operator ==(Object other) => other is RoomCode && other.raw == raw;

  @override
  int get hashCode => raw.hashCode;

  @override
  String toString() => pretty;
}

/// Per-room symmetric AES-256 key issued by the host when admitting guests.
class RoomKey {
  RoomKey._(this.bytes, this._tag);

  factory RoomKey.random(String tag) {
    final rng = Random.secure();
    final key = Uint8List.fromList(
      List<int>.generate(32, (_) => rng.nextInt(256)),
    );
    return RoomKey._(key, tag);
  }

  final Uint8List bytes;
  final String _tag;

  Future<String> seal(String plain) => _gcmSeal(bytes, _tag, plain);

  Future<String?> open(String sealed) => _gcmOpen(bytes, _tag, sealed);

  Future<String?> wrapFor(
    Uint8List myPrivateKey,
    Uint8List theirPublicKey,
  ) async {
    final shared = Schnorr.sharedSecret(myPrivateKey, theirPublicKey);
    if (shared == null) return null;
    final admitKey = _admitKey(shared);
    return _gcmSeal(admitKey, _tag, base64Encode(bytes));
  }

  static Future<RoomKey?> unwrap(
    String wrapped,
    Uint8List myPrivateKey,
    Uint8List theirPublicKey,
    String tag,
  ) async {
    final shared = Schnorr.sharedSecret(myPrivateKey, theirPublicKey);
    if (shared == null) return null;
    final plain = await _gcmOpen(_admitKey(shared), tag, wrapped);
    if (plain == null) return null;
    try {
      final keyBytes = base64Decode(plain);
      if (keyBytes.length != 32) return null;
      return RoomKey._(Uint8List.fromList(keyBytes), tag);
    } catch (_) {
      return null;
    }
  }

  static List<int> _admitKey(Uint8List shared) {
    final prefix = utf8.encode('opentune/together/admit');
    return sha256.convert([...prefix, ...shared]).bytes;
  }
}

Future<String> _gcmSeal(List<int> keyBytes, String tag, String plain) async {
  final box = await RoomCode._aesGcm.encrypt(
    utf8.encode(plain),
    secretKey: SecretKey(keyBytes),
    aad: utf8.encode(tag),
  );
  final combined = Uint8List.fromList([
    ...box.nonce,
    ...box.cipherText,
    ...box.mac.bytes,
  ]);
  return base64Encode(combined);
}

Future<String?> _gcmOpen(List<int> keyBytes, String tag, String sealed) async {
  try {
    final raw = base64Decode(sealed);
    if (raw.length < 12 + 16) return null;
    final nonce = raw.sublist(0, 12);
    final cipherEnd = raw.length - 16;
    final cipherText = raw.sublist(12, cipherEnd);
    final mac = Mac(raw.sublist(cipherEnd));
    final clear = await RoomCode._aesGcm.decrypt(
      SecretBox(cipherText, nonce: nonce, mac: mac),
      secretKey: SecretKey(keyBytes),
      aad: utf8.encode(tag),
    );
    return utf8.decode(clear);
  } catch (_) {
    return null;
  }
}

Uint8List _pbkdf2HmacSha256(
  List<int> password,
  List<int> salt,
  int iterations,
  int keyLength,
) {
  final hmac = Hmac(sha256, password);
  const hashLen = 32;
  final blockCount = (keyLength + hashLen - 1) ~/ hashLen;
  final result = BytesBuilder();

  for (var block = 1; block <= blockCount; block++) {
    final intBytes = Uint8List(4)
      ..[0] = (block >> 24) & 0xff
      ..[1] = (block >> 16) & 0xff
      ..[2] = (block >> 8) & 0xff
      ..[3] = block & 0xff;
    var u = Uint8List.fromList(hmac.convert([...salt, ...intBytes]).bytes);
    final t = Uint8List.fromList(u);

    for (var i = 1; i < iterations; i++) {
      u = Uint8List.fromList(hmac.convert(u).bytes);
      for (var j = 0; j < hashLen; j++) {
        t[j] ^= u[j];
      }
    }
    result.add(t);
  }
  return Uint8List.fromList(result.takeBytes().sublist(0, keyLength));
}

String bytesToHex(List<int> bytes) {
  final buffer = StringBuffer();
  for (final b in bytes) {
    buffer.write(b.toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

Uint8List hexToBytes(String hex) {
  final clean = hex.trim();
  if (clean.length.isOdd) {
    throw const FormatException('Hex string must have even length');
  }
  final out = Uint8List(clean.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}
