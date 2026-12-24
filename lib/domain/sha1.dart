/// Pure-Dart SHA-1 (FIPS 180-1) — needed to compute Git blob ids
/// (`sha1("blob <len>\0" + content)`) for `git status` comparison
/// against the GitHub API tree, without adding a dependency.
/// Not used for any security purpose.
library;

import 'dart:convert';
import 'dart:typed_data';

int _rol(int v, int n) => ((v << n) | (v >>> (32 - n))) & 0xffffffff;

/// SHA-1 digest of [bytes] as 20 raw bytes.
Uint8List sha1Bytes(List<int> bytes) {
  final ml = bytes.length;
  final padded = BytesBuilder()
    ..add(bytes)
    ..addByte(0x80);
  while (padded.length % 64 != 56) {
    padded.addByte(0);
  }
  final bitLen = ml * 8;
  final lenBytes = ByteData(8)..setUint64(0, bitLen);
  padded.add(lenBytes.buffer.asUint8List());
  final data = padded.toBytes();

  var h0 = 0x67452301, h1 = 0xefcdab89, h2 = 0x98badcfe;
  var h3 = 0x10325476, h4 = 0xc3d2e1f0;
  final w = Uint32List(80);

  for (var chunk = 0; chunk < data.length; chunk += 64) {
    for (var i = 0; i < 16; i++) {
      w[i] = ByteData.sublistView(data, chunk + i * 4, chunk + i * 4 + 4)
          .getUint32(0);
    }
    for (var i = 16; i < 80; i++) {
      w[i] = _rol(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
    }
    var a = h0, b = h1, c = h2, d = h3, e = h4;
    for (var i = 0; i < 80; i++) {
      int f, k;
      if (i < 20) {
        f = (b & c) | ((~b) & d);
        k = 0x5a827999;
      } else if (i < 40) {
        f = b ^ c ^ d;
        k = 0x6ed9eba1;
      } else if (i < 60) {
        f = (b & c) | (b & d) | (c & d);
        k = 0x8f1bbcdc;
      } else {
        f = b ^ c ^ d;
        k = 0xca62c1d6;
      }
      final tmp = (_rol(a, 5) + f + e + k + w[i]) & 0xffffffff;
      e = d;
      d = c;
      c = _rol(b, 30);
      b = a;
      a = tmp;
    }
    h0 = (h0 + a) & 0xffffffff;
    h1 = (h1 + b) & 0xffffffff;
    h2 = (h2 + c) & 0xffffffff;
    h3 = (h3 + d) & 0xffffffff;
    h4 = (h4 + e) & 0xffffffff;
  }

  final out = ByteData(20)
    ..setUint32(0, h0)
    ..setUint32(4, h1)
    ..setUint32(8, h2)
    ..setUint32(12, h3)
    ..setUint32(16, h4);
  return out.buffer.asUint8List();
}

String sha1Hex(List<int> bytes) =>
    sha1Bytes(bytes).map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// Git blob id for [content] (UTF-8 text), matching the `sha`
/// field of GitHub's git/trees API entries.
String gitBlobSha(String content) {
  final body = utf8.encode(content);
  final header = utf8.encode('blob ${body.length}\x00');
  return sha1Hex([...header, ...body]);
}
