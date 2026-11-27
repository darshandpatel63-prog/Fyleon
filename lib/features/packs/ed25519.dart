import 'dart:typed_data';

import 'package:crypto/crypto.dart';

// Ed25519 signature CHECK only (RFC 8032, section 5.1.7), pure Dart with BigInt. Used to make sure the Format Packs
// index really comes from the owner's build (the private key is a GitHub secret, the public key is in config/packs.json).
// Written from the RFC reference code; tested with the RFC 8032 test vectors (test/session19_test.dart).
// Not constant-time: fine, because it only VERIFIES public data and never touches a secret key.

final BigInt _p = (BigInt.one << 255) - BigInt.from(19);
final BigInt _l = (BigInt.one << 252) + BigInt.parse('27742317777372353535851937790883648493');
final BigInt _d = (BigInt.from(-121665) * _inv(BigInt.from(121666))) % _p;
final BigInt _sqrtM1 = BigInt.two.modPow((_p - BigInt.one) ~/ BigInt.from(4), _p);

BigInt _inv(BigInt x) => x.modPow(_p - BigInt.two, _p);

class _Pt {
  const _Pt(this.x, this.y, this.z, this.t);

  final BigInt x, y, z, t;
}

final _Pt _zero = _Pt(BigInt.zero, BigInt.one, BigInt.one, BigInt.zero);

BigInt? _recoverX(BigInt y, int sign) {
  if (y >= _p) return null;
  final x2 = ((y * y - BigInt.one) * _inv(_d * y * y + BigInt.one)) % _p;
  if (x2 == BigInt.zero) return sign == 1 ? null : BigInt.zero;
  var x = x2.modPow((_p + BigInt.from(3)) ~/ BigInt.from(8), _p);
  if ((x * x - x2) % _p != BigInt.zero) x = (x * _sqrtM1) % _p;
  if ((x * x - x2) % _p != BigInt.zero) return null;
  if ((x & BigInt.one).toInt() != sign) x = _p - x;
  return x;
}

final _Pt _g = () {
  final y = (BigInt.from(4) * _inv(BigInt.from(5))) % _p;
  final x = _recoverX(y, 0)!;
  return _Pt(x, y, BigInt.one, (x * y) % _p);
}();

BigInt _le(List<int> b) {
  var r = BigInt.zero;
  for (var i = b.length - 1; i >= 0; i--) {
    r = (r << 8) | BigInt.from(b[i]);
  }
  return r;
}

_Pt? _decompress(List<int> b) {
  if (b.length != 32) return null;
  var y = _le(b);
  final sign = (y >> 255).toInt();
  y = y & ((BigInt.one << 255) - BigInt.one);
  final x = _recoverX(y, sign);
  if (x == null) return null;
  return _Pt(x, y, BigInt.one, (x * y) % _p);
}

_Pt _add(_Pt p, _Pt q) {
  final a = ((p.y - p.x) * (q.y - q.x)) % _p;
  final b = ((p.y + p.x) * (q.y + q.x)) % _p;
  final c = (BigInt.two * p.t * q.t * _d) % _p;
  final d = (BigInt.two * p.z * q.z) % _p;
  final e = b - a, f = d - c, g = d + c, h = b + a;
  return _Pt((e * f) % _p, (g * h) % _p, (f * g) % _p, (e * h) % _p);
}

_Pt _mul(BigInt s, _Pt p) {
  var q = _zero;
  var base = p;
  var k = s;
  while (k > BigInt.zero) {
    if ((k & BigInt.one) == BigInt.one) q = _add(q, base);
    base = _add(base, base);
    k = k >> 1;
  }
  return q;
}

bool _equal(_Pt p, _Pt q) =>
    (p.x * q.z - q.x * p.z) % _p == BigInt.zero && (p.y * q.z - q.y * p.z) % _p == BigInt.zero;

/// true when [signature] (64 bytes) is a valid Ed25519 signature of [message] by [publicKey] (32 bytes).
bool ed25519Verify(List<int> publicKey, List<int> message, List<int> signature) {
  try {
    if (publicKey.length != 32 || signature.length != 64) return false;
    final a = _decompress(publicKey);
    final r = _decompress(signature.sublist(0, 32));
    if (a == null || r == null) return false;
    final s = _le(signature.sublist(32));
    if (s >= _l) return false;
    final digest = sha512.convert(Uint8List.fromList([...signature.sublist(0, 32), ...publicKey, ...message])).bytes;
    final h = _le(digest) % _l;
    return _equal(_mul(s, _g), _add(r, _mul(h, a)));
  } catch (_) {
    return false;
  }
}
