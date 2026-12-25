import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mm_code/data/framework_starters.dart';
import 'package:mm_code/domain/npm_packages.dart';
import 'package:mm_code/models/models.dart';
import 'package:mm_code/runtime/framework_preview.dart';
import 'package:mm_code/runtime/runner_pages.dart';
import 'package:mm_code/widgets/code_editor.dart';

void main() {
  group('v1.3.2 Python worker startup (deadlock fix)', () {
    test('page auto-starts worker on load, not only on mmRun', () {
      // Regression: Dart waits for ready before mmRun; if the page
      // only creates the worker inside mmRun, ready never arrives.
      expect(kPythonRunnerHtml, contains('window.mmPreload'));
      expect(kPythonRunnerHtml, contains("mmStage('page-loaded'"));
      final scriptTail = kPythonRunnerHtml.substring(
          kPythonRunnerHtml.indexOf('window.mmPreload'));
      expect(scriptTail, contains('mmEnsureWorker();'));
    });

    test('worker loads pyodide with stage + loadError', () {
      // v1.3.4: module worker, dynamic pyodide.mjs import
      // (Pyodide 314 rejects classic workers; see v134_test.dart).
      expect(kPythonWorkerJs,
          contains("await import('../pyodide/pyodide.mjs')"));
      expect(kPythonWorkerJs, contains("mmPostStage('worker-started'"));
      expect(kPythonWorkerJs, contains("mmPostStage('pyodide-importing'"));
      expect(kPythonWorkerJs, contains("mmPostStage('pyodide-loading'"));
      expect(kPythonWorkerJs, contains("type: 'loadError'"));
      // No static import (would block stage messages / hide errors).
      expect(kPythonWorkerJs,
          isNot(contains("import { loadPyodide } from")));
    });
  });

  group('v1.3.2 keyboard Enter (IME editor action)', () {
    Future<CodeEditingController> pumpEditor(WidgetTester tester) async {
      final controller = CodeEditingController(
          text: 'print(1)', language: EditorLanguage.python);
      controller.selection = const TextSelection.collapsed(offset: 8);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: CodeEditor(controller: controller)),
      ));
      await tester.tap(find.byType(TextField));
      await tester.pump();
      return controller;
    }

    testWidgets('editor uses unspecified action, not newline no-op',
        (tester) async {
      await pumpEditor(tester);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.textInputAction, TextInputAction.unspecified);
      expect(field.keyboardType, TextInputType.multiline);
      expect(field.maxLines, isNull);
      expect(field.onSubmitted, isNotNull);
    });

    testWidgets('IME editor action (no committed newline) inserts one',
        (tester) async {
      final controller = await pumpEditor(tester);
      // Simulate Smith's keyboard: performEditorAction only.
      await tester.testTextInput
          .receiveAction(TextInputAction.unspecified);
      await tester.pump();
      expect(controller.text, 'print(1)\n');
    });

    testWidgets('committed newline + action does not double', (tester) async {
      final controller = await pumpEditor(tester);
      await tester.enterText(find.byType(TextField), 'print(1)\n');
      await tester.pump();
      await tester.testTextInput
          .receiveAction(TextInputAction.unspecified);
      await tester.pump();
      expect(controller.text, 'print(1)\n');
    });
  });

  group('v1.3.2 React module syntax', () {
    test('export default App template previews without export', () {
      const code = '''
import React, { useState } from 'react';
import './index.css';

export default function App() {
  const [count, setCount] = useState(0);
  return <button onClick={() => setCount(count + 1)}>{count}</button>;
}
''';
      final doc = buildReactDocument(
          code: code, reactJs: '/*R*/', reactDomJs: '/*RD*/');
      expect(doc, isNot(contains('export default')));
      expect(doc, isNot(contains("from 'react'")));
      expect(doc, contains('function App()'));
      expect(doc, contains('React.createElement(App)'));
      expect(doc, contains('__mmDefaultExport = App'));
    });

    test('export default identifier + named exports stripped', () {
      final stripped = stripModuleExports('''
export const answer = 42;
function Counter() { return null; }
export { Counter };
export default Counter;
''');
      expect(stripped, isNot(contains('export')));
      expect(stripped, contains('const answer = 42;'));
      expect(stripped, contains('const __mmDefaultExport = Counter;'));
      final doc = buildReactDocument(
          code: 'function Counter() { return <p>hi</p>; }\n'
              'export default Counter;',
          reactJs: '/*R*/',
          reactDomJs: '/*RD*/');
      expect(doc, contains('React.createElement(__mmDefaultExport)'));
    });

    test('exact template files preview cleanly', () {
      for (final code in [
        kReactTemplateFiles['src/App.jsx']!,
        kViteTemplateFiles['src/App.jsx']!,
      ]) {
        final doc = buildReactDocument(
            code: code, reactJs: '/*R*/', reactDomJs: '/*RD*/');
        expect(doc, isNot(contains('export ')));
        expect(doc, contains('React.createElement(App)'));
      }
      // main.jsx style entry: relative imports stripped, no syntax error.
      final mainDoc = buildReactDocument(
          code: kReactTemplateFiles['src/main.jsx']!,
          reactJs: '/*R*/',
          reactDomJs: '/*RD*/');
      expect(mainDoc, isNot(contains("from './App.jsx'")));
      expect(mainDoc, isNot(contains("import React")));
      expect(mainDoc, isNot(contains("import './")));
    });

    test('vendor bundle not JSX-transformed, re-export handled', () {
      const vendor = 'const x = 1 < 2 ? "a" : "b";\n'
          'export { x as default };\n';
      final doc = buildReactDocument(
        code: "import thing from 'thing';\n"
            'function App() { return <p>{thing}</p>; }',
        reactJs: '/*R*/',
        reactDomJs: '/*RD*/',
        npmBundles: const {'thing': vendor},
      );
      expect(doc, contains('__mmNpm["thing"]'));
      expect(doc, isNot(contains('export {')));
      final wrapped = wrapVendorBundle(
          're', "export { a as b } from 'other';\n");
      expect(wrapped, contains('__exports.b ='));
      expect(wrapped, isNot(contains('from')));
    });
  });

  group('v1.3.2 npm package.json', () {
    test('resolved version from jsDelivr header recorded', () {
      const bundle = '/**\n * Bundled by jsDelivr using Rollup\n'
          ' * Original file: /npm/axios@1.23.0/index.js\n */\nvar x=1;';
      expect(resolvedBundleVersion(bundle, 'axios'), '1.23.0');
      final merged = mergePackageJson(
        kReactTemplateFiles['package.json'],
        parseNpmSpec('axios')!,
        'React Counter',
        resolvedVersion: '1.23.0',
      );
      expect(merged, contains('"axios": "^1.23.0"'));
      expect(merged, contains('"react": "^18.3.1"'));
      expect(merged, isNot(contains('"axios": "*"')));
    });

    test('package.json created when missing', () {
      final merged = mergePackageJson(
          null, parseNpmSpec('dayjs@1.11.13')!, 'playground');
      expect(merged, contains('"dayjs": "^1.11.13"'));
      expect(merged, contains('"name": "playground"'));
    });
  });
}
