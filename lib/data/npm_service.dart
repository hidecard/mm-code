/// npm install service: downloads a browser ESM bundle from a CDN
/// and stores it in the project as `vendor/<name>.js`.
///
/// Internet is REQUIRED for install (the terminal/UI say so).
/// After install the bundle lives in the project files, so
/// preview/run works offline. Dependencies referenced by the
/// bundle (bare imports other than react/react-dom/vue) are
/// installed recursively, depth/size capped honestly.
library;

import '../domain/npm_packages.dart';
import 'http_fetch.dart';

class NpmInstallOutcome {
  /// Files to merge into the project (vendor bundles + package.json).
  final Map<String, String> filesToWrite;

  /// Packages actually downloaded (requested + dependencies).
  final List<String> installedNames;

  /// Human-readable log lines for the terminal.
  final List<String> log;
  const NpmInstallOutcome({
    required this.filesToWrite,
    required this.installedNames,
    required this.log,
  });
}

class NpmService {
  NpmService({HttpFetcher? fetcher})
      : _fetch = fetcher ?? makeHttpFetcher();

  final HttpFetcher _fetch;

  /// Per-bundle cap: bigger bundles are rejected honestly instead
  /// of bloating the project DB.
  static const int maxBundleChars = 2 * 1024 * 1024;
  static const int maxDependencyDepth = 3;
  static const int maxPackagesPerInstall = 12;

  /// Download [spec] (+ recursive deps) and return files to write
  /// into [projectFiles]. Throws with a real error message on
  /// failure — nothing is written by this method itself.
  Future<NpmInstallOutcome> install(
    NpmSpec spec, {
    required Map<String, String> projectFiles,
    required String projectName,
  }) async {
    final log = <String>[
      'npm install ${spec.display} — internet နဲ့ download လုပ်နေပါတယ်…',
    ];
    final written = <String, String>{};
    final installed = <String>[];
    String? resolvedVersion;
    final queue = <(NpmSpec, int)>[(spec, 0)];
    final seen = <String>{};

    while (queue.isNotEmpty) {
      final (current, depth) = queue.removeAt(0);
      if (!seen.add(current.name)) continue;
      if (installed.length >= maxPackagesPerInstall) {
        log.add('⚠ dependency များလွန်းလို့ ${current.name} ကို '
            'ကျော်လိုက်ပါတယ် (limit $maxPackagesPerInstall)။');
        continue;
      }
      final code = await _downloadBundle(current, log);
      if (code.length > maxBundleChars) {
        throw Exception(
            '${current.name} bundle too large (${code.length} chars, '
            'limit $maxBundleChars)');
      }
      written[current.vendorPath] = code;
      installed.add(current.name);
      if (current.name == spec.name) {
        resolvedVersion = resolvedBundleVersion(code, current.name);
      }
      log.add('✓ ${current.name} (${(code.length / 1024).toStringAsFixed(0)} KB) '
          '→ ${current.vendorPath}');

      if (depth < maxDependencyDepth) {
        for (final depSpec in vendorImportSpecifiers(code)) {
          final root = npmRootName(depSpec);
          if (root == 'react' || root == 'react-dom' || root == 'vue') {
            continue; // bundled framework globals
          }
          if (seen.contains(root)) continue;
          if (projectFiles.containsKey(vendorPathFor(root)) &&
              !written.containsKey(vendorPathFor(root))) {
            continue; // already installed in the project
          }
          final dep = parseNpmSpec(root);
          if (dep != null) queue.add((dep, depth + 1));
        }
      }
    }

    written['package.json'] = mergePackageJson(
      projectFiles['package.json'],
      spec,
      projectName,
      resolvedVersion: resolvedVersion,
    );
    log.add('package.json dependencies ထဲ ${spec.name}'
        '${resolvedVersion == null ? '' : '@^$resolvedVersion'} '
        'ထည့်ပြီးပါပြီ (package.json updated)');
    log.add('ပြီးပါပြီ — import ... from \'${spec.name}\' လို့ သုံးလို့ရပါပြီ။ '
        '(Installed. Works offline now.)');
    return NpmInstallOutcome(
      filesToWrite: written,
      installedNames: installed,
      log: log,
    );
  }

  Future<String> _downloadBundle(NpmSpec spec, List<String> log) async {
    Object? lastError;
    for (final url in npmBundleUrls(spec)) {
      try {
        final code = await _fetchBundleCode(url, depth: 0);
        if (code != null && code.trim().isNotEmpty) return code;
        lastError = Exception('Empty bundle from $url');
      } catch (e) {
        lastError = e;
        log.add('… $url မရပါ၊ နောက် CDN ကြိုးစားနေပါတယ်');
      }
    }
    throw Exception('npm download failed for ${spec.display}: $lastError');
  }

  /// Fetch bundle code, following esm.sh-style re-export entries
  /// (`export * from "/pkg@1/es2022/pkg.bundle.mjs"`) up to 3 hops.
  Future<String?> _fetchBundleCode(String url, {required int depth}) async {
    final result = await _fetch('GET', Uri.parse(url));
    if (result.statusCode == 404) {
      throw Exception('404 package not found: $url');
    }
    if (!result.ok) {
      throw Exception('HTTP ${result.statusCode} from $url');
    }
    final code = result.bodyText;
    if (depth < 3) {
      final reExport = RegExp(
        r'''^\s*(?:export\s+(?:\*|\{[^}]*\})\s+from|import)\s*["']([^"']+)["'];?\s*$''',
        multiLine: true,
      ).firstMatch(code.trim());
      final onlyReExport = code.trim().length < 2000 && reExport != null;
      if (onlyReExport) {
        final target = Uri.parse(url).resolve(reExport.group(1)!);
        return _fetchBundleCode(target.toString(), depth: depth + 1);
      }
    }
    return code;
  }
}
