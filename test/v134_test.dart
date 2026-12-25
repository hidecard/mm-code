import 'package:flutter_test/flutter_test.dart';
import 'package:mm_code/runtime/framework_preview.dart';
import 'package:mm_code/runtime/html_preview.dart';
import 'package:mm_code/runtime/runner_pages.dart';

void main() {
  group('v1.3.4 Python module worker (Smith phone v1.3.3)', () {
    test('module worker + dynamic pyodide.mjs import, UTF-8 kept', () {
      // Smith v1.3.3 stages: worker-probe 200 -> worker-started ->
      // pyodide-importing -> "Classic web workers are not
      // supported" (pyodide.js getGlobalRuntimeEnv). Pyodide 314
      // requires a module worker.
      expect(kPythonRunnerHtml,
          contains("new Worker('pyworker.js', { type: 'module' })"));
      expect(kPythonWorkerJs,
          contains("await import('../pyodide/pyodide.mjs')"));
      expect(kPythonWorkerJs, contains('pyodideModule.loadPyodide'));
      expect(kPythonWorkerJs, isNot(contains('importScripts')));
      expect(kPythonWorkerJs, isNot(contains('pyodide.js')));
    });

    test('fallback triggers on ANY worker init loadError', () {
      // Worker tags its init loadError with mode...
      expect(kPythonWorkerJs, contains("mode: mmInWorker ? 'worker' : 'main'"));
      // ...and the page falls back instead of forwarding it.
      expect(kPythonRunnerHtml, contains("m.mode === 'worker'"));
      expect(kPythonRunnerHtml,
          contains('mmStartMainThread(m.error'));
      // Stale worker loadErrors after fallback are ignored.
      expect(kPythonRunnerHtml, contains('stale'));
      // Page error/rejection before ready also falls back.
      expect(kPythonRunnerHtml, contains('mmStartMainThread(detail)'));
    });

    test('main-thread fallback loads pyworker as module script', () {
      expect(kPythonRunnerHtml, contains("s.type = 'module'"));
      expect(kPythonRunnerHtml, contains("s.src = 'pyworker.js'"));
      // Same dynamic import works in the page module.
      expect(kPythonWorkerJs, contains('window.__mmMainSelf'));
      expect(kPythonWorkerJs,
          contains("const sabAvailable = mmInWorker &&"));
    });
  });

  group('v1.3.4 preview internet (axios Network Error)', () {
    test('framework CSP allows https connect + remote images', () {
      final doc = buildReactDocument(
        code: 'function App() { return <h1>Hi</h1>; }',
        reactJs: '/*REACT*/',
        reactDomJs: '/*REACTDOM*/',
      );
      expect(doc, contains("default-src 'none'"));
      expect(doc, contains('connect-src https:'));
      expect(doc, contains('http://127.0.0.1:*'));
      expect(doc, contains('img-src data: blob: https:'));
      // Remote scripts stay blocked.
      expect(doc, contains("script-src 'unsafe-inline'"));
      expect(doc, isNot(contains('script-src https:')));
    });

    test('vue CSP keeps unsafe-eval + gains connect-src', () {
      final doc = buildVueDocument(
        code: "createApp({ template: '<p>hi</p>' }).mount('#app')",
        vueJs: '/*VUE*/',
      );
      expect(doc, contains("'unsafe-eval'"));
      expect(doc, contains('connect-src https:'));
      expect(doc, contains('img-src data: blob: https:'));
    });

    test('html CSP allows https connect + remote images', () {
      final doc = buildHtmlDocument(html: '<p>hi</p>', css: '', js: '');
      expect(doc, contains("default-src 'none'"));
      expect(doc, contains('connect-src https:'));
      expect(doc, contains('http://127.0.0.1:*'));
      expect(doc, contains('img-src data: blob: https:'));
      expect(doc, isNot(contains('script-src https:')));
    });
  });
}
