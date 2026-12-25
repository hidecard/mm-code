import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mm_code/runtime/loopback_server.dart';
import 'package:mm_code/runtime/runner_pages.dart';

void main() {
  group('v1.3.3 Python worker fix (Smith phone v1.3.2)', () {
    test('runner bodies are UTF-8, not truncated codeUnits', () {
      // Root cause: .codeUnits truncated Burmese UTF-16 code units
      // to garbage bytes -> worker SyntaxError, messageless error.
      const burmese = 'Python ကို စတင်နေပါသည်…';
      expect(utf8.decode(encodeRunnerBody(burmese)), burmese);
      // The whole worker script round-trips byte-exact.
      expect(utf8.decode(encodeRunnerBody(kPythonWorkerJs)),
          kPythonWorkerJs);
      expect(encodeRunnerBody(kPythonWorkerJs),
          isNot(contains(0))); // no NUL bytes from truncation
    });

    test('classic worker, no module worker / top-level await import', () {
      expect(kPythonRunnerHtml, contains("new Worker('pyworker.js')"));
      expect(kPythonRunnerHtml, isNot(contains("type: 'module'")));
      expect(kPythonWorkerJs,
          contains("importScripts('../pyodide/pyodide.js')"));
      expect(kPythonWorkerJs, isNot(contains('pyodide.mjs')));
      expect(kPythonWorkerJs, contains("mmPostStage('worker-started'"));
    });

    test('runner page CSP allows worker + wasm + pip https', () {
      expect(kPythonRunnerHtml, contains('Content-Security-Policy'));
      expect(kPythonRunnerHtml, contains("worker-src 'self' blob:"));
      expect(kPythonRunnerHtml, contains("'wasm-unsafe-eval'"));
      expect(kPythonRunnerHtml, contains("connect-src 'self' https:"));
    });

    test('fetch probe + watchdog + main-thread fallback', () {
      expect(kPythonRunnerHtml, contains("fetch('pyworker.js')"));
      expect(kPythonRunnerHtml, contains("mmStage('worker-probe'"));
      expect(kPythonRunnerHtml, contains('no worker-started within 8s'));
      expect(kPythonRunnerHtml, contains('main-thread-fallback'));
      expect(kPythonRunnerHtml, contains('__mmMainSelf'));
      expect(kPythonRunnerHtml, contains("sessionStorage.setItem('mmPyFallback'"));
      // Worker error detail carries filename/lineno/colno.
      expect(kPythonRunnerHtml, contains('e.filename'));
      expect(kPythonRunnerHtml, contains('e.colno'));
    });

    test('worker script is environment-agnostic (worker or page)', () {
      expect(kPythonWorkerJs, contains('WorkerGlobalScope'));
      expect(kPythonWorkerJs, contains('window.__mmMainSelf'));
      expect(kPythonWorkerJs, contains('mmLoadScriptTag'));
      // SAB only in worker mode (Atomics.wait forbidden on main).
      expect(kPythonWorkerJs, contains('const sabAvailable = mmInWorker &&'));
      expect(kPythonWorkerJs, contains("mode: mmInWorker ? 'worker' : 'main'"));
    });
  });
}
