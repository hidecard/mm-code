// Tests for domain/editor_settings.dart (pure Dart settings +
// theme palettes). Relative imports match the other test files.

import 'package:flutter_test/flutter_test.dart';

import '../lib/domain/editor_settings.dart';

void main() {
  group('EditorSettings defaults', () {
    test('match the contract defaults', () {
      const EditorSettings s = EditorSettings();
      expect(s.theme, EditorThemeId.tokyoNight);
      expect(s.fontSize, 15);
      expect(s.wordWrap, isFalse);
      expect(s.showLineNumbers, isTrue);
      expect(s.tabSize, 4);
      expect(s.autoSave, isTrue);
    });
  });

  group('EditorSettings.copyWith', () {
    test('changes only the given fields', () {
      const EditorSettings s = EditorSettings();
      final EditorSettings changed = s.copyWith(
        theme: EditorThemeId.monokai,
        fontSize: 18,
        wordWrap: true,
      );
      expect(changed.theme, EditorThemeId.monokai);
      expect(changed.fontSize, 18);
      expect(changed.wordWrap, isTrue);
      // Untouched fields keep their values.
      expect(changed.showLineNumbers, s.showLineNumbers);
      expect(changed.tabSize, s.tabSize);
      expect(changed.autoSave, s.autoSave);
      // Original is immutable.
      expect(s.theme, EditorThemeId.tokyoNight);
      expect(s.fontSize, 15);
    });

    test('no-arg copyWith equals the original', () {
      const EditorSettings s = EditorSettings(
        theme: EditorThemeId.darkPlus,
        fontSize: 13.5,
        wordWrap: true,
        showLineNumbers: false,
        tabSize: 2,
        autoSave: false,
      );
      expect(s.copyWith(), s);
      expect(s.copyWith().hashCode, s.hashCode);
    });
  });

  group('EditorSettings map roundtrip', () {
    test('defaults survive toMap/fromMap', () {
      const EditorSettings s = EditorSettings();
      expect(EditorSettings.fromMap(s.toMap()), s);
    });

    test('every theme and field survives the roundtrip', () {
      for (final EditorThemeId theme in EditorThemeId.values) {
        final EditorSettings s = EditorSettings(
          theme: theme,
          fontSize: 17.5,
          wordWrap: true,
          showLineNumbers: false,
          tabSize: 2,
          autoSave: false,
        );
        final EditorSettings back = EditorSettings.fromMap(s.toMap());
        expect(back, s, reason: 'roundtrip failed for $theme');
      }
    });

    test('toMap uses plain serialisable values', () {
      final Map<String, Object?> map = const EditorSettings().toMap();
      expect(map['theme'], 'tokyoNight');
      expect(map['fontSize'], 15.0);
      expect(map['wordWrap'], isFalse);
      expect(map['showLineNumbers'], isTrue);
      expect(map['tabSize'], 4);
      expect(map['autoSave'], isTrue);
    });

    test('fromMap tolerates SQLite-style 1/0 ints and int fontSize', () {
      final EditorSettings s = EditorSettings.fromMap(<String, Object?>{
        'theme': 'githubLight',
        'fontSize': 16,
        'wordWrap': 1,
        'showLineNumbers': 0,
        'tabSize': 8,
        'autoSave': 0,
      });
      expect(s.theme, EditorThemeId.githubLight);
      expect(s.fontSize, 16.0);
      expect(s.wordWrap, isTrue);
      expect(s.showLineNumbers, isFalse);
      expect(s.tabSize, 8);
      expect(s.autoSave, isFalse);
    });

    test('fromMap falls back to defaults on junk', () {
      expect(
        EditorSettings.fromMap(<String, Object?>{}),
        const EditorSettings(),
      );
      final EditorSettings s = EditorSettings.fromMap(<String, Object?>{
        'theme': 'not-a-theme',
        'fontSize': 'big',
        'wordWrap': 'maybe',
        'tabSize': null,
      });
      expect(s, const EditorSettings());
    });

    test('fromMap clamps out-of-range fontSize and tabSize', () {
      final EditorSettings big = EditorSettings.fromMap(<String, Object?>{
        'fontSize': 99,
        'tabSize': 40,
      });
      expect(big.fontSize, 28);
      expect(big.tabSize, 8);
      final EditorSettings small = EditorSettings.fromMap(<String, Object?>{
        'fontSize': 4,
        'tabSize': 0,
      });
      expect(small.fontSize, 10);
      expect(small.tabSize, 1);
    });
  });

  group('paletteFor', () {
    test('every theme has a palette with opaque core colours', () {
      for (final EditorThemeId theme in EditorThemeId.values) {
        final EditorPalette p = paletteFor(theme);
        for (final int argb in <int>[
          p.bg,
          p.gutterBg,
          p.gutterText,
          p.divider,
          p.plain,
          p.keyword,
          p.string,
          p.number,
          p.comment,
          p.builtin,
          p.currentLine,
          p.bracketMatch,
          p.indentGuide,
          p.selection,
        ]) {
          expect(argb >> 24, 0xFF,
              reason: '$theme colour $argb is not opaque ARGB');
        }
      }
    });

    test('palettes are distinct per theme', () {
      final List<EditorPalette> palettes = EditorThemeId.values
          .map(paletteFor)
          .toList();
      for (int i = 0; i < palettes.length; i++) {
        for (int j = i + 1; j < palettes.length; j++) {
          expect(palettes[i], isNot(palettes[j]),
              reason:
                  '${EditorThemeId.values[i]} vs ${EditorThemeId.values[j]}');
          expect(palettes[i].bg, isNot(palettes[j].bg));
        }
      }
    });

    test('token colours differ within a palette', () {
      for (final EditorThemeId theme in EditorThemeId.values) {
        final EditorPalette p = paletteFor(theme);
        final Set<int> tokens = <int>{
          p.plain,
          p.keyword,
          p.string,
          p.number,
          p.comment,
          p.builtin,
        };
        expect(tokens.length, 6,
            reason: '$theme reuses a token colour');
      }
    });

    test('tokyoNight keeps the V1 dark editor colours', () {
      final EditorPalette p = paletteFor(EditorThemeId.tokyoNight);
      expect(p.bg, 0xFF1A1B26);
      expect(p.gutterBg, 0xFF16161E);
      expect(p.plain, 0xFFD6DEEB);
      expect(p.keyword, 0xFFC792EA);
    });

    test('githubLight is the only light theme', () {
      expect(EditorThemeId.githubLight.isDark, isFalse);
      expect(EditorThemeId.tokyoNight.isDark, isTrue);
      expect(EditorThemeId.darkPlus.isDark, isTrue);
      expect(EditorThemeId.monokai.isDark, isTrue);
      // Light theme: near-white background, dark plain text.
      final EditorPalette p = paletteFor(EditorThemeId.githubLight);
      expect(p.bg & 0xFF, greaterThan(0xF0));
      expect(p.plain & 0xFF, lessThan(0x60));
    });
  });
}
