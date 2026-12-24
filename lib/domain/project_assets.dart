import 'dart:convert';

/// Image/font assets inside a project (v1.3.0, Smith: "ပုံတွေ Font
/// တွေ ထည့်လို့ရချင်တာပါ" — want to add images and fonts).
///
/// Storage: a project is a `Map<String, String>` of path -> text in
/// the database, so an asset is stored in that same map under its
/// path (e.g. `images/cat.png`, `fonts/MyFont.ttf`) with the value
/// being a `data:` URI (base64). No schema change, backup/restore
/// and project export keep working; export decodes the data URI
/// back to real bytes in the ZIP (see zip_writer usage in the
/// playground/projects screens).
///
/// Serving in preview: the preview document is a single HTML file
/// with CSP `img-src data:; font-src data:`, so references like
/// `<img src="cat.png">`, `<img src="images/cat.png">` and CSS
/// `url('fonts/MyFont.ttf')` / `@font-face` are rewritten to the
/// stored data URI by [inlineAssetReferences] before the document
/// is built. Nothing is fetched from the network.
///
/// Honest size limits: base64 inflates bytes by ~33% and the whole
/// project lives in one database row, so each asset is capped at
/// [kMaxAssetBytes] and all assets in a project at
/// [kMaxProjectAssetBytes]. The UI states the limit when exceeded.

const int kMaxAssetBytes = 2 * 1024 * 1024; // 2 MB per file
const int kMaxProjectAssetBytes = 8 * 1024 * 1024; // 8 MB per project

const Set<String> kImageExtensions = {
  'png',
  'jpg',
  'jpeg',
  'gif',
  'webp',
  'svg',
  'bmp',
  'ico',
};

const Set<String> kFontExtensions = {
  'ttf',
  'otf',
  'woff',
  'woff2',
};

String fileExtensionOf(String path) {
  final name = path.split('/').last;
  final dot = name.lastIndexOf('.');
  if (dot <= 0 || dot == name.length - 1) return '';
  return name.substring(dot + 1).toLowerCase();
}

bool isImagePath(String path) =>
    kImageExtensions.contains(fileExtensionOf(path));

bool isFontPath(String path) =>
    kFontExtensions.contains(fileExtensionOf(path));

/// True for files stored as binary assets (image/font), which are
/// listed in the explorer but never opened in the text editor.
bool isAssetPath(String path) => isImagePath(path) || isFontPath(path);

/// Placeholder that keeps an otherwise-empty folder in the files
/// map. Hidden in the explorer tree and excluded from export.
bool isKeepFile(String path) => path.split('/').last == '.keep';

String mimeTypeFor(String path) {
  switch (fileExtensionOf(path)) {
    case 'png':
      return 'image/png';
    case 'jpg':
    case 'jpeg':
      return 'image/jpeg';
    case 'gif':
      return 'image/gif';
    case 'webp':
      return 'image/webp';
    case 'svg':
      return 'image/svg+xml';
    case 'bmp':
      return 'image/bmp';
    case 'ico':
      return 'image/x-icon';
    case 'ttf':
      return 'font/ttf';
    case 'otf':
      return 'font/otf';
    case 'woff':
      return 'font/woff';
    case 'woff2':
      return 'font/woff2';
    default:
      return 'application/octet-stream';
  }
}

String assetDataUri(String path, List<int> bytes) =>
    'data:${mimeTypeFor(path)};base64,${base64Encode(bytes)}';

bool isDataUri(String value) => value.startsWith('data:');

/// Decoded byte size of a stored asset value, or null when the
/// value is not a base64 data URI.
int? assetByteSize(String value) {
  final comma = value.indexOf(',');
  if (!isDataUri(value) || comma < 0) return null;
  final payload = value.substring(comma + 1);
  try {
    return base64Decode(payload).length;
  } catch (_) {
    return null;
  }
}

/// Bytes of a stored asset value, or null when not a data URI.
List<int>? assetBytes(String value) {
  final comma = value.indexOf(',');
  if (!isDataUri(value) || comma < 0) return null;
  try {
    return base64Decode(value.substring(comma + 1));
  } catch (_) {
    return null;
  }
}

/// Total decoded asset bytes in a project files map.
int totalAssetBytes(Map<String, String> files) {
  var total = 0;
  for (final entry in files.entries) {
    if (!isAssetPath(entry.key)) continue;
    total += assetByteSize(entry.value) ?? 0;
  }
  return total;
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// Rewrite asset references in [text] (HTML, CSS or JS) to the
/// stored data URIs in [files].
///
/// A reference matches when an attribute value / url() / quoted
/// string equals the asset's full project path (`images/cat.png`),
/// `./images/cat.png`, or just its file name (`cat.png`) when that
/// name is unique in the project. External URLs (http:, https:,
/// data:) are never touched.
String inlineAssetReferences(String text, Map<String, String> files) {
  final assets = <String, String>{}; // reference -> data URI
  final nameCounts = <String, int>{};
  for (final path in files.keys) {
    if (!isAssetPath(path)) continue;
    final name = path.split('/').last;
    nameCounts[name] = (nameCounts[name] ?? 0) + 1;
  }
  for (final entry in files.entries) {
    if (!isAssetPath(entry.key) || !isDataUri(entry.value)) continue;
    assets[entry.key] = entry.value;
    assets['./${entry.key}'] = entry.value;
    final name = entry.key.split('/').last;
    if (nameCounts[name] == 1) assets[name] = entry.value;
  }
  if (assets.isEmpty) return text;

  String? lookup(String ref) {
    final trimmed = ref.trim();
    if (trimmed.startsWith('http:') ||
        trimmed.startsWith('https:') ||
        trimmed.startsWith('data:') ||
        trimmed.startsWith('//')) {
      return null;
    }
    return assets[trimmed];
  }

  var result = text;
  // url(...) in CSS, quoted or not.
  result = result.replaceAllMapped(
    RegExp(r'''url\(\s*(['"]?)([^'")]+)\1\s*\)'''),
    (m) {
      final uri = lookup(m.group(2)!);
      return uri == null ? m.group(0)! : 'url("$uri")';
    },
  );
  // src="..." / href="..." attributes in HTML.
  result = result.replaceAllMapped(
    RegExp(r'''(\b(?:src|href)\s*=\s*)(['"])([^'"]+)\2'''),
    (m) {
      final uri = lookup(m.group(3)!);
      return uri == null
          ? m.group(0)!
          : '${m.group(1)}${m.group(2)}$uri${m.group(2)}';
    },
  );
  // Quoted strings in JS/CSS that are exactly an asset reference,
  // e.g. img.src = "cat.png" or font-family src via JS.
  result = result.replaceAllMapped(
    RegExp(r'''(['"])([^'"]+)\1'''),
    (m) {
      final uri = lookup(m.group(2)!);
      return uri == null ? m.group(0)! : '${m.group(1)}$uri${m.group(1)}';
    },
  );
  return result;
}
