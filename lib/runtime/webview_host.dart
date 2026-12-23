/// One WebView widget + controller that works on Android, macOS and
/// Windows, hiding the two different plugins behind one small API.
///
///  * Android / macOS (and iOS): `webview_flutter`.
///  * Windows: `webview_windows` (WebView2 — requires the Microsoft Edge
///    WebView2 runtime, preinstalled on current Windows 10/11; on older
///    machines without it, [WebViewHostController] calls will fail and
///    the UI should tell the user to install the runtime).
///
/// Both packages are imported in this single file and selected with a
/// runtime [Platform] branch. Compile risk to watch in first CI: the
/// unused package still has to compile for the target platform. Both are
/// Dart-side wrappers (platform code registers separately), so this is
/// expected to compile everywhere, but it is exactly the kind of thing
/// only a real build proves. If CI objects, split this file behind
/// conditional imports.
///
/// Page → Dart messages: pages post JSON strings with
/// `MmCode.postMessage(...)`. On Android/macOS that is a real JavaScript
/// channel; on Windows a shim injected on document creation defines
/// `window.MmCode` on top of `window.chrome.webview.postMessage`, so page
/// code is identical on every platform.
library;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart' as wf;
import 'package:webview_windows/webview_windows.dart' as ww;

/// Controls one [WebViewHost]. Create one controller per host widget and
/// keep it for the widget's lifetime.
///
/// Methods called before the platform view is ready are queued (they wait
/// on an internal completer) and run in call order once it is. If the
/// host widget is never mounted, the futures never complete — always
/// mount the host (hidden runner hosts stay mounted with
/// `visible: false`).
class WebViewHostController {
  final StreamController<String> _messages =
      StreamController<String>.broadcast();
  final Completer<void> _ready = Completer<void>();

  Future<void> Function(String html)? _loadHtmlImpl;
  Future<void> Function(String url)? _loadUrlImpl;
  Future<void> Function(String js)? _runJsImpl;

  /// JSON strings posted by the page via `MmCode.postMessage(...)`.
  Stream<String> get messages => _messages.stream;

  void _emit(String message) {
    if (!_messages.isClosed) _messages.add(message);
  }

  void _markReady({
    required Future<void> Function(String html) loadHtml,
    required Future<void> Function(String url) loadUrl,
    required Future<void> Function(String js) runJs,
  }) {
    _loadHtmlImpl = loadHtml;
    _loadUrlImpl = loadUrl;
    _runJsImpl = runJs;
    if (!_ready.isCompleted) _ready.complete();
  }

  void _markFailed(Object error) {
    if (!_ready.isCompleted) _ready.completeError(error);
  }

  /// Loads [html] as the page content.
  Future<void> loadHtml(String html) async {
    await _ready.future;
    await _loadHtmlImpl!(html);
  }

  /// Loads [url]. Only `about:blank`, `data:` and `http://127.0.0.1`
  /// navigations are allowed (see [WebViewHost]); anything else is
  /// blocked, keeping the app fully offline.
  Future<void> loadUrl(String url) async {
    await _ready.future;
    await _loadUrlImpl!(url);
  }

  /// Evaluates [js] in the page. The result value is discarded; pages
  /// report back through the message channel.
  Future<void> runJs(String js) async {
    await _ready.future;
    await _runJsImpl!(js);
  }

  /// Replaces the page with an empty document (stops page timers/workers
  /// that belong to the page itself).
  Future<void> blank() => loadHtml(
        '<!DOCTYPE html><html><head><meta charset="utf-8"></head>'
        '<body></body></html>',
      );

  /// Closes the message stream. The host widget should be unmounted too.
  void dispose() {
    unawaited(_messages.close());
  }
}

bool _isAllowedUrl(String url) {
  return url == 'about:blank' ||
      url.startsWith('data:') ||
      url.startsWith('http://127.0.0.1') ||
      url.startsWith('blob:');
}

/// Shim so Windows pages can use the same `MmCode.postMessage` API as
/// the webview_flutter JavaScript channel.
const String _kWindowsShimJs =
    'window.MmCode = { postMessage: function (s) { '
    'window.chrome.webview.postMessage(s); } };';

/// A WebView bound to [controller].
///
/// With `visible: false` the view stays mounted inside [Offstage] so
/// hidden runner pages keep living. Device-verify item: on Android an
/// offstage WebView is expected to keep running JavaScript/workers (it is
/// still attached to the window), but some OEM builds pause rendering —
/// verify on Smith's Redmi Note 13 Pro that a hidden Python run completes
/// while the console pane is showing.
class WebViewHost extends StatefulWidget {
  final WebViewHostController controller;
  final bool visible;

  const WebViewHost({super.key, required this.controller, this.visible = true});

  @override
  State<WebViewHost> createState() => _WebViewHostState();
}

class _WebViewHostState extends State<WebViewHost> {
  wf.WebViewController? _flutterController;
  ww.WebviewController? _windowsController;
  StreamSubscription<dynamic>? _windowsMessageSub;
  StreamSubscription<String>? _windowsUrlSub;
  bool _windowsRedirecting = false;
  Object? _initError;

  @override
  void initState() {
    super.initState();
    if (Platform.isWindows) {
      unawaited(_initWindows());
    } else {
      _initFlutter();
    }
  }

  void _initFlutter() {
    final controller = wf.WebViewController()
      ..setJavaScriptMode(wf.JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'MmCode',
        onMessageReceived: (message) =>
            widget.controller._emit(message.message),
      )
      ..setNavigationDelegate(
        wf.NavigationDelegate(
          onNavigationRequest: (request) => _isAllowedUrl(request.url)
              ? wf.NavigationDecision.navigate
              : wf.NavigationDecision.prevent,
        ),
      );
    _flutterController = controller;
    widget.controller._markReady(
      loadHtml: (html) => controller.loadHtmlString(html),
      loadUrl: (url) => controller.loadRequest(Uri.parse(url)),
      runJs: (js) => controller.runJavaScript(js),
    );
  }

  Future<void> _initWindows() async {
    final controller = ww.WebviewController();
    _windowsController = controller;
    try {
      await controller.initialize();
      await controller.addScriptToExecuteOnDocumentCreated(_kWindowsShimJs);
      _windowsMessageSub = controller.webMessage.listen((dynamic message) {
        // The shim posts strings; anything else is JSON-encoded defensively.
        widget.controller._emit(message is String ? message : '$message');
      });
      // webview_windows has no navigation delegate, so blocking is
      // best-effort: watch the URL stream and bounce disallowed
      // navigations back to a blank page. A page could briefly start
      // loading an external URL before this fires — acceptable here
      // because runner/preview pages are our own and their CSP blocks
      // network access anyway. Documented limitation.
      _windowsUrlSub = controller.url.listen((url) {
        if (_windowsRedirecting || url.isEmpty || _isAllowedUrl(url)) return;
        _windowsRedirecting = true;
        unawaited(
          controller
              .loadStringContent('<!DOCTYPE html><html><body></body></html>')
              .whenComplete(() => _windowsRedirecting = false),
        );
      });
      widget.controller._markReady(
        loadHtml: (html) => controller.loadStringContent(html),
        loadUrl: (url) => controller.loadUrl(url),
        runJs: (js) async {
          await controller.executeScript(js);
        },
      );
      if (mounted) setState(() {});
    } catch (error) {
      // Most likely the WebView2 runtime is missing on this machine.
      _initError = error;
      widget.controller._markFailed(error);
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    unawaited(_windowsMessageSub?.cancel() ?? Future<void>.value());
    unawaited(_windowsUrlSub?.cancel() ?? Future<void>.value());
    final windows = _windowsController;
    if (windows != null) unawaited(windows.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Widget child;
    if (_initError != null) {
      child = const Center(
        child: Text(
          'WebView ကို စတင်၍ မရပါ။ Windows တွင် Microsoft Edge WebView2 '
          'Runtime လိုအပ်ပါသည်။\n'
          '(Could not start the WebView. On Windows, the Microsoft Edge '
          'WebView2 Runtime is required.)',
          textAlign: TextAlign.center,
        ),
      );
    } else if (Platform.isWindows) {
      final controller = _windowsController;
      child = controller == null || !controller.value.isInitialized
          ? const SizedBox.expand()
          : ww.Webview(controller);
    } else {
      final controller = _flutterController;
      child = controller == null
          ? const SizedBox.expand()
          : wf.WebViewWidget(controller: controller);
    }
    return Offstage(offstage: !widget.visible, child: child);
  }
}
