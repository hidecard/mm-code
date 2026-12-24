import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mm_code/data/framework_starters.dart';
import 'package:mm_code/data/templates.dart';
import 'package:mm_code/domain/tab_logic.dart';
import 'package:mm_code/models/models.dart';
import 'package:mm_code/runtime/framework_preview.dart';
import 'package:mm_code/widgets/code_editor.dart';

void main() {
  group('v1.3.1 Vue CSP', () {
    test('Vue document allows unsafe-eval, React does not', () {
      final vue = buildVueDocument(code: kVueStarter, vueJs: '/*VUE*/');
      expect(vue, contains("script-src 'unsafe-inline' 'unsafe-eval'"));
      expect(vue, contains("default-src 'none'"));
      final react = buildReactDocument(
          code: kReactStarter, reactJs: '/*R*/', reactDomJs: '/*RD*/');
      expect(react, contains("script-src 'unsafe-inline';"));
      expect(react, isNot(contains('unsafe-eval')));
    });
  });

  group('v1.3.1 template file sets', () {
    test('React/Vue templates contain all project files', () {
      final react =
          kTemplates.firstWhere((t) => t.language == CodeLanguage.react);
      expect(
          react.files.keys,
          containsAll([
            'package.json',
            'index.html',
            'src/main.jsx',
            'src/App.jsx',
            'src/index.css',
          ]));
      final vue =
          kTemplates.firstWhere((t) => t.language == CodeLanguage.vue);
      expect(
          vue.files.keys,
          containsAll([
            'package.json',
            'index.html',
            'src/main.js',
            'src/App.vue',
            'src/index.css',
          ]));
      final vite =
          kTemplates.firstWhere((t) => t.language == CodeLanguage.vite);
      expect(vite.files.keys, contains('vite.config.js'));
    });

    test('tabs show every template file, entry component first', () {
      expect(projectTabFileNames(kReactTemplateFiles).first, 'src/App.jsx');
      expect(projectTabFileNames(kReactTemplateFiles),
          containsAll(kReactTemplateFiles.keys));
      expect(projectTabFileNames(kVueTemplateFiles).first, 'src/App.vue');
      expect(projectTabFileNames(kVueTemplateFiles),
          containsAll(kVueTemplateFiles.keys));
      expect(projectTabFileNames(kViteTemplateFiles),
          containsAll(kViteTemplateFiles.keys));
    });
  });

  group('v1.3.1 editor Enter/typing', () {
    Future<CodeEditingController> pumpEditor(WidgetTester tester) async {
      final controller = CodeEditingController(
          text: 'print(1)', language: EditorLanguage.python);
      controller.selection =
          const TextSelection.collapsed(offset: 8);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: CodeEditor(controller: controller)),
      ));
      await tester.tap(find.byType(TextField));
      await tester.pump();
      return controller;
    }

    testWidgets('hardware Enter inserts newline', (tester) async {
      final controller = await pumpEditor(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(controller.text, 'print(1)\n');
    });

    testWidgets('IME committed newline inserts newline', (tester) async {
      final controller = await pumpEditor(tester);
      await tester.enterText(find.byType(TextField), 'print(1)\nprint(2)');
      await tester.pump();
      expect(controller.text, contains('\n'));
    });

    testWidgets('typing during IME composing is not rewritten',
        (tester) async {
      final controller = await pumpEditor(tester);
      controller.value = const TextEditingValue(
        text: 'print(1)က',
        selection: TextSelection.collapsed(offset: 9),
        composing: TextRange(start: 8, end: 9),
      );
      await tester.pump();
      expect(controller.text, 'print(1)က');
      expect(controller.value.composing,
          const TextRange(start: 8, end: 9));
    });
  });
}
