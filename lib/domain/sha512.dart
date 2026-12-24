/// Pure-Dart SHA-512 (FIPS 180-4), no dependencies.
///
/// Needed for Ed25519 licence verification without adding a crypto package
/// (offline app; keep the dependency list at Flutter SDK + path_provider).
/// Words are [BigInt] masked to 64 bits so results are identical on native
/// and web (where Dart ints are not 64-bit). The K/H constants are derived
/// from prime roots at first use instead of embedding a memorised table:
///   H[i] = frac(sqrt(prime[i]))  * 2^64, i < 8
///   K[i] = frac(cbrt(prime[i]))  * 2^64, i < 80
/// Verified against the FIPS "abc" / empty-string test vectors in test/.
library;

final _mask = (BigInt.one << 64) - BigInt.one;

List<int> _firstPrimes(int n) {
  final primes = <int>[];
  var candidate = 2;
  while (primes.length < n) {
    var isPrime = true;
    for (final p in primes) {
      if (p * p > candidate) break;
      if (candidate % p == 0) {
        isPrime = false;
        break;
      }
    }
    if (isPrime) primes.add(candidate);
    candidate++;
  }
  return primes;
}

/// floor(sqrt(x)) for BigInt x >= 0 (Newton).
BigInt _isqrt(BigInt x) {
  if (x < BigInt.two) return x;
  var y = BigInt.one << ((x.bitLength + 1) ~/ 2);
  while (true) {
    final next = (y + x ~/ y) >> 1;
    if (next >= y) return y;
    y = next;
  }
}

/// floor(cbrt(x)) for BigInt x >= 0 (Newton from above).
BigInt _icbrt(BigInt x) {
  if (x < BigInt.two) return x;
  var y = BigInt.one << ((x.bitLength + 2) ~/ 3 + 1);
  while (true) {
    final next = (y * BigInt.two + x ~/ (y * y)) ~/ BigInt.from(3);
    if (next >= y) {
      // Newton may stop one above the floor; adjust down.
      while (y * y * y > x) {
        y -= BigInt.one;
      }
      return y;
    }
    y = next;
  }
}

List<BigInt>? _h0;
List<BigInt>? _k;

void _initConstants() {
  if (_k != null) return;
  final primes = _firstPrimes(80);
  _h0 = [
    for (var i = 0; i < 8; i++) _isqrt(BigInt.from(primes[i]) << 128) & _mask,
  ];
  _k = [
    for (var i = 0; i < 80; i++) _icbrt(BigInt.from(primes[i]) << 192) & _mask,
  ];
}

BigInt _rotr(BigInt x, int n) => ((x >> n) | (x << (64 - n))) & _mask;

/// SHA-512 digest of [message] as 64 bytes.
List<int> sha512(List<int> message) {
  _initConstants();
  final h = List<BigInt>.of(_h0!);
  final k = _k!;

  // Padding: 0x80, zeros, 128-bit big-endian bit length.
  final bitLength = message.length * 8;
  final padded = List<int>.of(message)..add(0x80);
  while (padded.length % 128 != 112) {
    padded.add(0);
  }
  for (var i = 15; i >= 0; i--) {
    padded.add((bitLength >> (8 * i)) & 0xff);
  }

  final w = List<BigInt>.filled(80, BigInt.zero);
  for (var block = 0; block < padded.length; block += 128) {
    for (var i = 0; i < 16; i++) {
      var word = BigInt.zero;
      for (var j = 0; j < 8; j++) {
        word = (word << 8) | BigInt.from(padded[block + i * 8 + j]);
      }
      w[i] = word;
    }
    for (var i = 16; i < 80; i++) {
      final s0 = _rotr(w[i - 15], 1) ^ _rotr(w[i - 15], 8) ^ (w[i - 15] >> 7);
      final s1 = _rotr(w[i - 2], 19) ^ _rotr(w[i - 2], 61) ^ (w[i - 2] >> 6);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & _mask;
    }
    var a = h[0], b = h[1], c = h[2], d = h[3];
    var e = h[4], f = h[5], g = h[6], hh = h[7];
    for (var i = 0; i < 80; i++) {
      final s1 = _rotr(e, 14) ^ _rotr(e, 18) ^ _rotr(e, 41);
      final ch = (e & f) ^ ((~e & _mask) & g);
      final temp1 = (hh + s1 + ch + k[i] + w[i]) & _mask;
      final s0 = _rotr(a, 28) ^ _rotr(a, 34) ^ _rotr(a, 39);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final temp2 = (s0 + maj) & _mask;
      hh = g;
      g = f;
      f = e;
      e = (d + temp1) & _mask;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) & _mask;
    }
    h[0] = (h[0] + a) & _mask;
    h[1] = (h[1] + b) & _mask;
    h[2] = (h[2] + c) & _mask;
    h[3] = (h[3] + d) & _mask;
    h[4] = (h[4] + e) & _mask;
    h[5] = (h[5] + f) & _mask;
    h[6] = (h[6] + g) & _mask;
    h[7] = (h[7] + hh) & _mask;
  }

  final out = <int>[];
  for (final word in h) {
    for (var i = 7; i >= 0; i--) {
      out.add(((word >> (8 * i)) & BigInt.from(0xff)).toInt());
    }
  }
  return out;
}
