/// Pure-logic tests: pip package specs/persistence/error
/// explanations, React/Vue/Vite language plumbing, starters.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mm_code/data/framework_starters.dart';
import 'package:mm_code/domain/autocomplete.dart';
import 'package:mm_code/domain/highlight.dart';
import 'package:mm_code/domain/pip_packages.dart';
import 'package:mm_code/models/models.dart';
import 'package:mm_code/screens/playground_screen.dart';

void main() {
  group('normalizePackageSpec', () {
    test('plain and versioned specs', () {
      expect(normalizePackageSpec(' NumPy '), 'numpy');
      expect(normalizePackageSpec('pandas==3.0.2'), 'pandas==3.0.2');
      expect(normalizePackageSpec('beautifulsoup4'), 'beautifulsoup4');
      expect(normalizePackageSpec('requests>=2.0'), 'requests>=2.0');
    });

    test('rejects urls, paths, shell text, multiple packages', () {
      expect(normalizePackageSpec('https://example.com/x.whl'), isNull);
      expect(normalizePackageSpec('../evil'), isNull);
      expect(normalizePackageSpec('numpy; rm -rf /'), isNull);
      expect(normalizePackageSpec('numpy pandas'), isNull);
      expect(normalizePackageSpec(''), isNull);
    });
  });

  group('persisted package list', () {
    test('encode/decode round trip with dedupe', () {
      final encoded = encodePackageList(['numpy', 'Pandas==3.0.2']);
      expect(decodePackageList(encoded), ['numpy', 'pandas==3.0.2']);
      expect(decodePackageList('not json'), isEmpty);
      expect(decodePackageList(null), isEmpty);
      expect(decodePackageList('["numpy","numpy==2.0","bad spec!"]'),
          ['numpy']);
    });

    test('upsert replaces same package, remove forgets it', () {
      var specs = upsertPackageSpec(const [], 'numpy');
      specs = upsertPackageSpec(specs, 'numpy==2.4.6');
      expect(specs, ['numpy==2.4.6']);
      specs = upsertPackageSpec(specs, 'pandas');
      expect(removePackageSpec(specs, 'numpy'), ['pandas']);
    });
  });

  group('parseInstalledPackages', () {
    test('micropip list shape, sorted, garbage skipped', () {
      final installed = parseInstalledPackages([
        {'name': 'pandas', 'version': '3.0.2'},
        {'name': 'numpy', 'version': '2.4.6'},
        {'name': ''},
        42,
      ]);
      expect(installed.map((p) => p.toString()),
          ['numpy 2.4.6', 'pandas 3.0.2']);
      expect(parseInstalledPackages('junk'), isEmpty);
    });
  });

  group('explainPipError', () {
    test('internet, not-found and cors get Burmese explanations', () {
      expect(explainPipError('TypeError: Failed to fetch'),
          contains('Internet'));
      expect(
          explainPipError(
              "ValueError: Couldn't find a pure Python 3 wheel for 'x'"),
          isNotEmpty);
      expect(explainPipError('No matching distribution found'),
          contains('Pyodide'));
      expect(explainPipError('something entirely different'), isEmpty);
    });
  });

  group('react/vue/vite languages', () {
    test('ids, labels, files, editor pages', () {
      expect(languageFromId('react'), CodeLanguage.react);
      expect(languageFromId('vue'), CodeLanguage.vue);
      expect(languageFromId('vite'), CodeLanguage.vite);
      expect(CodeLanguage.react.mainFileName, 'src/App.jsx');
      expect(CodeLanguage.vue.mainFileName, 'src/App.vue');
      expect(CodeLanguage.vite.editorLanguage, EditorLanguage.react);
      expect(EditorLanguage.react.fileName, 'App.jsx');
      expect(EditorLanguage.vue.codeLanguage, CodeLanguage.vue);
      expect(editorLanguageForFile('src/App.jsx'), EditorLanguage.react);
      expect(editorLanguageForFile('App.vue'), EditorLanguage.vue);
    });

    test('AtuThin links only where verified', () {
      expect(atuthinUrlFor(CodeLanguage.react),
          'https://www.atuthin.com/react');
      expect(atuthinUrlFor(CodeLanguage.vite),
          'https://www.atuthin.com/react');
      // atuthin.com/vue was 404 when checked 2026-12-24.
      expect(atuthinUrlFor(CodeLanguage.vue), isEmpty);
    });

    test('starters and blank files', () {
      expect(starterFiles(CodeLanguage.react)['src/App.jsx'],
          contains('function App()'));
      expect(starterFiles(CodeLanguage.vue)['src/App.vue'],
          contains('export default'));
      final vite = starterFiles(CodeLanguage.vite);
      expect(vite.keys,
          containsAll(['package.json', 'vite.config.js', 'index.html',
            'src/main.jsx', 'src/App.jsx', 'src/index.css']));
      expect(vite['src/App.jsx'], contains('function App()'));
      expect(blankFilesFor(EditorLanguage.react), {'App.jsx': ''});
      expect(blankFilesFor(EditorLanguage.vue), {'App.vue': ''});
      expect(kViteTemplateFiles['package.json'], contains('"vite"'));
    });

    test('autocomplete pools are framework-scoped', () {
      final react = suggestionsFor(EditorLanguage.react, 'useSt', 5);
      expect(react.map((c) => c.label), contains('useState'));
      final js = suggestionsFor(EditorLanguage.javascript, 'useSt', 5);
      expect(js.map((c) => c.label), isNot(contains('useState')));
      final vue = suggestionsFor(EditorLanguage.vue, 'createA', 7);
      expect(vue.map((c) => c.label), contains('createApp'));
    });

    test('highlight round-trips react/vue code', () {
      for (final lang in [EditorLanguage.react, EditorLanguage.vue]) {
        final code = lang == EditorLanguage.react
            ? kReactStarter
            : kVueStarter;
        final joined = tokenize(code, lang).map((t) => t.text).join();
        expect(joined, code);
      }
    });
  });
}
