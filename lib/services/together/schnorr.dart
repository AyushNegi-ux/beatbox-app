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
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// BIP-340 Schnorr signatures and ECDH shared secrets over secp256k1
/// for serverless Nostr Listen Together rooms (ported from OpenTune Schnorr.kt).
class Schnorr {
  Schnorr._();

  static final BigInt _p = BigInt.parse(
    'FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEFFFFFC2F',
    radix: 16,
  );
  static final BigInt _n = BigInt.parse(
    'FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141',
    radix: 16,
  );
  static final BigInt _gx = BigInt.parse(
    '79BE667EF9DCBBAC55A06295CE870B07029BFCDB2DCE28D959F2815B16F81798',
    radix: 16,
  );
  static final BigInt _gy = BigInt.parse(
    '483ADA7726A3C4655DA4FBFC0E1108A8FD17B448A68554199C47D08FFB10D4B8',
    radix: 16,
  );
  static final BigInt _three = BigInt.from(3);
  static final BigInt _seven = BigInt.from(7);
  static final BigInt _four = BigInt.from(4);
  static final BigInt _eight = BigInt.from(8);
  static final Random _random = Random.secure();

  static final _Jac _g = _Jac(_gx, _gy, BigInt.one);
  static final _Jac _inf = _Jac(BigInt.one, BigInt.one, BigInt.zero);

  static List<List<_Jac>>? _gTableCache;
  static (BigInt key, _Affine pub)? _lastKey;

  static List<List<_Jac>> get _gTable {
    final existing = _gTableCache;
    if (existing != null) return existing;

    var base = _g;
    final table = List<List<_Jac>>.generate(64, (_) {
      final row = <_Jac>[];
      var acc = base;
      for (var j = 0; j < 15; j++) {
        row.add(acc);
        acc = _add(acc, base);
      }
      base = acc;
      return row.map((p) {
        final af = _affine(p)!;
        return _Jac(af.x, af.y, BigInt.one);
      }).toList();
    });
    _gTableCache = table;
    return table;
  }

  /// Precomputes the fixed-point G table so room messaging stays instant.
  static void warmUp() {
    _gTable.length;
  }

  static Uint8List newPrivateKey() {
    while (true) {
      final bytes = Uint8List.fromList(
        List<int>.generate(32, (_) => _random.nextInt(256)),
      );
      final d = _fromBytes(bytes);
      if (d > BigInt.zero && d < _n) return bytes;
    }
  }

  static Uint8List publicKey(Uint8List privateKey) {
    final d = _fromBytes(privateKey);
    return _bytes32(_publicPoint(d).x);
  }

  static Uint8List sign(Uint8List message, Uint8List privateKey) {
    if (message.length != 32) {
      throw ArgumentError('Message must be 32 bytes');
    }
    final d0 = _fromBytes(privateKey);
    if (d0 <= BigInt.zero || d0 >= _n) {
      throw ArgumentError('Invalid secp256k1 private key');
    }
    final aux = Uint8List.fromList(
      List<int>.generate(32, (_) => _random.nextInt(256)),
    );
    final pub = _publicPoint(d0);
    final d = pub.y.isOdd ? _n - d0 : d0;
    final px = _bytes32(pub.x);
    final auxTag = _fromBytes(_taggedHash('BIP0340/aux', [aux]));
    final t = _bytes32(d ^ auxTag);
    final k0 =
        _fromBytes(_taggedHash('BIP0340/nonce', [t, px, message])) % _n;
    if (k0 == BigInt.zero) {
      throw StateError('Zero nonce derived');
    }
    final r = _affine(_mulG(k0))!;
    final k = r.y.isOdd ? _n - k0 : k0;
    final rx = _bytes32(r.x);
    final e =
        _fromBytes(_taggedHash('BIP0340/challenge', [rx, px, message])) % _n;
    final sBytes = _bytes32((k + (e * d)) % _n);
    return Uint8List.fromList([...rx, ...sBytes]);
  }

  /// ECDH shared secret using 32-byte x-only public key.
  static Uint8List? sharedSecret(Uint8List privateKey, Uint8List publicKey) {
    if (publicKey.length != 32) return null;
    final pt = _liftX(_fromBytes(publicKey));
    if (pt == null) return null;
    final d = _fromBytes(privateKey);
    if (d <= BigInt.zero || d >= _n) return null;
    final shared = _affine(_mul(_Jac(pt.x, pt.y, BigInt.one), d));
    if (shared == null) return null;
    return _bytes32(shared.x);
  }

  static bool verify(
    Uint8List message,
    Uint8List publicKey,
    Uint8List signature,
  ) {
    if (message.length != 32 ||
        publicKey.length != 32 ||
        signature.length != 64) {
      return false;
    }
    final pt = _liftX(_fromBytes(publicKey));
    if (pt == null) return false;
    final r = _fromBytes(signature.sublist(0, 32));
    final s = _fromBytes(signature.sublist(32, 64));
    if (r >= _p || s >= _n) return false;
    final e =
        _fromBytes(
          _taggedHash(
            'BIP0340/challenge',
            [signature.sublist(0, 32), publicKey, message],
          ),
        ) %
        _n;
    final negE = e == BigInt.zero ? BigInt.zero : _n - e;
    final pJac = _Jac(pt.x, pt.y, BigInt.one);
    final point = _affine(_add(_mulG(s), _mul(pJac, negE)));
    if (point == null || point.y.isOdd) return false;
    return point.x == r;
  }

  static _Affine _publicPoint(BigInt d) {
    final cached = _lastKey;
    if (cached != null && cached.$1 == d) return cached.$2;
    final pub = _affine(_mulG(d))!;
    _lastKey = (d, pub);
    return pub;
  }

  static _Jac _double(_Jac a) {
    if (a.infinite || a.y == BigInt.zero) return _inf;
    final ysq = (a.y * a.y) % _p;
    final s = (_four * a.x * ysq) % _p;
    final m = (_three * a.x * a.x) % _p;
    final x = ((m * m) - (s << 1)) % _p;
    final y = ((m * (s - x)) - (_eight * ysq * ysq)) % _p;
    final z = ((a.y * a.z) << 1) % _p;
    return _Jac(x, y, z);
  }

  static _Jac _add(_Jac a, _Jac b) {
    if (a.infinite) return b;
    if (b.infinite) return a;
    final bAffine = b.z == BigInt.one;
    final z1z1 = (a.z * a.z) % _p;
    final z2z2 = bAffine ? BigInt.one : (b.z * b.z) % _p;
    final u1 = bAffine ? a.x : (a.x * z2z2) % _p;
    final u2 = (b.x * z1z1) % _p;
    final s1 = bAffine ? a.y : (a.y * b.z * z2z2) % _p;
    final s2 = (b.y * a.z * z1z1) % _p;
    if (u1 == u2) return s1 == s2 ? _double(a) : _inf;
    final h = (u2 - u1) % _p;
    final r = (s2 - s1) % _p;
    final hh = (h * h) % _p;
    final hhh = (h * hh) % _p;
    final v = (u1 * hh) % _p;
    final x = ((r * r) - hhh - (v << 1)) % _p;
    final y = ((r * (v - x)) - (s1 * hhh)) % _p;
    final z = (a.z * b.z * h) % _p;
    return _Jac(x, y, z);
  }

  static _Jac _mul(_Jac p, BigInt k) {
    var r = _inf;
    var q = p;
    final bits = k.bitLength;
    for (var i = 0; i < bits; i++) {
      if ((k & (BigInt.one << i)) != BigInt.zero) {
        r = _add(r, q);
      }
      q = _double(q);
    }
    return r;
  }

  static _Jac _mulG(BigInt k) {
    final table = _gTable;
    var r = _inf;
    for (var i = 0; i < 64; i++) {
      final nibble = ((k >> (4 * i)) & BigInt.from(0xF)).toInt();
      if (nibble != 0) {
        r = _add(r, table[i][nibble - 1]);
      }
    }
    return r;
  }

  static _Affine? _affine(_Jac p) {
    if (p.infinite) return null;
    final zi = p.z.modInverse(_p);
    final zi2 = (zi * zi) % _p;
    return _Affine((p.x * zi2) % _p, (p.y * zi2 * zi) % _p);
  }

  static _Affine? _liftX(BigInt x) {
    if (x >= _p) return null;
    final c = (x.modPow(_three, _p) + _seven) % _p;
    final y = c.modPow((_p + BigInt.one) >> 2, _p);
    if ((y * y) % _p != c) return null;
    return _Affine(x, y.isOdd ? _p - y : y);
  }

  static BigInt _fromBytes(List<int> bytes) {
    var acc = BigInt.zero;
    for (final b in bytes) {
      acc = (acc << 8) | BigInt.from(b);
    }
    return acc;
  }

  static Uint8List _bytes32(BigInt value) {
    var v = value;
    final out = Uint8List(32);
    for (var i = 31; i >= 0; i--) {
      out[i] = (v & BigInt.from(0xff)).toInt();
      v = v >> 8;
    }
    return out;
  }

  static Uint8List _taggedHash(String tag, List<List<int>> parts) {
    final tagDigest = sha256.convert(utf8.encode(tag)).bytes;
    final buffer = BytesBuilder()
      ..add(tagDigest)
      ..add(tagDigest);
    for (final part in parts) {
      buffer.add(part);
    }
    return Uint8List.fromList(sha256.convert(buffer.takeBytes()).bytes);
  }
}

class _Jac {
  const _Jac(this.x, this.y, this.z);

  final BigInt x;
  final BigInt y;
  final BigInt z;

  bool get infinite => z == BigInt.zero;
}

class _Affine {
  const _Affine(this.x, this.y);

  final BigInt x;
  final BigInt y;
}
