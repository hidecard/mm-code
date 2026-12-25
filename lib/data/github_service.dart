/// GitHub connect (Smith, 2026-12-25: "GitHub နဲ့လဲ ချိတ်ပြီး
/// သုံးလို့ရချင်တာပါ vs code လိုပါဆို").
///
/// Flow: user pastes a Personal Access Token in Settings →
/// GitHub; it is stored ONLY in app-private storage (a file in
/// the app documents directory, never in the project DB/backup,
/// never logged, never committed). All operations go through
/// api.github.com:
///  * verify token (GET /user), list repos (GET /user/repos)
///  * clone: zipball download + in-app unzip into a project
///  * push: Git Trees API (blobs -> tree -> commit -> ref update)
///  * pull: re-download zipball, replace project files
///  * status: local git blob SHAs vs remote tree SHAs
///
/// Honest limits: text files only (binary assets stored as data
/// URIs are skipped on push and reported), per-file 1 MB push /
/// 2 MB clone, 500 files, deletions are not pushed (reported),
/// force-push never happens (non-fast-forward is an error).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../domain/sha1.dart';
import '../domain/zip_reader.dart';
import 'http_fetch.dart';

/// Where a project is linked on GitHub.
class GithubLink {
  final String owner;
  final String repo;
  final String branch;
  const GithubLink({
    required this.owner,
    required this.repo,
    required this.branch,
  });

  String get fullName => '$owner/$repo';

  Map<String, dynamic> toJson() =>
      {'owner': owner, 'repo': repo, 'branch': branch};

  static GithubLink? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final owner = '${raw['owner'] ?? ''}';
    final repo = '${raw['repo'] ?? ''}';
    if (owner.isEmpty || repo.isEmpty) return null;
    return GithubLink(
      owner: owner,
      repo: repo,
      branch: '${raw['branch'] ?? 'main'}',
    );
  }

  /// Parse `owner/repo` (terminal git clone argument).
  static GithubLink? parse(String text, {String branch = 'main'}) {
    final parts = text.trim().replaceAll(RegExp(r'\.git$'), '').split('/');
    if (parts.length != 2 || parts.any((p) => p.isEmpty)) return null;
    final valid = RegExp(r'^[A-Za-z0-9_.-]+$');
    if (!valid.hasMatch(parts[0]) || !valid.hasMatch(parts[1])) return null;
    return GithubLink(owner: parts[0], repo: parts[1], branch: branch);
  }
}

class GithubRepoInfo {
  final String owner;
  final String name;
  final String defaultBranch;
  final bool isPrivate;
  final String description;
  const GithubRepoInfo({
    required this.owner,
    required this.name,
    required this.defaultBranch,
    required this.isPrivate,
    required this.description,
  });
  String get fullName => '$owner/$name';
}

class GithubStatus {
  final List<String> modified;
  final List<String> added;
  final List<String> deletedOnRemoteOnly;
  final List<String> skippedBinary;
  const GithubStatus({
    required this.modified,
    required this.added,
    required this.deletedOnRemoteOnly,
    required this.skippedBinary,
  });
  bool get clean =>
      modified.isEmpty && added.isEmpty && deletedOnRemoteOnly.isEmpty;

  List<String> describeLines() {
    if (clean && skippedBinary.isEmpty) {
      return ['✓ အပြောင်းအလဲ မရှိပါ (working tree clean)'];
    }
    return [
      for (final f in modified) '  modified: $f',
      for (final f in added) '  new file: $f',
      for (final f in deletedOnRemoteOnly)
        '  remote မှာပဲ ရှိတယ် (push မှာ မဖျက်ပါ): $f',
      for (final f in skippedBinary)
        '  binary asset (push မလုပ်ပါ): $f',
    ];
  }
}

/// Token persistence: app-private file, NOT the settings DB, so
/// the database backup export never contains the token.
class GithubTokenStore {
  GithubTokenStore({Future<Directory> Function()? dirProvider})
      : _dirProvider = dirProvider ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _dirProvider;

  Future<File> _file() async {
    final dir = await _dirProvider();
    return File('${dir.path}/github_token.txt');
  }

  Future<String?> read() async {
    try {
      final file = await _file();
      if (!await file.exists()) return null;
      final token = (await file.readAsString()).trim();
      return token.isEmpty ? null : token;
    } catch (_) {
      return null;
    }
  }

  Future<void> write(String token) async {
    final file = await _file();
    await file.writeAsString(token.trim(), flush: true);
  }

  Future<void> clear() async {
    try {
      final file = await _file();
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Already gone.
    }
  }
}

class GithubService {
  GithubService({required this.token, HttpFetcher? fetcher})
      : _fetch = fetcher ?? makeHttpFetcher();

  final String token;
  final HttpFetcher _fetch;

  static const int maxPushFileChars = 1024 * 1024;
  static const int maxCloneFileBytes = 2 * 1024 * 1024;
  static const int maxCloneFiles = 500;
  static const int maxCloneTotalBytes = 20 * 1024 * 1024;

  Map<String, String> get _headers => {
        'Authorization': 'Bearer $token',
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
      };

  Uri _api(String path) => Uri.parse('https://api.github.com$path');

  Future<Object?> _getJson(String path) async {
    final result = await _fetch('GET', _api(path), headers: _headers);
    if (!result.ok) throw _apiError(result, path);
    return result.json;
  }

  Future<Object?> _sendJson(String method, String path, Object body) async {
    final result = await _fetch(
      method,
      _api(path),
      headers: _headers,
      body: jsonEncode(body),
    );
    if (!result.ok) throw _apiError(result, path);
    return result.json;
  }

  Exception _apiError(HttpResult result, String path) {
    var message = '';
    final decoded = result.json;
    if (decoded is Map && decoded['message'] != null) {
      message = ': ${decoded['message']}';
    }
    final hint = switch (result.statusCode) {
      401 => ' — token မှားနေတယ်/သက်တမ်းကုန်နေတယ် (bad credentials)',
      403 => ' — permission မလုံလောက်ပါ သို့မဟုတ် rate limit',
      404 => ' — repo/token scope ရှာမတွေ့ပါ',
      422 => ' — GitHub က လက်မခံပါ (non-fast-forward ဖြစ်နိုင်တယ်)',
      _ => '',
    };
    return Exception('GitHub API ${result.statusCode}$message$hint');
  }

  /// Verify the token; returns the GitHub login.
  Future<String> verifyUser() async {
    final decoded = await _getJson('/user');
    if (decoded is Map && decoded['login'] != null) {
      return '${decoded['login']}';
    }
    throw Exception('GitHub /user response has no login');
  }

  Future<List<GithubRepoInfo>> listRepos() async {
    final decoded =
        await _getJson('/user/repos?per_page=100&sort=updated');
    if (decoded is! List) return const [];
    return [
      for (final item in decoded)
        if (item is Map)
          GithubRepoInfo(
            owner: '${(item['owner'] as Map?)?['login'] ?? ''}',
            name: '${item['name'] ?? ''}',
            defaultBranch: '${item['default_branch'] ?? 'main'}',
            isPrivate: item['private'] == true,
            description: '${item['description'] ?? ''}',
          ),
    ];
  }

  Future<String> defaultBranch(String owner, String repo) async {
    final decoded = await _getJson('/repos/$owner/$repo');
    if (decoded is Map && decoded['default_branch'] != null) {
      return '${decoded['default_branch']}';
    }
    return 'main';
  }

  /// Download the repo zipball and unzip into a project files map.
  /// Returns (files, skippedDescriptions).
  Future<(Map<String, String>, List<String>)> cloneFiles(
      GithubLink link) async {
    final result = await _fetch(
      'GET',
      _api('/repos/${link.owner}/${link.repo}/zipball/${link.branch}'),
      headers: _headers,
    );
    if (!result.ok) throw _apiError(result, 'zipball');
    return unzipRepoFiles(result.bodyBytes);
  }

  /// Pure unzip step (tested with a fixture zip): strips the
  /// top-level `<owner>-<repo>-<sha>/` folder GitHub adds, skips
  /// binary/oversized files with honest notes.
  static (Map<String, String>, List<String>) unzipRepoFiles(
      List<int> zipBytes) {
    final bytes =
        zipBytes is Uint8List ? zipBytes : Uint8List.fromList(zipBytes);
    final entries = listZipEntries(bytes);
    final files = <String, String>{};
    final skipped = <String>[];
    var total = 0;
    for (final entry in entries) {
      if (entry.isDirectory) continue;
      // Strip first path segment (owner-repo-sha/).
      final slash = entry.name.indexOf('/');
      final path = slash >= 0 ? entry.name.substring(slash + 1) : entry.name;
      if (path.isEmpty) continue;
      if (files.length >= maxCloneFiles) {
        skipped.add('$path (file အရေအတွက် limit $maxCloneFiles ကျော်)');
        continue;
      }
      if (entry.uncompressedSize > maxCloneFileBytes) {
        skipped.add('$path (2 MB ထက် ကြီးတယ်)');
        continue;
      }
      total += entry.uncompressedSize;
      if (total > maxCloneTotalBytes) {
        skipped.add('$path (စုစုပေါင်း 20 MB limit ကျော်)');
        continue;
      }
      final raw = extractZipEntry(bytes, entry);
      if (!looksLikeText(raw)) {
        skipped.add('$path (binary file — app မှာ မသိမ်းပါ)');
        continue;
      }
      files[path] = utf8.decode(raw);
    }
    if (files.isEmpty) {
      throw Exception('Repo ထဲမှာ text file မတွေ့ပါ (empty repo?)');
    }
    return (files, skipped);
  }

  /// Remote tree: path -> blob sha.
  Future<Map<String, String>> remoteTree(GithubLink link) async {
    final decoded = await _getJson(
        '/repos/${link.owner}/${link.repo}/git/trees/${link.branch}?recursive=1');
    final tree = <String, String>{};
    if (decoded is Map && decoded['tree'] is List) {
      for (final item in decoded['tree'] as List) {
        if (item is Map && item['type'] == 'blob') {
          tree['${item['path']}'] = '${item['sha']}';
        }
      }
    }
    return tree;
  }

  /// Files that push would skip (data-URI assets, oversized).
  static List<String> pushSkipped(Map<String, String> files) => [
        for (final e in files.entries)
          if (e.value.startsWith('data:') ||
              e.value.length > maxPushFileChars)
            e.key,
      ];

  Future<GithubStatus> status(
      GithubLink link, Map<String, String> localFiles) async {
    final remote = await remoteTree(link);
    final skipped = pushSkipped(localFiles);
    final modified = <String>[];
    final added = <String>[];
    for (final entry in localFiles.entries) {
      if (skipped.contains(entry.key)) continue;
      final remoteSha = remote[entry.key];
      if (remoteSha == null) {
        added.add(entry.key);
      } else if (remoteSha != gitBlobSha(entry.value)) {
        modified.add(entry.key);
      }
    }
    final deleted = [
      for (final path in remote.keys)
        if (!localFiles.containsKey(path)) path,
    ];
    modified.sort();
    added.sort();
    deleted.sort();
    return GithubStatus(
      modified: modified,
      added: added,
      deletedOnRemoteOnly: deleted,
      skippedBinary: skipped,
    );
  }

  /// Remote content of one file (Git panel diff), or null when
  /// the file does not exist on the branch (new local file).
  Future<String?> fetchFile(GithubLink link, String path) async {
    final encodedPath =
        path.split('/').map(Uri.encodeComponent).join('/');
    final result = await _fetch(
      'GET',
      _api('/repos/${link.owner}/${link.repo}/contents/$encodedPath'
          '?ref=${Uri.encodeComponent(link.branch)}'),
      headers: _headers,
    );
    if (result.statusCode == 404) return null;
    if (!result.ok) throw _apiError(result, 'contents');
    final decoded = result.json;
    if (decoded is Map && decoded['content'] is String) {
      final b64 =
          (decoded['content'] as String).replaceAll(RegExp(r'\s'), '');
      return utf8.decode(base64Decode(b64));
    }
    throw Exception('GitHub contents response has no file content');
  }

  /// Push local text files as one commit via the Git Trees API.
  /// Returns the new commit SHA. Deletions are NOT pushed.
  Future<String> push(
    GithubLink link,
    Map<String, String> localFiles, {
    required String message,
  }) async {
    final base = '/repos/${link.owner}/${link.repo}';
    final ref = await _getJson('$base/git/ref/heads/${link.branch}');
    final parentSha =
        '${((ref as Map)['object'] as Map)['sha']}';
    final parentCommit = await _getJson('$base/git/commits/$parentSha');
    final baseTreeSha =
        '${((parentCommit as Map)['tree'] as Map)['sha']}';

    final skipped = pushSkipped(localFiles).toSet();
    final treeEntries = <Map<String, dynamic>>[];
    final paths = localFiles.keys.where((p) => !skipped.contains(p)).toList()
      ..sort();
    for (final path in paths) {
      final blob = await _sendJson('POST', '$base/git/blobs', {
        'content': localFiles[path],
        'encoding': 'utf-8',
      });
      treeEntries.add({
        'path': path,
        'mode': '100644',
        'type': 'blob',
        'sha': '${(blob as Map)['sha']}',
      });
    }
    final tree = await _sendJson('POST', '$base/git/trees', {
      'base_tree': baseTreeSha,
      'tree': treeEntries,
    });
    final commit = await _sendJson('POST', '$base/git/commits', {
      'message': message,
      'tree': '${(tree as Map)['sha']}',
      'parents': [parentSha],
    });
    final commitSha = '${(commit as Map)['sha']}';
    await _sendJson('PATCH', '$base/git/refs/heads/${link.branch}', {
      'sha': commitSha,
      'force': false,
    });
    return commitSha;
  }
}
