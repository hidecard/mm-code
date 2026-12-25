/// React (JSX) and Vue preview: learner code in a visible WebView.
/// The framework libraries are offline, but learner code may use
/// the internet (see CSP note in [_document]).
///
/// The framework libraries are bundled assets
/// (`assets/framework/react.production.min.js`,
/// `react-dom.production.min.js`, `vue.global.prod.js` — see
/// `assets/framework/LICENSES.md` for pinned versions); the caller
/// loads them with rootBundle and passes their source to the pure
/// document builders here, which inline them into the document. No
/// No CDN for the libraries themselves. The CSP is
/// `default-src 'none'` with inline script/style and data: images,
/// plus `connect-src https:` (+ loopback http) and remote
/// `img-src https:` so learner apps can call real APIs (Smith
/// v1.3.3: a Vite+axios GitHub Finder died with "Network Error"
/// because connect-src fell back to 'none') — exactly like the
/// HTML preview (html_preview.dart), whose dialog bridge is reused
/// so prompt/alert/confirm never show a native dialog. Preview
/// code can therefore access the internet when the device is
/// online; remote scripts/styles stay blocked.
///
/// Learner conveniences:
///  * React: JSX is transformed by transformJsx (domain layer);
///    hooks are pre-destructured (`useState`, `useEffect`, ...);
///    if the code defines `App` and never calls `createRoot`, it
///    is auto-rendered into `#root`. `import ... from 'react'`
///    (or 'react-dom' / 'vue') lines are stripped, since the
///    libraries are already globals.
///  * Vue: `createApp`, `ref`, `reactive`, ... are
///    pre-destructured; single-file components
///    (`<template>`/`<script>`/`<style>`) go through
///    transformVueSfc; an `App` options object that is never
///    mounted is auto-mounted on `#root`.
///
/// Runtime errors in learner code are caught and reported through
/// the console channel (and shown in the preview) instead of
/// leaving a blank page; the dialog bridge's needInput sentinel is
/// rethrown so the collect-and-re-run input flow still works. A
/// JSX transform error is reported the same way rather than
/// throwing out of the builder, so the preview always renders
/// something the learner can act on.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';

import '../domain/jsx_transform.dart';
import '../domain/npm_packages.dart';
import 'html_preview.dart';
import 'webview_host.dart';

/// Console/error capture injected before any other script. Same
/// pattern (and wire format) as html_preview.dart, whose copy is
/// private to that library.
const String _kConsoleCaptureJs = r'''
(function () {
  function send(level, text) {
    try {
      if (window.MmCode && window.MmCode.postMessage) {
        window.MmCode.postMessage(JSON.stringify(
          { type: 'console', level: level, text: text }));
      }
    } catch (e) { /* channel absent: stay silent */ }
  }
  function fmt(a) {
    if (typeof a === 'string') return a;
    if (a === undefined) return 'undefined';
    if (a === null) return 'null';
    if (a instanceof Error) return a.name + ': ' + a.message;
    if (typeof a === 'object') {
      try { return JSON.stringify(a); } catch (e) { return String(a); }
    }
    return String(a);
  }
  ['log', 'info', 'warn', 'error', 'debug'].forEach(function (level) {
    var original = console[level] ? console[level].bind(console) : null;
    console[level] = function () {
      var parts = [];
      for (var i = 0; i < arguments.length; i++) parts.push(fmt(arguments[i]));
      send(level, parts.join(' '));
      if (original) original.apply(null, arguments);
    };
  });
  window.addEventListener('error', function (e) {
    var err = e.error;
    if (err && err.__mmNeedInput) {
      try {
        if (window.MmCode && window.MmCode.postMessage) {
          window.MmCode.postMessage(JSON.stringify({
            type: 'needInput',
            kind: err.kind || 'prompt',
            prompt: err.prompt || '',
            defaultValue: err.defaultValue || ''
          }));
        }
      } catch (ignored) { /* channel absent */ }
      e.preventDefault();
      return;
    }
    send('error', (e.message || 'Error') +
      (e.lineno ? ' (line ' + e.lineno + ')' : ''));
  });
  window.addEventListener('unhandledrejection', function (e) {
    send('error', 'Unhandled promise rejection: ' + fmt(e.reason));
  });
})();
''';

/// Error handler wrapped around learner code. The needInput
/// sentinel must escape to the window error listener above;
/// everything else is reported to the console pane and shown in
/// the preview so the learner is never staring at a blank page.
const String _kCatchJs = r'''
} catch (__mmError) {
  if (__mmError && __mmError.__mmNeedInput) { throw __mmError; }
  var __mmText = (__mmError && __mmError.name ? __mmError.name + ': ' : '') +
    (__mmError && __mmError.message ? __mmError.message : String(__mmError));
  console.error(__mmText);
  var __mmRoot = document.getElementById('root');
  if (__mmRoot && !__mmRoot.hasChildNodes()) {
    var __mmPre = document.createElement('pre');
    __mmPre.style.color = '#c62828';
    __mmPre.style.whiteSpace = 'pre-wrap';
    __mmPre.style.fontFamily = 'monospace';
    __mmPre.textContent = __mmText;
    __mmRoot.appendChild(__mmPre);
  }
}
''';

String _escapeClosingTag(String code, String tag) {
  // A literal </script> inside inlined JS would end the script
  // element early; <\/script> is equivalent inside JS strings and
  // comments. Same approach as html_preview.dart.
  return code.replaceAllMapped(
    RegExp('</$tag', caseSensitive: false),
    (match) => '<\\/$tag',
  );
}

String _document({
  required String css,
  required List<String> libraryScripts,
  required String learnerJs,
  required List<String> dialogInputs,
  bool allowEval = false,
}) {
  // Vue's runtime template compiler compiles `template:` strings
  // with new Function(), which CSP blocks without 'unsafe-eval'
  // (Smith phone v1.3.0: App.vue preview EvalError). Allow it ONLY
  // in the Vue document; React/HTML previews keep the stricter
  // policy. connect-src/img-src allow https (learner API calls
  // and remote images); everything else stays default-src 'none'.
  final scriptSrc =
      allowEval ? "'unsafe-inline' 'unsafe-eval'" : "'unsafe-inline'";
  final libraries = libraryScripts
      .map((js) => '<script>\n${_escapeClosingTag(js, 'script')}\n</script>')
      .join('\n');
  return '''
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src $scriptSrc; style-src 'unsafe-inline'; connect-src https: http://127.0.0.1:* http://localhost:*; img-src data: blob: https:; font-src data: https:; media-src data: blob: https:">
<style>
${_escapeClosingTag(css, 'style')}
</style>
<script>
$_kConsoleCaptureJs
</script>
<script>
${buildDialogBridgeJs(dialogInputs)}
</script>
$libraries
</head>
<body>
<div id="root"></div>
<div id="app"></div>
<script>
try {
${_escapeClosingTag(learnerJs, 'script')}
$_kCatchJs</script>
</body>
</html>
''';
}

/// Removes `import ... from 'react' | 'react-dom' | 'vue'` lines.
/// Lessons copied from the web often start with them, but the
/// libraries are already inlined as globals (and a classic script
/// cannot contain import declarations). Imports of anything else
/// are left alone and will error visibly in the console.
String _stripFrameworkImports(String code) {
  final fromImport = RegExp(
    r'''^[ \t]*import[ \t]+[\w\s{},*]+?[ \t]from[ \t]*['"](?:react|react-dom|vue)['"];?[ \t]*$''',
    multiLine: true,
  );
  final sideEffectImport = RegExp(
    r'''^[ \t]*import[ \t]*['"](?:react|react-dom|vue)['"];?[ \t]*$''',
    multiLine: true,
  );
  return code.replaceAll(fromImport, '').replaceAll(sideEffectImport, '');
}

/// Whether [code] defines an `App` component/options object.
bool _definesApp(String code) {
  return RegExp(
    r'\bfunction\s+App\s*\(|\b(?:const|let|var)\s+App\s*=|\bclass\s+App\b',
  ).hasMatch(code);
}

/// Builds the React preview document. Pure function — unit-tested.
///
/// [reactJs] / [reactDomJs] are the bundled UMD production builds
/// (caller loads them from assets; nothing is fetched here).
/// [code] may contain JSX; hooks are pre-destructured from React.
/// If [code] defines `App` and does not call `createRoot` (or the
/// legacy `ReactDOM.render`), `App` is auto-rendered into `#root`.
String buildReactDocument({
  required String code,
  required String reactJs,
  required String reactDomJs,
  String css = '',
  List<String> dialogInputs = const [],

  /// Installed npm vendor bundles (name -> code) from the project
  /// `vendor/` folder; learner imports are rewritten to them.
  Map<String, String> npmBundles = const {},
}) {
  // Strip module syntax first (export default App etc. — Smith
  // v1.3.2 SyntaxError 'export'), rewrite imports, JSX-transform
  // ONLY the learner code. Vendor bundles go in the registry
  // prelude untransformed (running the JSX transformer over a
  // minified bundle can mangle it).
  final stripped =
      rewriteNpmImports(_stripFrameworkImports(stripModuleExports(code)));
  String learnerJs;
  try {
    learnerJs = transformJsx(stripped);
  } on FormatException catch (error) {
    // Surface the JSX error in the preview/console instead of
    // throwing: the learner sees what to fix.
    learnerJs = 'throw new Error(${jsonEncode(error.message)});';
  }
  final hasApp = _definesApp(stripped);
  final hasDefault = stripped.contains('__mmDefaultExport');
  final autoRender = (hasApp || hasDefault) &&
      !stripped.contains('createRoot') &&
      !stripped.contains('ReactDOM.render');
  final script = StringBuffer()
    ..writeln(
      'const {useState, useEffect, useRef, useMemo, useCallback, '
      'useContext, createContext, Fragment} = React;',
    )
    ..writeln(npmRegistryPrelude(stripped, npmBundles))
    ..writeln(learnerJs);
  if (autoRender) {
    script.writeln(
      "ReactDOM.createRoot(document.getElementById('root'))"
      '.render(React.createElement(${hasApp ? 'App' : '__mmDefaultExport'}));',
    );
  }
  return _document(
    css: css,
    libraryScripts: [reactJs, reactDomJs],
    learnerJs: script.toString(),
    dialogInputs: dialogInputs,
    // Some npm bundles compile code at runtime (new Function).
    allowEval: npmBundles.isNotEmpty,
  );
}

/// Builds the Vue preview document. Pure function — unit-tested.
///
/// [vueJs] is the bundled global production build. [code] may be a
/// single-file component (see transformVueSfc; its `<style>` is
/// merged after [css]) or plain JavaScript using the
/// pre-destructured `createApp`/`ref`/`reactive`/`computed`/
/// `watch`/`onMounted`. If [code] defines an `App` options object
/// but never calls `createApp` or `.mount(`, it is auto-mounted
/// on `#root`.
String buildVueDocument({
  required String code,
  required String vueJs,
  String css = '',
  List<String> dialogInputs = const [],
  Map<String, String> npmBundles = const {},
}) {
  final sfc = transformVueSfc(code);
  final learnerJs = rewriteNpmImports(
      _stripFrameworkImports(stripModuleExports(sfc.js)));
  final mergedCss = [css, sfc.css].where((part) => part.isNotEmpty).join('\n');
  final autoMount =
      _definesApp(learnerJs) &&
      !learnerJs.contains('createApp') &&
      !learnerJs.contains('.mount(');
  final script = StringBuffer()
    ..writeln(
      'const {createApp, ref, reactive, computed, watch, onMounted} = Vue;',
    )
    ..writeln(npmRegistryPrelude(learnerJs, npmBundles))
    ..writeln(learnerJs);
  if (autoMount) {
    script.writeln("Vue.createApp(App).mount('#root');");
  }
  return _document(
    css: mergedCss,
    libraryScripts: [vueJs],
    learnerJs: script.toString(),
    dialogInputs: dialogInputs,
    allowEval: true,
  );
}

/// Visible React/Vue preview of a document built by
/// [buildReactDocument] / [buildVueDocument], with console capture
/// and the no-native-dialog bridge, mirroring HtmlPreview.
///
/// Reloads only when [document] actually changes (compared by
/// value), so rebuilds with the same code do not restart the page.
class FrameworkPreview extends StatefulWidget {
  /// Full HTML document from a builder above.
  final String document;

  /// Called for console.log/info/warn/error/debug and page errors.
  final void Function(String level, String text)? onConsole;

  /// prompt()/confirm() in learner code needs an answer collected
  /// in-app (never a native dialog). [isConfirm] true for confirm().
  final void Function(String prompt, bool isConfirm, String defaultValue)?
  onNeedInput;

  /// alert() in learner code: show in the console/output area.
  final void Function(String text)? onAlert;

  const FrameworkPreview({
    super.key,
    required this.document,
    this.onConsole,
    this.onNeedInput,
    this.onAlert,
  });

  @override
  State<FrameworkPreview> createState() => _FrameworkPreviewState();
}

class _FrameworkPreviewState extends State<FrameworkPreview> {
  final WebViewHostController _controller = WebViewHostController();
  StreamSubscription<String>? _subscription;
  String _loadedDocument = '';

  @override
  void initState() {
    super.initState();
    _subscription = _controller.messages.listen(_onMessage);
    _loadIfChanged();
  }

  @override
  void didUpdateWidget(FrameworkPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    _loadIfChanged();
  }

  void _loadIfChanged() {
    final document = widget.document;
    // Content comparison: identical document must not reload.
    if (document == _loadedDocument) return;
    _loadedDocument = document;
    unawaited(_controller.loadHtml(document));
  }

  void _onMessage(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      switch (decoded['type']) {
        case 'console':
          widget.onConsole?.call(
            '${decoded['level'] ?? 'log'}',
            '${decoded['text'] ?? ''}',
          );
          break;
        case 'alert':
          widget.onAlert?.call('${decoded['text'] ?? ''}');
          break;
        case 'needInput':
          widget.onNeedInput?.call(
            '${decoded['prompt'] ?? ''}',
            decoded['kind'] == 'confirm',
            '${decoded['defaultValue'] ?? ''}',
          );
          break;
      }
    } catch (_) {
      // Not a bridge message; ignore.
    }
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel() ?? Future<void>.value());
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return WebViewHost(controller: _controller, visible: true);
  }
}
