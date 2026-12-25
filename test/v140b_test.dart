/// v1.4.0 VS Code features B: minimap, code folding UI, split
/// editor support, Git panel diff, Extensions, format wiring.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mm_code/domain/extensions.dart';
import 'package:mm_code/domain/fold_projection.dart';
import 'package:mm_code/domain/line_diff.dart';
import 'package:mm_code/models/models.dart';
import 'package:mm_code/widgets/code_editor.dart';

const _py = 'def greet(name):\n'
    '    print(name)\n'
    '    return name\n'
    '\n'
    'greet("Smith")\n';

const _js = 'function add(a, b) {\n'
    '  return a + b;\n'
    '}\n'
    'console.log(add(1, 2));\n';

void main() {
  group('v1.4.0 fold projection', () {
    test('Python indent fold hides body, keeps start + rest', () {
      final p = FoldProjection.build(_py, EditorLanguage.python, {0});
      expect(p.displayText, 'def greet(name):\n\ngreet("Smith")\n');
      expect(p.displayToFullLine, [0, 3, 4, 5]);
      expect(p.hiddenLines, {1, 2});
    });

    test('JS brace fold hides block body', () {
      final p =
          FoldProjection.build(_js, EditorLanguage.javascript, {0});
      expect(p.displayText,
          'function add(a, b) {\n}\nconsole.log(add(1, 2));\n');
    });

    test('nested fold inside folded region is dropped', () {
      const code = 'def outer():\n'
          '    if True:\n'
          '        print(1)\n'
          '    print(2)\n';
      final p =
          FoldProjection.build(code, EditorLanguage.python, {0, 1});
      expect(p.foldedStarts, {0});
    });

    test('edit in folded view preserves hidden text', () {
      final p = FoldProjection.build(_py, EditorLanguage.python, {0});
      final edited = p.displayText.replaceAll('Smith', 'Aung');
      final result = p.applyDisplayEdit(edited);
      expect(result.fullText, _py.replaceAll('Smith', 'Aung'));
      expect(result.foldedStarts, {0});
    });

    test('edit on folded start line keeps fold', () {
      final p = FoldProjection.build(_py, EditorLanguage.python, {0});
      final edited =
          p.displayText.replaceAll('def greet', 'def greetUser');
      final result = p.applyDisplayEdit(edited);
      expect(result.fullText, contains('def greetUser(name):'));
      expect(result.fullText, contains('    print(name)'));
      expect(result.foldedStarts, {0});
    });

    test('lines added above shift fold start', () {
      final p = FoldProjection.build(_py, EditorLanguage.python, {0});
      final result = p.applyDisplayEdit('# header\n${p.displayText}');
      expect(result.fullText, '# header\n$_py');
      expect(result.foldedStarts, {1});
    });

    test('select-all delete in folded view removes hidden too', () {
      final p = FoldProjection.build(_py, EditorLanguage.python, {0});
      final result = p.applyDisplayEdit('');
      expect(result.fullText, '');
    });

    test('external edit above fold keeps it, shifted', () {
      final p = FoldProjection.build(_py, EditorLanguage.python, {0});
      final applied = p.applyFullEdit('# header\n$_py');
      expect(applied, isNotNull);
      expect(applied!.foldedStarts, {1});
      expect(applied.displayText,
          '# header\ndef greet(name):\n\ngreet("Smith")\n');
    });

    test('external edit inside hidden lines returns null', () {
      final p = FoldProjection.build(_py, EditorLanguage.python, {0});
      final applied =
          p.applyFullEdit(_py.replaceAll('print(name)', 'print(1)'));
      expect(applied, isNull);
    });

    test('offset mapping round-trips visible lines', () {
      final p = FoldProjection.build(_py, EditorLanguage.python, {0});
      final displayOffset = p.displayText.indexOf('greet("Smith")');
      final fullOffset = p.displayOffsetToFull(displayOffset);
      expect(_py.substring(fullOffset), startsWith('greet("Smith")'));
      expect(p.fullOffsetToDisplay(fullOffset), displayOffset);
      final hiddenOffset = _py.indexOf('print(name)');
      expect(p.fullOffsetToDisplay(hiddenOffset),
          'def greet(name):'.length);
    });
  });

  group('v1.4.0 line diff (Git panel)', () {
    test('modified line shows removed + added with numbers', () {
      final diff = lineDiff('a\nb\nc\n', 'a\nB\nc\n');
      expect(diff.map((d) => d.kind), [
        DiffLineKind.context,
        DiffLineKind.removed,
        DiffLineKind.added,
        DiffLineKind.context,
      ]);
      expect(diff[1].oldNumber, 2);
      expect(diff[2].newNumber, 2);
    });

    test('new file is all added, identical is all context', () {
      expect(
          lineDiff('', 'x\ny\n')
              .every((d) => d.kind == DiffLineKind.added),
          isTrue);
      expect(lineDiff('x\n', 'x\n').single.kind, DiffLineKind.context);
    });
  });

  group('v1.4.0 extensions', () {
    test('catalog covers themes, snippets, language support', () {
      final categories =
          kBuiltInExtensions.map((e) => e.category).toSet();
      expect(categories, ExtensionCategory.values.toSet());
      expect(
          kBuiltInExtensions
              .where((e) => e.category == ExtensionCategory.theme)
              .length,
          EditorThemeId.values.length);
    });

    test('disabled theme falls back, snippets/language gate', () {
      const settings = EditorSettings(theme: EditorThemeId.monokai);
      final effective =
          effectiveEditorSettings(settings, {'theme.monokai'});
      expect(effective.theme, EditorThemeId.tokyoNight);
      expect(
          snippetsEnabled({'snippets.python'}, EditorLanguage.python),
          isFalse);
      expect(snippetsEnabled({}, EditorLanguage.python), isTrue);
      expect(
          languageSupportEnabled(
              {'language.javascript'}, EditorLanguage.webJavascript),
          isFalse);
    });

    test('all themes disabled keeps original settings', () {
      const settings = EditorSettings(theme: EditorThemeId.monokai);
      final disabled = {
        for (final t in EditorThemeId.values) 'theme.${t.name}',
      };
      expect(effectiveEditorSettings(settings, disabled).theme,
          EditorThemeId.monokai);
    });
  });

  group('v1.4.0 minimap setting', () {
    test('auto: off on phone width, on when wide', () {
      const settings = EditorSettings();
      expect(settings.minimapVisible(390), isFalse);
      expect(settings.minimapVisible(1280), isTrue);
    });

    test('explicit on/off wins, round-trips through map', () {
      const on = EditorSettings(showMinimap: true);
      expect(on.minimapVisible(390), isTrue);
      final restored = EditorSettings.fromMap(on.toMap());
      expect(restored.showMinimap, isTrue);
      const auto = EditorSettings();
      expect(EditorSettings.fromMap(auto.toMap()).showMinimap, isNull);
      expect(auto.copyWith(showMinimap: false).minimapVisible(1280),
          isFalse);
      expect(on.copyWith(clearShowMinimap: true).showMinimap, isNull);
    });
  });

  group('v1.4.0 editor folding + minimap widgets', () {
    Future<CodeEditingController> pumpEditor(
      WidgetTester tester, {
      EditorSettings? settings,
      Size size = const Size(400, 600),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final controller = CodeEditingController(
          text: _py, language: EditorLanguage.python);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: CodeEditor(controller: controller, settings: settings),
        ),
      ));
      await tester.pump();
      return controller;
    }

    testWidgets('gutter chevron folds, host text stays full',
        (tester) async {
      final controller = await pumpEditor(tester);
      expect(find.byIcon(Icons.expand_more), findsOneWidget);
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pump();
      expect(controller.text, _py);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, isNot(contains('print(name)')));
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pump();
      final field2 = tester.widget<TextField>(find.byType(TextField));
      expect(field2.controller!.text, _py);
    });

    testWidgets('typing while folded edits full text, hidden kept',
        (tester) async {
      final controller = await pumpEditor(tester);
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pump();
      await tester.enterText(
        find.byType(TextField),
        'def greet(name):\n\ngreet("Aung")\n',
      );
      await tester.pump();
      expect(controller.text, _py.replaceAll('Smith', 'Aung'));
    });

    testWidgets('minimap tap on wide screen scrolls, no throw',
        (tester) async {
      await pumpEditor(tester, size: const Size(1280, 800));
      await tester.tapAt(const Offset(1240, 200));
      await tester.pump();
      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('minimap explicit on shows on phone', (tester) async {
      await pumpEditor(
        tester,
        settings: const EditorSettings(showMinimap: true),
      );
      await tester.tapAt(const Offset(375, 200));
      await tester.pump();
      expect(find.byType(TextField), findsOneWidget);
    });
  });
}
