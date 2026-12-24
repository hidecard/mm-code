// Autocomplete / Emmet / HTML tag auto-close tests (pure logic).

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/domain/autocomplete.dart';
import '../lib/models/models.dart';

TextEditingValue _v(String text, int cursor) {
  return TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: cursor),
  );
}

List<String> _labels(EditorLanguage lang, String text) {
  return suggestionsFor(lang, text, text.length)
      .map((CompletionItem e) => e.label)
      .toList();
}

void main() {
  group('currentToken', () {
    test('word before cursor', () {
      expect(currentToken('pri', 3), (0, 'pri'));
      expect(currentToken('x = pri', 7), (4, 'pri'));
    });
    test('dotted and emmet tokens stay whole', () {
      expect(currentToken('console.lo', 10), (0, 'console.lo'));
      expect(currentToken('ul>li', 5), (0, 'ul>li'));
      expect(currentToken('!', 1), (0, '!'));
    });
    test('empty after space or bracket', () {
      expect(currentToken('print(', 6).$2, '');
      expect(currentToken('x = ', 4).$2, '');
    });
  });

  group('suggestionsFor', () {
    test('python keywords and builtins', () {
      expect(_labels(EditorLanguage.python, 'pri'), contains('print'));
      expect(_labels(EditorLanguage.python, 'inp'), contains('input'));
      expect(_labels(EditorLanguage.python, 'fo'), contains('for'));
    });
    test('javascript console.log and prompt', () {
      expect(_labels(EditorLanguage.javascript, 'con'),
          contains('console.log'));
      expect(_labels(EditorLanguage.javascript, 'console.l'),
          contains('console.log'));
      expect(_labels(EditorLanguage.javascript, 'pro'), contains('prompt'));
    });
    test('html emmet h1', () {
      expect(_labels(EditorLanguage.html, 'h'), contains('h1'));
      expect(_labels(EditorLanguage.html, 'ul>'), contains('ul>li'));
      expect(_labels(EditorLanguage.html, '!'), contains('!'));
    });
    test('css page: properties and selectors, css only', () {
      expect(_labels(EditorLanguage.css, 'h1 { col'), contains('color'));
      expect(_labels(EditorLanguage.css, 'bod'), contains('body'));
      expect(_labels(EditorLanguage.css, 'h'), contains('h1'));
    });
    test('sql keywords case-insensitive', () {
      expect(_labels(EditorLanguage.sql, 'sel'), contains('SELECT'));
      expect(_labels(EditorLanguage.sql, 'SEL'), contains('SELECT'));
    });
    test('nothing typed, no suggestions; exact plain keyword excluded',
        () {
      expect(suggestionsFor(EditorLanguage.python, '', 0), isEmpty);
      expect(_labels(EditorLanguage.python, 'return'),
          isNot(contains('return')));
      // Snippet still offered when fully typed.
      expect(_labels(EditorLanguage.python, 'print'), contains('print'));
    });
  });

  group('applyCompletion', () {
    test('h1 expands to paired tag, cursor inside', () {
      final CompletionItem item = suggestionsFor(
              EditorLanguage.html, 'h', 1)
          .firstWhere((CompletionItem e) => e.label == 'h1');
      final TextEditingValue out = applyCompletion(_v('h', 1), item);
      expect(out.text, '<h1></h1>');
      expect(out.selection.start, 4);
    });
    test('print() cursor inside parens, keeps surrounding text', () {
      final CompletionItem item = suggestionsFor(
              EditorLanguage.python, 'x = pri', 7)
          .firstWhere((CompletionItem e) => e.label == 'print');
      final TextEditingValue out = applyCompletion(_v('x = pri', 7), item);
      expect(out.text, 'x = print()');
      expect(out.selection.start, 10);
    });
    test('console.log replaces dotted token', () {
      final CompletionItem item = suggestionsFor(
              EditorLanguage.javascript, 'console.l', 9)
          .firstWhere((CompletionItem e) => e.label == 'console.log');
      final TextEditingValue out =
          applyCompletion(_v('console.l', 9), item);
      expect(out.text, 'console.log()');
      expect(out.selection.start, 12);
    });
    test('ul>li snippet cursor inside li', () {
      final CompletionItem item = suggestionsFor(
              EditorLanguage.html, 'ul>', 3)
          .firstWhere((CompletionItem e) => e.label == 'ul>li');
      final TextEditingValue out = applyCompletion(_v('ul>', 3), item);
      expect(out.text, '<ul>\n  <li></li>\n</ul>');
      expect(out.text.substring(0, out.selection.start),
          '<ul>\n  <li>');
    });
    test('SELECT snippet', () {
      final CompletionItem item = suggestionsFor(
              EditorLanguage.sql, 'sel', 3)
          .firstWhere((CompletionItem e) => e.label == 'SELECT');
      final TextEditingValue out = applyCompletion(_v('sel', 3), item);
      expect(out.text, 'SELECT * FROM ');
      expect(out.selection.start, out.text.length);
    });
  });

  group('autoCloseHtmlTag', () {
    test('typing > after <h1> inserts </h1>, cursor between', () {
      final TextEditingValue? out = autoCloseHtmlTag(_v('<h1>', 4));
      expect(out?.text, '<h1></h1>');
      expect(out?.selection.start, 4);
    });
    test('attributes kept', () {
      final TextEditingValue? out =
          autoCloseHtmlTag(_v('<a href="x">', 12));
      expect(out?.text, '<a href="x"></a>');
      expect(out?.selection.start, 12);
    });
    test('void, self-closing, closing, doctype: no-op', () {
      expect(autoCloseHtmlTag(_v('<br>', 4)), isNull);
      expect(autoCloseHtmlTag(_v('<img src="x">', 13)), isNull);
      expect(autoCloseHtmlTag(_v('<div/>', 6)), isNull);
      expect(autoCloseHtmlTag(_v('</h1>', 5)), isNull);
      expect(autoCloseHtmlTag(_v('<!DOCTYPE html>', 15)), isNull);
    });
    test('already closed: no duplicate', () {
      expect(autoCloseHtmlTag(_v('<h1></h1>', 4)), isNull);
    });
    test('comparison operator is not a tag', () {
      expect(autoCloseHtmlTag(_v('a > b', 3)), isNull);
      expect(autoCloseHtmlTag(_v('x = 1 >', 7)), isNull);
    });
  });

  group('strict per-language separation', () {
    test('html gets no css/python/js/sql suggestions', () {
      // Inside a <style> block in an HTML file: still HTML only.
      expect(_labels(EditorLanguage.html, '<style>h1 { col'),
          isNot(contains('color')));
      expect(_labels(EditorLanguage.html, 'pri'),
          isNot(contains('print')));
      expect(_labels(EditorLanguage.html, 'con'),
          isNot(contains('console.log')));
      expect(_labels(EditorLanguage.html, 'sel'),
          isNot(contains('SELECT')));
    });
    test('css gets no html tags / python / js', () {
      final labels = _labels(EditorLanguage.css, 'h');
      // h1 is a CSS selector snippet, never an HTML tag snippet.
      final item = suggestionsFor(EditorLanguage.css, 'h', 1)
          .firstWhere((CompletionItem e) => e.label == 'h1');
      expect(item.insertText, contains('{'));
      expect(item.insertText, isNot(contains('<h1>')));
      expect(labels, isNot(contains('div')));
      expect(_labels(EditorLanguage.css, 'pri'),
          isNot(contains('print')));
      expect(_labels(EditorLanguage.css, 'con'),
          isNot(contains('console.log')));
    });
    test('python gets only python', () {
      expect(_labels(EditorLanguage.python, 'h1'), isNot(contains('h1')));
      expect(_labels(EditorLanguage.python, 'col'),
          isNot(contains('color')));
      expect(_labels(EditorLanguage.python, 'sel'),
          isNot(contains('SELECT')));
      expect(_labels(EditorLanguage.python, 'con'),
          isNot(contains('console.log')));
    });
    test('javascript gets only javascript', () {
      expect(_labels(EditorLanguage.javascript, 'pri'),
          isNot(contains('print')));
      expect(_labels(EditorLanguage.javascript, 'col'),
          isNot(contains('color')));
      expect(_labels(EditorLanguage.javascript, 'h1'),
          isNot(contains('h1')));
    });
    test('sql gets only sql', () {
      expect(_labels(EditorLanguage.sql, 'pri'),
          isNot(contains('print')));
      expect(_labels(EditorLanguage.sql, 'col'),
          isNot(contains('color')));
      expect(_labels(EditorLanguage.sql, 'h1'), isNot(contains('h1')));
    });
    test('editor language from file name', () {
      expect(editorLanguageForFile('index.html'), EditorLanguage.html);
      expect(editorLanguageForFile('style.css'), EditorLanguage.css);
      expect(editorLanguageForFile('script.js'),
          EditorLanguage.javascript);
      expect(editorLanguageForFile('main.py'), EditorLanguage.python);
      expect(editorLanguageForFile('query.sql'), EditorLanguage.sql);
    });
  });
}
