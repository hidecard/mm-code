/// Build the single-document preview/dist bundle for a Vite
/// project file set (created by `npm create vite` in the
/// terminal, or a Vite template project).
///
/// Detection by entry file:
///  * src/App.vue  -> Vue document (bundled Vue global)
///  * src/App.jsx / src/App.tsx -> React document (bundled
///    React globals; .tsx gets simple TS stripping, labelled —
///    no tsc in-app)
///  * src/main.js / src/main.ts + index.html -> vanilla HTML
///    document (index.html body + src/style.css + entry JS)
///
/// The same document is the editor Preview and the terminal
/// `npm run build` output (dist/index.html): one self-contained
/// HTML file with framework + learner JS/CSS inlined. It is NOT
/// real Vite output (no Node) — callers label it as in-app build.
library;

import 'package:flutter/services.dart' show rootBundle;

import '../domain/npm_packages.dart';
import '../domain/project_assets.dart';
import '../domain/vite_create.dart';
import 'framework_preview.dart';
import 'html_preview.dart';

/// Which pipeline a project file set previews through, or null
/// when it has no recognizable Vite entry.
String? viteEntryKind(Map<String, String> files) {
  if (files.containsKey('src/App.vue') || files.containsKey('App.vue')) {
    return 'vue';
  }
  if (files.containsKey('src/App.jsx') ||
      files.containsKey('src/App.tsx') ||
      files.containsKey('App.jsx') ||
      files.containsKey('App.tsx')) {
    return 'react';
  }
  if (files.containsKey('src/main.js') || files.containsKey('src/main.ts')) {
    return 'vanilla';
  }
  return null;
}

bool _isTypeScriptProject(Map<String, String> files) =>
    files.containsKey('tsconfig.json') ||
    files.keys.any((f) => f.endsWith('.tsx') || f.endsWith('.ts'));

String _companionCss(Map<String, String> files) => inlineAssetReferences(
  [
    files['src/index.css'] ?? '',
    files['src/App.css'] ?? '',
    files['src/style.css'] ?? '',
    files['style.css'] ?? '',
  ].where((c) => c.isNotEmpty).join('\n'),
  files,
);

/// Build the preview/dist document, or null when [files] has no
/// Vite entry (caller falls back to its own handling).
Future<String?> buildViteDocument(
  Map<String, String> files, {
  List<String> dialogInputs = const [],
}) async {
  final kind = viteEntryKind(files);
  if (kind == null) return null;
  final ts = _isTypeScriptProject(files);
  final css = _companionCss(files);
  final bundles = npmVendorBundles(files);
  switch (kind) {
    case 'vue':
      var code = files['src/App.vue'] ?? files['App.vue']!;
      if (ts || code.contains('lang="ts"')) {
        code = stripSimpleTypeScript(code);
      }
      return buildVueDocument(
        code: inlineAssetReferences(code, files),
        vueJs: await rootBundle.loadString(
          'assets/framework/vue.global.prod.js',
        ),
        css: css,
        dialogInputs: dialogInputs,
        npmBundles: bundles,
      );
    case 'react':
      var code =
          files['src/App.jsx'] ??
          files['src/App.tsx'] ??
          files['App.jsx'] ??
          files['App.tsx']!;
      if (ts) code = stripSimpleTypeScript(code);
      return buildReactDocument(
        code: inlineAssetReferences(code, files),
        reactJs: await rootBundle.loadString(
          'assets/framework/react.production.min.js',
        ),
        reactDomJs: await rootBundle.loadString(
          'assets/framework/react-dom.production.min.js',
        ),
        css: css,
        dialogInputs: dialogInputs,
        npmBundles: bundles,
      );
    default: // vanilla
      var js = files['src/main.js'] ?? files['src/main.ts']!;
      if (ts) js = stripSimpleTypeScript(js);
      js = stripRelativeImports(js);
      final indexHtml = files['index.html'] ?? '<div id="root"></div>';
      return buildHtmlDocument(
        html: inlineAssetReferences(htmlBodyFragment(indexHtml), files),
        css: css,
        js: inlineAssetReferences(js, files),
        dialogInputs: dialogInputs,
        npmBundles: bundles,
      );
  }
}
