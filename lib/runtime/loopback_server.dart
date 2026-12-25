/// Tiny loopback HTTP server that feeds the Python runner page.
///
/// Why a server at all: Pyodide loads `pyodide.asm.wasm` and
/// `python_stdlib.zip` with fetch/XHR, which `file://` and `data:` pages
/// cannot do reliably inside a WebView. Serving the bundled assets from
/// `http://127.0.0.1:<random port>/t/<random token>/…` gives the worker a
/// normal HTTP origin while staying fully offline — the socket binds to
/// loopback only and the unguessable token prefix stops other local apps
/// from casually fetching the assets.
///
/// Routes (GET only, everything else 404/405, no directory listing):
///  * `runner/python.html` — [kPythonRunnerHtml]
///  * `runner/pyworker.js` — [kPythonWorkerJs]
///  * `runner/js.html`     — [kJsRunnerHtml] (the JS runner normally
///    loads its page from a string; the route exists for symmetry)
///  * `pyodide/<file>`     — one of the bundled Pyodide 314.0.8 assets,
///    read from the Flutter asset bundle.
///
/// Every response carries COOP + COEP `credentialless` + CORP headers
/// so the page is cross-origin isolated, which enables
/// SharedArrayBuffer (interactive input + interrupt buffer) if the
/// WebView allows it. `credentialless` (not `require-corp`) so pip /
/// micropip can still fetch wheels from the Pyodide CDN / PyPI
/// without CORP headers; if a WebView does not understand
/// `credentialless`, isolation/SAB is lost and input falls back to
/// queued collect-and-re-run — Python still runs. http://127.0.0.1
/// is a secure context.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;

import 'runner_pages.dart';

/// The only files served from `assets/pyodide/`. A whitelist (instead of
/// joining the request path) makes path traversal impossible.
const Map<String, String> _kPyodideFiles = {
  'pyodide.js': 'text/javascript; charset=utf-8',
  'pyodide.mjs': 'text/javascript; charset=utf-8',
  'pyodide.asm.mjs': 'text/javascript; charset=utf-8',
  'pyodide.asm.wasm': 'application/wasm',
  'python_stdlib.zip': 'application/zip',
  'pyodide-lock.json': 'application/json; charset=utf-8',
  'LICENSE-MPL-2.0.txt': 'text/plain; charset=utf-8',
};

/// UTF-8 bytes for a runner page/script body.
///
/// Regression guard (Smith phone v1.3.2): bodies were sent as Dart
/// `.codeUnits`, which truncates UTF-16 code units to bytes. The
/// Burmese text in `pyworker.js` became NUL/control bytes, the
/// worker script failed to parse, and the page only saw a
/// messageless worker error at worker-starting. Always UTF-8.
List<int> encodeRunnerBody(String body) => utf8.encode(body);

class LoopbackAssetServer {
  HttpServer? _server;
  String _token = '';

  /// Recent requests as `GET runner/python.html -> 200` (token
  /// never logged). Diagnostics: if this stays empty on the
  /// phone, the WebView never reached the server (cleartext /
  /// navigation block); 404s pinpoint missing assets.
  final List<String> requestLog = [];

  /// Whether the server is currently listening.
  bool get isRunning => _server != null;

  /// The bound port, or 0 when not running.
  int get port => _server?.port ?? 0;

  /// Starts the server (idempotent: calling again while running returns
  /// the existing port) and returns the port.
  Future<int> start() async {
    final existing = _server;
    if (existing != null) return existing.port;

    final random = Random.secure();
    _token = List<int>.generate(16, (_) => random.nextInt(256))
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    server.listen(_handle, onError: (Object _) {
      // A single bad request must not kill the server; the response
      // handling below already guards its own errors.
    });
    return server.port;
  }

  /// Full URL for a route such as `runner/python.html`.
  /// Only meaningful after [start].
  String url(String path) {
    final clean = path.startsWith('/') ? path.substring(1) : path;
    return 'http://127.0.0.1:$port/t/$_token/$clean';
  }

  /// Stops listening. Safe to call when not running.
  Future<void> stop() async {
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }

  Future<void> _handle(HttpRequest request) async {
    try {
      if (request.method != 'GET') {
        await _send(request, HttpStatus.methodNotAllowed, 'text/plain',
            encodeRunnerBody('Method not allowed'));
        return;
      }

      final prefix = '/t/$_token/';
      final path = request.uri.path;
      if (!path.startsWith(prefix)) {
        await _notFound(request);
        return;
      }
      final route = path.substring(prefix.length);

      switch (route) {
        case 'runner/python.html':
          await _send(request, HttpStatus.ok, 'text/html; charset=utf-8',
              encodeRunnerBody(kPythonRunnerHtml));
        case 'runner/js.html':
          await _send(request, HttpStatus.ok, 'text/html; charset=utf-8',
              encodeRunnerBody(kJsRunnerHtml));
        case 'runner/pyworker.js':
          await _send(request, HttpStatus.ok,
              'text/javascript; charset=utf-8', encodeRunnerBody(kPythonWorkerJs));
        default:
          if (route.startsWith('pyodide/')) {
            final file = route.substring('pyodide/'.length);
            final mime = _kPyodideFiles[file];
            if (mime != null) {
              final data = await rootBundle.load('assets/pyodide/$file');
              await _send(
                request,
                HttpStatus.ok,
                mime,
                data.buffer
                    .asUint8List(data.offsetInBytes, data.lengthInBytes),
              );
              return;
            }
          }
          await _notFound(request);
      }
    } catch (_) {
      // Asset missing or client went away: answer 404 if we still can.
      try {
        await _notFound(request);
      } catch (_) {
        // Response already sent or socket closed; nothing more to do.
      }
    }
  }

  Future<void> _notFound(HttpRequest request) => _send(
        request,
        HttpStatus.notFound,
        'text/plain; charset=utf-8',
        encodeRunnerBody('Not found'),
      );

  Future<void> _send(
    HttpRequest request,
    int status,
    String contentType,
    List<int> body,
  ) async {
    final route =
        request.uri.path.replaceFirst(RegExp(r'^/t/[^/]+/'), '');
    requestLog.add('${request.method} $route -> $status');
    if (requestLog.length > 40) {
      requestLog.removeRange(0, requestLog.length - 40);
    }
    final response = request.response;
    response.statusCode = status;
    response.headers.contentType = ContentType.parse(contentType);
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    // Cross-origin isolation for SharedArrayBuffer (see library
    // doc). COEP credentialless keeps pip CDN fetches working.
    response.headers.set('Cross-Origin-Opener-Policy', 'same-origin');
    response.headers.set('Cross-Origin-Embedder-Policy', 'credentialless');
    response.headers.set('Cross-Origin-Resource-Policy', 'same-origin');
    response.headers.contentLength = body.length;
    if (body is Uint8List) {
      response.add(body);
    } else {
      response.add(Uint8List.fromList(body));
    }
    await response.close();
  }
}
