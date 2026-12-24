/// Pure-Dart Ed25519 (RFC 8032) sign + verify, no dependencies.
///
/// The app only *verifies* licence keys against an embedded public key.
/// Signing exists for the offline key-issuing tool (tools/licence_keygen.dart)
/// that Smith runs himself; the private seed never ships in the app or repo.
///
/// Implementation: extended twisted-Edwards coordinates (a = -1) over
/// BigInt field arithmetic, so it behaves identically on native and web.
/// Verified against RFC 8032 test vectors in test/licence_test.dart.
/// Not constant-time — acceptable here: verification uses only public data,
/// and signing happens offline on Smith's own machine.
library;

import 'sha512.dart';

final _p = (BigInt.one << 255) - BigInt.from(19);
final _l =
    (BigInt.one << 252) +
    BigInt.parse('27742317777372353535851937790883648493');
final _d = _mod(-BigInt.from(121665) * BigInt.from(121666).modInverse(_p));
final _i = BigInt.two.modPow((_p - BigInt.one) ~/ BigInt.from(4), _p);

BigInt _mod(BigInt x) {
  final r = x % _p;
  return r < BigInt.zero ? r + _p : r;
}

/// Extended coordinates (X, Y, T, Z) with x = X/Z, y = Y/Z, T = XY/Z.
class _Point {
  final BigInt x, y, t, z;
  const _Point(this.x, this.y, this.t, this.z);
}

final _identity = _Point(BigInt.zero, BigInt.one, BigInt.zero, BigInt.one);

_Point _add(_Point p1, _Point p2) {
  final a = _mod((p1.y - p1.x) * (p2.y - p2.x));
  final b = _mod((p1.y + p1.x) * (p2.y + p2.x));
  final c = _mod(BigInt.two * _d * p1.t * p2.t);
  final d = _mod(BigInt.two * p1.z * p2.z);
  final e = _mod(b - a);
  final f = _mod(d - c);
  final g = _mod(d + c);
  final h = _mod(b + a);
  return _Point(_mod(e * f), _mod(g * h), _mod(e * h), _mod(f * g));
}

_Point _double(_Point p1) {
  final a = _mod(p1.x * p1.x);
  final b = _mod(p1.y * p1.y);
  final c = _mod(BigInt.two * p1.z * p1.z);
  final d = _mod(-a);
  final e = _mod((p1.x + p1.y) * (p1.x + p1.y) - a - b);
  final g = _mod(d + b);
  final f = _mod(g - c);
  final h = _mod(d - b);
  return _Point(_mod(e * f), _mod(g * h), _mod(e * h), _mod(f * g));
}

_Point _scalarMult(_Point point, BigInt scalar) {
  var result = _identity;
  var addend = point;
  var s = scalar;
  while (s > BigInt.zero) {
    if (s & BigInt.one == BigInt.one) result = _add(result, addend);
    addend = _double(addend);
    s >>= 1;
  }
  return result;
}

BigInt _decodeInt(List<int> bytes) {
  var v = BigInt.zero;
  for (var i = bytes.length - 1; i >= 0; i--) {
    v = (v << 8) | BigInt.from(bytes[i] & 0xff);
  }
  return v;
}

List<int> _encodeInt(BigInt v, int length) {
  final out = <int>[];
  var x = v;
  for (var i = 0; i < length; i++) {
    out.add((x & BigInt.from(0xff)).toInt());
    x >>= 8;
  }
  return out;
}

/// Recover x from y (RFC 8032 §5.1.3). Returns null if no square root.
BigInt? _recoverX(BigInt y, int signBit) {
  final xx = _mod(
    (y * y - BigInt.one) * (_d * y * y + BigInt.one).modInverse(_p),
  );
  var x = xx.modPow((_p + BigInt.from(3)) ~/ BigInt.from(8), _p);
  if (_mod(x * x - xx) != BigInt.zero) {
    x = _mod(x * _i);
  }
  if (_mod(x * x - xx) != BigInt.zero) return null;
  if (x == BigInt.zero && signBit == 1) return null;
  if ((x & BigInt.one).toInt() != signBit) x = _p - x;
  return x;
}

_Point? _decodePoint(List<int> bytes) {
  if (bytes.length != 32) return null;
  final signBit = (bytes[31] >> 7) & 1;
  final masked = List<int>.of(bytes);
  masked[31] &= 0x7f;
  final y = _decodeInt(masked);
  if (y >= _p) return null;
  final x = _recoverX(y, signBit);
  if (x == null) return null;
  return _Point(x, y, _mod(x * y), BigInt.one);
}

List<int> _encodePoint(_Point point) {
  final zInv = point.z.modInverse(_p);
  final x = _mod(point.x * zInv);
  final y = _mod(point.y * zInv);
  final bytes = _encodeInt(y, 32);
  if (x & BigInt.one == BigInt.one) bytes[31] |= 0x80;
  return bytes;
}

_Point get _basePoint {
  final by = _mod(BigInt.from(4) * BigInt.from(5).modInverse(_p));
  final bx = _recoverX(by, 0)!;
  return _Point(bx, by, _mod(bx * by), BigInt.one);
}

bool _pointsEqual(_Point a, _Point b) =>
    _mod(a.x * b.z - b.x * a.z) == BigInt.zero &&
    _mod(a.y * b.z - b.y * a.z) == BigInt.zero;

BigInt _hashToScalar(List<int> bytes) => _decodeInt(sha512(bytes)) % _l;

/// Public key (32 bytes) for a 32-byte private [seed].
List<int> ed25519PublicKey(List<int> seed) {
  final h = sha512(seed);
  final a = _clamp(h.sublist(0, 32));
  return _encodePoint(_scalarMult(_basePoint, a));
}

BigInt _clamp(List<int> h32) {
  final bytes = List<int>.of(h32);
  bytes[0] &= 248;
  bytes[31] &= 63;
  bytes[31] |= 64;
  return _decodeInt(bytes);
}

/// Ed25519 signature (64 bytes) of [message] under private [seed] (32 bytes).
/// Used only by the offline issuing tool, never with a shipped secret.
List<int> ed25519Sign(List<int> seed, List<int> message) {
  final h = sha512(seed);
  final a = _clamp(h.sublist(0, 32));
  final publicKey = _encodePoint(_scalarMult(_basePoint, a));
  final r = _hashToScalar([...h.sublist(32, 64), ...message]);
  final rEncoded = _encodePoint(_scalarMult(_basePoint, r));
  final k = _hashToScalar([...rEncoded, ...publicKey, ...message]);
  final s = (r + k * a) % _l;
  return [...rEncoded, ..._encodeInt(s, 32)];
}

/// Verify [signature] (64 bytes) of [message] under [publicKey] (32 bytes).
/// Checks the cofactored-less RFC equation [S]B = R + [H(R,A,M)]A.
bool ed25519Verify(
  List<int> publicKey,
  List<int> message,
  List<int> signature,
) {
  if (publicKey.length != 32 || signature.length != 64) return false;
  final aPoint = _decodePoint(publicKey);
  final rPoint = _decodePoint(signature.sublist(0, 32));
  if (aPoint == null || rPoint == null) return false;
  final s = _decodeInt(signature.sublist(32, 64));
  if (s >= _l) return false;
  final k = _hashToScalar([
    ...signature.sublist(0, 32),
    ...publicKey,
    ...message,
  ]);
  final left = _scalarMult(_basePoint, s);
  final right = _add(rPoint, _scalarMult(aPoint, k));
  return _pointsEqual(left, right);
}
