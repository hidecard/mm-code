import 'dart:convert';
import 'dart:typed_data';

import 'project_assets.dart';

/// Minimal ZIP writer for project export.
///
/// Stored entries only (no compression): project files are small
/// text files, and a stored ZIP is simple, dependency-free and
/// readable by every unzip tool. Filenames are UTF-8 with the
/// language-encoding flag (bit 11) set, so Burmese filenames survive.
/// Timestamps are fixed at 1980-01-01 (the ZIP epoch) so exports are
/// deterministic and no device clock leaks into shared files.

/// CRC-32 (IEEE 802.3, as used by ZIP/PNG) of [bytes].
/// Check value: `crc32('123456789'.codeUnits) == 0xCBF43926`.
int crc32(List<int> bytes) {
  int crc = 0xFFFFFFFF;
  for (final int b in bytes) {
    crc ^= b & 0xFF;
    for (int k = 0; k < 8; k++) {
      crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1;
    }
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

/// Builds a ZIP archive containing [files] (path → text content,
/// encoded UTF-8). Paths may contain `/` for folders; folder entries
/// are not emitted separately (unzip tools create folders from file
/// paths). Entry order follows the map's iteration order.
Uint8List buildZip(Map<String, String> files) {
  return buildZipBytes({
    for (final e in files.entries) e.key: utf8.encode(e.value),
  });
}

/// ZIP of a whole project: text files as UTF-8, image/font assets
/// decoded from their stored data URIs back to real bytes, `.keep`
/// folder placeholders skipped.
Uint8List buildProjectZip(Map<String, String> files) {
  final entries = <String, List<int>>{};
  for (final entry in files.entries) {
    if (isKeepFile(entry.key)) continue;
    if (isAssetPath(entry.key)) {
      final bytes = assetBytes(entry.value);
      if (bytes != null) {
        entries[entry.key] = bytes;
        continue;
      }
    }
    entries[entry.key] = utf8.encode(entry.value);
  }
  return buildZipBytes(entries);
}

/// Builds a ZIP archive containing [files] (path -> raw bytes).
Uint8List buildZipBytes(Map<String, List<int>> files) {
  final BytesBuilder out = BytesBuilder();
  final List<_CentralEntry> central = <_CentralEntry>[];

  // Fixed DOS date/time: 1980-01-01 00:00:00.
  const int dosTime = 0;
  const int dosDate = (0 << 9) | (1 << 5) | 1; // year 1980, Jan 1

  for (final MapEntry<String, List<int>> entry in files.entries) {
    final Uint8List nameBytes = utf8.encode(entry.key);
    final Uint8List data = Uint8List.fromList(entry.value);
    final int crc = crc32(data);
    final int offset = out.length;

    // Local file header.
    final ByteData header = ByteData(30);
    header.setUint32(0, 0x04034B50, Endian.little); // signature PK\x03\x04
    header.setUint16(4, 20, Endian.little); // version needed (2.0)
    header.setUint16(6, 0x0800, Endian.little); // flags: UTF-8 filenames
    header.setUint16(8, 0, Endian.little); // method 0 = stored
    header.setUint16(10, dosTime, Endian.little);
    header.setUint16(12, dosDate, Endian.little);
    header.setUint32(14, crc, Endian.little);
    header.setUint32(18, data.length, Endian.little); // compressed size
    header.setUint32(22, data.length, Endian.little); // uncompressed size
    header.setUint16(26, nameBytes.length, Endian.little);
    header.setUint16(28, 0, Endian.little); // extra field length
    out.add(header.buffer.asUint8List());
    out.add(nameBytes);
    out.add(data);

    central.add(_CentralEntry(
      nameBytes: nameBytes,
      crc: crc,
      size: data.length,
      offset: offset,
    ));
  }

  final int centralStart = out.length;
  for (final _CentralEntry e in central) {
    final ByteData header = ByteData(46);
    header.setUint32(0, 0x02014B50, Endian.little); // signature PK\x01\x02
    header.setUint16(4, 20, Endian.little); // version made by
    header.setUint16(6, 20, Endian.little); // version needed
    header.setUint16(8, 0x0800, Endian.little); // flags: UTF-8 filenames
    header.setUint16(10, 0, Endian.little); // method 0 = stored
    header.setUint16(12, dosTime, Endian.little);
    header.setUint16(14, dosDate, Endian.little);
    header.setUint32(16, e.crc, Endian.little);
    header.setUint32(20, e.size, Endian.little);
    header.setUint32(24, e.size, Endian.little);
    header.setUint16(28, e.nameBytes.length, Endian.little);
    header.setUint16(30, 0, Endian.little); // extra length
    header.setUint16(32, 0, Endian.little); // comment length
    header.setUint16(34, 0, Endian.little); // disk number start
    header.setUint16(36, 0, Endian.little); // internal attributes
    header.setUint32(38, 0, Endian.little); // external attributes
    header.setUint32(42, e.offset, Endian.little); // local header offset
    out.add(header.buffer.asUint8List());
    out.add(e.nameBytes);
  }
  final int centralSize = out.length - centralStart;

  // End of central directory record.
  final ByteData eocd = ByteData(22);
  eocd.setUint32(0, 0x06054B50, Endian.little); // signature PK\x05\x06
  eocd.setUint16(4, 0, Endian.little); // disk number
  eocd.setUint16(6, 0, Endian.little); // central directory disk
  eocd.setUint16(8, central.length, Endian.little); // entries on disk
  eocd.setUint16(10, central.length, Endian.little); // total entries
  eocd.setUint32(12, centralSize, Endian.little);
  eocd.setUint32(16, centralStart, Endian.little);
  eocd.setUint16(20, 0, Endian.little); // comment length
  out.add(eocd.buffer.asUint8List());

  return out.toBytes();
}

class _CentralEntry {
  final Uint8List nameBytes;
  final int crc;
  final int size;
  final int offset;
  const _CentralEntry({
    required this.nameBytes,
    required this.crc,
    required this.size,
    required this.offset,
  });
}
