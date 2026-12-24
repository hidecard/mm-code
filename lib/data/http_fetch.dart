/// Tiny injectable HTTP layer for npm download + GitHub API.
/// Real implementation uses dart:io HttpClient (Android/Windows/
/// macOS); tests inject a mock fetcher — no network in tests.
/// Tokens are passed per-request in headers and are NEVER logged.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class HttpResult {
  final int statusCode;
  final Uint8List bodyBytes;
  final Map<String, String> headers;
  const HttpResult(this.statusCode, this.bodyBytes,
      [this.headers = const {}]);

  String get bodyText => utf8.decode(bodyBytes, allowMalformed: true);

  Object? get json {
    try {
      return jsonDecode(bodyText);
    } catch (_) {
      return null;
    }
  }

  bool get ok => statusCode >= 200 && statusCode < 300;
}

/// Fetcher signature: method, url, headers, optional JSON/text body.
typedef HttpFetcher = Future<HttpResult> Function(
  String method,
  Uri url, {
  Map<String, String> headers,
  String? body,
});

/// Default fetcher. Follows redirects (CDN + GitHub zipball need
/// it), caps response size at [maxBytes] so a huge package/repo
/// cannot OOM the phone — exceeding it throws with "too large".
HttpFetcher makeHttpFetcher({int maxBytes = 24 * 1024 * 1024}) {
  return (method, url, {headers = const {}, body}) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..userAgent = 'MmCode/1.3.0';
    try {
      final request = await client.openUrl(method, url);
      request.followRedirects = true;
      request.maxRedirects = 5;
      headers.forEach(request.headers.set);
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(body);
      }
      final response =
          await request.close().timeout(const Duration(seconds: 60));
      final builder = BytesBuilder();
      await for (final chunk in response) {
        builder.add(chunk);
        if (builder.length > maxBytes) {
          throw HttpException(
              'Response too large (over ${maxBytes ~/ (1024 * 1024)} MB)');
        }
      }
      final responseHeaders = <String, String>{};
      response.headers.forEach((name, values) {
        responseHeaders[name.toLowerCase()] = values.join(', ');
      });
      return HttpResult(
          response.statusCode, builder.toBytes(), responseHeaders);
    } finally {
      client.close(force: true);
    }
  };
}
