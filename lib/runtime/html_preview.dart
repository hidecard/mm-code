/// HTML/CSS/JS preview: learner code in a visible WebView. The
/// document itself is assembled offline, but learner code may use
/// the internet (see CSP note below).
///
/// The document is assembled by [buildHtmlDocument]: learner CSS inlined
/// in a `<style>` tag, learner HTML as the body, learner JS in a
/// `<script>` at the end of the body. A CSP meta tag blocks all network
/// access to remote scripts/styles (`default-src 'none'`; only
/// inline style/script), while `connect-src https:` (+ loopback
/// http) and remote `img-src https:` let learner apps call real
/// APIs and show remote images (Smith v1.3.3: axios to
/// api.github.com died with "Network Error" under the old policy).
/// Preview code can therefore access the internet when online.
/// The WebView host additionally blocks navigation
/// away from about:blank/data:/127.0.0.1. Console output and page errors
/// are captured and posted through the `MmCode` channel as
/// {"type":"console","level":...,"text":...} so the UI can show a
/// console pane under the preview.
///
/// Native JS dialogs must NEVER appear (Smith, 2026-12-24: a native
/// Android WebView prompt() dialog kept showing over a blank HTML
/// project — "ဒီကောင်ကြီးက ပြပြနေလို့ပါ"). [buildDialogBridgeJs] is
/// injected in <head>, before any learner code, and overrides
/// window.prompt/alert/confirm:
///  * alert() posts {"type":"alert"} -> shown in the console pane.
///  * prompt()/confirm() consume queued answers (dialogInputs); with
///    an empty queue they throw a sentinel, the error listener posts
///    {"type":"needInput","kind":"prompt"|"confirm"}, Dart collects
///    the answer in-app (pinned input bar / OK-Cancel dialog) and
///    re-runs the preview with the answer queued — the same
///    collect-and-re-run model as the JS runner (runner_pages.dart),
///    because a synchronous prompt() cannot await Dart inside a
///    WebView without a native dialog. Side effects before the
///    prompt repeat on re-run (fresh document each time).
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';

import '../domain/npm_packages.dart';
import 'webview_host.dart';

/// Console/error capture injected before learner code runs.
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

/// JS that overrides window.prompt/alert/confirm so the preview
/// WebView never shows a native dialog. [inputs] are queued answers
/// collected in-app, consumed in order (confirm answers are the
/// strings 'true'/'false'). Pure function — unit-tested.
String buildDialogBridgeJs(List<String> inputs) {
  final queue = jsonEncode(inputs);
  return '''
(function () {
  var queue = $queue;
  function post(msg) {
    try {
      if (window.MmCode && window.MmCode.postMessage) {
        window.MmCode.postMessage(JSON.stringify(msg));
      }
    } catch (e) { /* channel absent: stay silent */ }
  }
  window.alert = function (m) {
    post({ type: 'alert', text: String(m == null ? '' : m) });
  };
  window.prompt = function (message, defaultValue) {
    if (queue.length > 0) return queue.shift();
    throw {
      __mmNeedInput: true,
      kind: 'prompt',
      prompt: String(message == null ? '' : message),
      defaultValue: String(defaultValue == null ? '' : defaultValue)
    };
  };
  window.confirm = function (message) {
    if (queue.length > 0) return queue.shift() === 'true';
    throw {
      __mmNeedInput: true,
      kind: 'confirm',
      prompt: String(message == null ? '' : message),
      defaultValue: ''
    };
  };
})();
''';
}

String _escapeClosingTag(String code, String tag) {
  // A literal </script> inside learner JS would end the script element
  // early; <\/script> is equivalent inside JS strings/comments and
  // harmless elsewhere in practice. Same for </style> in CSS.
  return code.replaceAllMapped(
    RegExp('</$tag', caseSensitive: false),
    (match) => '<\\/$tag',
  );
}

/// Builds the full preview document from learner [html] (body fragment),
/// [css] and [js]. Pure function — unit-tested.
String buildHtmlDocument({
  required String html,
  required String css,
  required String js,

  /// Queued prompt()/confirm() answers collected in-app (see
  /// [buildDialogBridgeJs]). Empty on first preview run.
  List<String> dialogInputs = const [],

  /// Installed npm vendor bundles; script.js imports of them are
  /// rewritten to the inlined registry.
  Map<String, String> npmBundles = const {},
}) {
  final safeCss = _escapeClosingTag(css, 'style');
  final safeJs = _escapeClosingTag(applyNpmImports(js, npmBundles), 'script');
  return '''
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline' 'unsafe-eval'; connect-src https: http://127.0.0.1:* http://localhost:*; img-src data: blob: https:; font-src data: https:; media-src data: blob: https:">
<style>
$safeCss
</style>
<script>
$_kConsoleCaptureJs
</script>
<script>
${buildDialogBridgeJs(dialogInputs)}
</script>
</head>
<body>
$html
<script>
$safeJs
</script>
</body>
</html>
''';
}

/// Visible preview of learner HTML/CSS/JS with console capture.
///
/// Reloads only when the content actually changes (compared by value),
/// so rebuilds with the same code do not restart the page.
class HtmlPreview extends StatefulWidget {
  final String html;
  final String css;
  final String js;

  /// Called for console.log/info/warn/error/debug and page errors.
  final void Function(String level, String text)? onConsole;

  /// Queued prompt()/confirm() answers (see [buildDialogBridgeJs]).
  final List<String> dialogInputs;

  /// prompt()/confirm() in learner code needs an answer collected
  /// in-app (never a native dialog). [isConfirm] true for confirm().
  final void Function(String prompt, bool isConfirm, String defaultValue)?
      onNeedInput;

  /// alert() in learner code: show in the console/output area.
  final void Function(String text)? onAlert;
  final Map<String, String> npmBundles;

  const HtmlPreview({
    super.key,
    required this.html,
    required this.css,
    required this.js,
    this.onConsole,
    this.dialogInputs = const [],
    this.onNeedInput,
    this.onAlert,
    this.npmBundles = const {},
  });

  @override
  State<HtmlPreview> createState() => _HtmlPreviewState();
}

class _HtmlPreviewState extends State<HtmlPreview> {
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
  void didUpdateWidget(HtmlPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    _loadIfChanged();
  }

  void _loadIfChanged() {
    final document = buildHtmlDocument(
      html: widget.html,
      css: widget.css,
      js: widget.js,
      dialogInputs: widget.dialogInputs,
      npmBundles: widget.npmBundles,
    );
    // Content-hash comparison: identical code must not reload the page.
    if (document.hashCode == _loadedDocument.hashCode &&
        document == _loadedDocument) {
      return;
    }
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
