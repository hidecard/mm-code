/// Minimal ZIP reader for GitHub zipball clone (no archive
/// dependency). Parses the central directory, supports stored (0)
/// and deflate (8) entries — the two methods GitHub zipballs use.
/// Honest limits enforced by the caller: entry count, per-file and
/// total size caps; binary entries are skipped by the caller.
library;

import 'dart:convert';
import 'dart:io' show ZLibDecoder;
import 'dart:typed_data';

class ZipEntry {
  final String name;
  final int method;
  final int compressedSize;
  final int uncompressedSize;
  final int localHeaderOffset;
  const ZipEntry({
    required this.name,
    required this.method,
    required this.compressedSize,
    required this.uncompressedSize,
    required this.localHeaderOffset,
  });
  bool get isDirectory => name.endsWith('/');
}

/// List entries from the central directory. Throws
/// [FormatException] when [bytes] is not a readable zip.
List<ZipEntry> listZipEntries(Uint8List bytes) {
  // Find End Of Central Directory record (scan last 64KB).
  var eocd = -1;
  final start = bytes.length > 65557 ? bytes.length - 65557 : 0;
  for (var i = bytes.length - 22; i >= start; i--) {
    if (bytes[i] == 0x50 &&
        bytes[i + 1] == 0x4b &&
        bytes[i + 2] == 0x05 &&
        bytes[i + 3] == 0x06) {
      eocd = i;
      break;
    }
  }
  if (eocd < 0) throw const FormatException('Not a zip file (no EOCD)');
  final view = ByteData.sublistView(bytes);
  final count = view.getUint16(eocd + 10, Endian.little);
  var offset = view.getUint32(eocd + 16, Endian.little);
  final entries = <ZipEntry>[];
  for (var n = 0; n < count; n++) {
    if (offset + 46 > bytes.length ||
        view.getUint32(offset, Endian.little) != 0x02014b50) {
      throw const FormatException('Corrupt zip central directory');
    }
    final method = view.getUint16(offset + 10, Endian.little);
    final compressed = view.getUint32(offset + 20, Endian.little);
    final uncompressed = view.getUint32(offset + 24, Endian.little);
    final nameLen = view.getUint16(offset + 28, Endian.little);
    final extraLen = view.getUint16(offset + 30, Endian.little);
    final commentLen = view.getUint16(offset + 32, Endian.little);
    final localOffset = view.getUint32(offset + 42, Endian.little);
    final name = utf8.decode(
      bytes.sublist(offset + 46, offset + 46 + nameLen),
      allowMalformed: true,
    );
    entries.add(ZipEntry(
      name: name,
      method: method,
      compressedSize: compressed,
      uncompressedSize: uncompressed,
      localHeaderOffset: localOffset,
    ));
    offset += 46 + nameLen + extraLen + commentLen;
  }
  return entries;
}

/// Extract one entry's raw bytes.
Uint8List extractZipEntry(Uint8List bytes, ZipEntry entry) {
  final view = ByteData.sublistView(bytes);
  final offset = entry.localHeaderOffset;
  if (offset + 30 > bytes.length ||
      view.getUint32(offset, Endian.little) != 0x04034b50) {
    throw FormatException('Corrupt zip local header for ${entry.name}');
  }
  final nameLen = view.getUint16(offset + 26, Endian.little);
  final extraLen = view.getUint16(offset + 28, Endian.little);
  final dataStart = offset + 30 + nameLen + extraLen;
  final dataEnd = dataStart + entry.compressedSize;
  if (dataEnd > bytes.length) {
    throw FormatException('Truncated zip entry ${entry.name}');
  }
  final compressed = bytes.sublist(dataStart, dataEnd);
  switch (entry.method) {
    case 0:
      return Uint8List.fromList(compressed);
    case 8:
      // Raw deflate stream (zip) = zlib raw mode.
      final out = ZLibDecoder(raw: true).convert(compressed);
      return Uint8List.fromList(out);
    default:
      throw FormatException(
          'Unsupported zip compression ${entry.method} for ${entry.name}');
  }
}

/// Whether raw bytes look like text we can store in the project
/// files map (UTF-8, no NUL bytes).
bool looksLikeText(Uint8List bytes) {
  if (bytes.contains(0)) return false;
  try {
    utf8.decode(bytes);
    return true;
  } catch (_) {
    return false;
  }
}
