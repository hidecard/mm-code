import 'project_assets.dart';

/// Pure file/folder tree logic for a project (v1.3.0, Smith:
/// "file အသစ်ဆောက်တာတွေ Folder တေပြန်ဖွင့်တာတွေ" — create new
/// files, reopen folders).
///
/// A project is a flat `Map<String, String>` of path -> content;
/// folders are path prefixes (`src/App.jsx` lives in folder `src`).
/// An empty folder is kept by a hidden `.keep` placeholder file
/// (see project_assets.dart). All transforms return a new map so
/// they are unit-testable without widgets or a database.

/// One node in the explorer tree: a folder (with children) or a file.
class FileTreeNode {
  final String name; // last path segment
  final String path; // full project path (folder path for folders)
  final bool isFolder;
  final List<FileTreeNode> children;

  const FileTreeNode({
    required this.name,
    required this.path,
    required this.isFolder,
    this.children = const [],
  });
}

/// Build the explorer tree from project file paths. Folders come
/// first, then files, each alphabetical. `.keep` placeholders create
/// their folder but are not shown as files.
List<FileTreeNode> buildFileTree(Iterable<String> paths) {
  // Nested map: segment -> children map, null value = file.
  final root = <String, Map<String, Object?>?>{};
  for (final path in paths) {
    final segments =
        path.split('/').where((s) => s.isNotEmpty).toList();
    if (segments.isEmpty) continue;
    var level = root;
    for (int i = 0; i < segments.length; i++) {
      final segment = segments[i];
      final isLast = i == segments.length - 1;
      if (isLast) {
        if (segment != '.keep') {
          level.putIfAbsent(segment, () => null);
        }
      } else {
        final existing = level[segment];
        if (existing == null) {
          final next = <String, Map<String, Object?>?>{};
          level[segment] = next;
          level = next;
        } else {
          level = existing as Map<String, Map<String, Object?>?>;
        }
      }
    }
  }

  List<FileTreeNode> toNodes(
    Map<String, Map<String, Object?>?> level,
    String prefix,
  ) {
    final folders = <FileTreeNode>[];
    final files = <FileTreeNode>[];
    final names = level.keys.toList()..sort();
    for (final name in names) {
      final path = prefix.isEmpty ? name : '$prefix/$name';
      final children = level[name];
      if (children == null) {
        files.add(FileTreeNode(name: name, path: path, isFolder: false));
      } else {
        folders.add(FileTreeNode(
          name: name,
          path: path,
          isFolder: true,
          children: toNodes(
            children as Map<String, Map<String, Object?>?>,
            path,
          ),
        ));
      }
    }
    return [...folders, ...files];
  }

  return toNodes(root, '');
}

/// Validate a user-typed file/folder path. Returns an error key
/// ('empty', 'invalid', 'exists') or null when acceptable.
/// Paths may contain folders: `src/util.js`, `images`.
String? validateProjectPath(
  String raw,
  Map<String, String> files, {
  bool folder = false,
}) {
  final path = raw.trim();
  if (path.isEmpty) return 'empty';
  if (path.startsWith('/') || path.endsWith('/')) return 'invalid';
  final segments = path.split('/');
  for (final segment in segments) {
    if (segment.isEmpty ||
        segment == '.' ||
        segment == '..' ||
        segment.contains('\\') ||
        segment.contains(':')) {
      return 'invalid';
    }
  }
  if (folder) {
    final prefix = '$path/';
    if (files.keys.any((k) => k.startsWith(prefix))) return 'exists';
  } else if (files.containsKey(path)) {
    return 'exists';
  }
  return null;
}

/// Create an empty folder (hidden `.keep` placeholder).
Map<String, String> createFolder(
  Map<String, String> files,
  String folderPath,
) {
  return {...files, '$folderPath/.keep': ''};
}

/// Rename a file, or a folder (every path under the prefix moves).
/// Returns null when the source does not exist or the target
/// collides with an existing path.
Map<String, String>? renamePath(
  Map<String, String> files,
  String from,
  String to, {
  required bool folder,
}) {
  if (from == to) return files;
  if (folder) {
    final prefix = '$from/';
    final moving = files.keys.where((k) => k.startsWith(prefix)).toList();
    if (moving.isEmpty) return null;
    if (files.keys.any((k) => k.startsWith('$to/'))) return null;
    final result = Map<String, String>.from(files);
    for (final key in moving) {
      result['$to/${key.substring(prefix.length)}'] = result.remove(key)!;
    }
    return result;
  }
  if (!files.containsKey(from) || files.containsKey(to)) return null;
  final result = Map<String, String>.from(files);
  result[to] = result.remove(from)!;
  return result;
}

/// Delete a file, or a folder with everything inside it.
Map<String, String> deletePath(
  Map<String, String> files,
  String path, {
  required bool folder,
}) {
  if (!folder) return {...files}..remove(path);
  final prefix = '$path/';
  return {
    for (final entry in files.entries)
      if (!entry.key.startsWith(prefix)) entry.key: entry.value,
  };
}

/// Paths removed by deleting [path] (for closing open tabs).
List<String> pathsUnder(
  Map<String, String> files,
  String path, {
  required bool folder,
}) {
  if (!folder) return files.containsKey(path) ? [path] : const [];
  final prefix = '$path/';
  return files.keys.where((k) => k.startsWith(prefix)).toList();
}

/// Whether [path] is a text file the editor can open (not an
/// image/font asset, not a `.keep` placeholder).
bool isEditablePath(String path) =>
    !isAssetPath(path) && !isKeepFile(path);
