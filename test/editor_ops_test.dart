// Editor operations tests (pure logic): find/replace, comment
// toggling, duplicate/delete line, line/column maths, folding,
// bracket matching, plus the v1.1.0 autocomplete snippet search.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/domain/autocomplete.dart';
import '../lib/domain/editor_ops.dart';
import '../lib/models/models.dart';

void main() {
  group('findAll', () {
    test('case-insensitive by default, in order', () {
      expect(findAll('Cat cat CAT', 'cat'), <FindMatch>[
        const FindMatch(0, 3),
        const FindMatch(4, 7),
        const FindMatch(8, 11),
      ]);
    });
    test('caseSensitive', () {
      expect(findAll('Cat cat CAT', 'cat', caseSensitive: true),
          <FindMatch>[const FindMatch(4, 7)]);
    });
    test('non-overlapping', () {
      expect(findAll('aaaa', 'aa'),
          <FindMatch>[const FindMatch(0, 2), const FindMatch(2, 4)]);
      expect(findAll('aaa', 'aa'), <FindMatch>[const FindMatch(0, 2)]);
    });
    test('empty query, too-long query and no match', () {
      expect(findAll('abc', ''), isEmpty);
      expect(findAll('ab', 'abc'), isEmpty);
      expect(findAll('abc', 'z'), isEmpty);
      expect(findAll('', 'a'), isEmpty);
    });
    test('query is literal, not a regex', () {
      expect(findAll('a.c abc', 'a.c'), <FindMatch>[const FindMatch(0, 3)]);
    });
    test('wholeWord boundaries', () {
      expect(findAll('a cat, cats, cat', 'cat', wholeWord: true),
          <FindMatch>[const FindMatch(2, 5), const FindMatch(13, 16)]);
      // Digits and underscores are word characters too.
      expect(findAll('cat1 _cat cat_', 'cat', wholeWord: true), isEmpty);
      expect(findAll('cat', 'cat', wholeWord: true),
          <FindMatch>[const FindMatch(0, 3)]);
    });
    test('wholeWord treats non-ASCII as word characters', () {
      // Standalone က matches; the ကက pair does not.
      expect(findAll('က ကက', 'က', wholeWord: true),
          <FindMatch>[const FindMatch(0, 1)]);
    });
    test('FindMatch equality and length', () {
      expect(const FindMatch(2, 5), const FindMatch(2, 5));
      expect(const FindMatch(2, 5).length, 3);
      expect(const FindMatch(2, 5), isNot(const FindMatch(2, 6)));
    });
  });

  group('next/prevMatchIndex', () {
    final List<FindMatch> m = findAll('x x x', 'x'); // starts 0, 2, 4
    test('next is strictly after the cursor, wrapping', () {
      expect(nextMatchIndex(m, -1), 0);
      expect(nextMatchIndex(m, 0), 1); // match at cursor is current
      expect(nextMatchIndex(m, 1), 1);
      expect(nextMatchIndex(m, 4), 0); // wrap
      expect(nextMatchIndex(m, 99), 0);
    });
    test('prev is strictly before the cursor, wrapping', () {
      expect(prevMatchIndex(m, 4), 1);
      expect(prevMatchIndex(m, 3), 1);
      expect(prevMatchIndex(m, 0), 2); // wrap
      expect(prevMatchIndex(m, 99), 2);
    });
    test('empty matches', () {
      expect(nextMatchIndex(const <FindMatch>[], 0), -1);
      expect(prevMatchIndex(const <FindMatch>[], 0), -1);
    });
  });

  group('replaceOne / replaceAllMatches', () {
    test('replaceOne lands the cursor after the replacement', () {
      final r = replaceOne('hello world', const FindMatch(6, 11), 'there');
      expect(r.text, 'hello there');
      expect(r.cursor, 11);
    });
    test('replaceOne with empty and longer replacements', () {
      expect(replaceOne('abc', const FindMatch(1, 2), '').text, 'ac');
      expect(replaceOne('abc', const FindMatch(1, 2), '').cursor, 1);
      final r = replaceOne('abc', const FindMatch(1, 2), 'XYZ');
      expect(r.text, 'aXYZc');
      expect(r.cursor, 4);
    });
    test('replaceOne clamps an out-of-range match', () {
      final r = replaceOne('abc', const FindMatch(50, 60), 'x');
      expect(r.text, 'abcx');
      expect(r.cursor, 4);
    });
    test('replaceAllMatches counts and honours case/wholeWord', () {
      var r = replaceAllMatches('Cat cat', 'cat', 'dog');
      expect(r.text, 'dog dog');
      expect(r.count, 2);
      r = replaceAllMatches('Cat cat', 'cat', 'dog', caseSensitive: true);
      expect(r.text, 'Cat dog');
      expect(r.count, 1);
      r = replaceAllMatches('cats cat', 'cat', 'dog', wholeWord: true);
      expect(r.text, 'cats dog');
      expect(r.count, 1);
    });
    test('replaceAllMatches: no match, self-containing, literal \$', () {
      var r = replaceAllMatches('abc', 'z', 'x');
      expect(r.text, 'abc');
      expect(r.count, 0);
      r = replaceAllMatches('a a', 'a', 'aa');
      expect(r.text, 'aa aa');
      expect(r.count, 2);
      r = replaceAllMatches('x', 'x', r'$1');
      expect(r.text, r'$1');
      expect(r.count, 1);
      expect(replaceAllMatches('abc', '', 'x').count, 0);
    });
  });

  group('commentPrefixFor', () {
    test('per language', () {
      expect(commentPrefixFor(EditorLanguage.python), '#');
      expect(commentPrefixFor(EditorLanguage.javascript), '//');
      expect(commentPrefixFor(EditorLanguage.webJavascript), '//');
      expect(commentPrefixFor(EditorLanguage.sql), '--');
      expect(commentPrefixFor(EditorLanguage.css), '/*');
      expect(commentPrefixFor(EditorLanguage.html), '<!--');
    });
  });

  group('toggleComment', () {
    test('python single line, toggle twice restores text+selection', () {
      final once = toggleComment('x = 1', 0, 0, EditorLanguage.python);
      expect(once.text, '# x = 1');
      expect(once.selStart, 0);
      final twice =
          toggleComment(once.text, once.selStart, once.selEnd,
              EditorLanguage.python);
      expect(twice.text, 'x = 1');
      expect(twice.selStart, 0);
    });
    test('marker goes after indentation, cursor shifts with code', () {
      final once = toggleComment('    x = 1', 6, 6, EditorLanguage.python);
      expect(once.text, '    # x = 1');
      expect(once.selStart, 8);
      final twice = toggleComment(
          once.text, once.selStart, once.selEnd, EditorLanguage.python);
      expect(twice.text, '    x = 1');
      expect(twice.selStart, 6);
    });
    test('multi-line; selection ending at column 0 excludes last line',
        () {
      final once = toggleComment('a\nb\nc', 0, 3, EditorLanguage.python);
      expect(once.text, '# a\n# b\nc');
      expect(once.selStart, 0);
      expect(once.selEnd, 7);
      final twice = toggleComment(
          once.text, once.selStart, once.selEnd, EditorLanguage.python);
      expect(twice.text, 'a\nb\nc');
      expect(twice.selEnd, 3);
    });
    test('blank lines are skipped', () {
      final once = toggleComment('a\n\nb', 0, 4, EditorLanguage.python);
      expect(once.text, '# a\n\n# b');
      final twice = toggleComment(
          once.text, once.selStart, once.selEnd, EditorLanguage.python);
      expect(twice.text, 'a\n\nb');
    });
    test('mixed selection gains a layer, then restores exactly', () {
      final once = toggleComment('# a\nb', 0, 5, EditorLanguage.python);
      expect(once.text, '# # a\n# b');
      final twice = toggleComment(
          once.text, once.selStart, once.selEnd, EditorLanguage.python);
      expect(twice.text, '# a\nb');
    });
    test('uncomment: with/without space, indented', () {
      expect(toggleComment('# a\n# b', 0, 7, EditorLanguage.python).text,
          'a\nb');
      expect(toggleComment('#a', 0, 0, EditorLanguage.python).text, 'a');
      expect(toggleComment('  # a', 0, 0, EditorLanguage.python).text,
          '  a');
    });
    test('all-blank selection is commented, then restored', () {
      final once = toggleComment('', 0, 0, EditorLanguage.python);
      expect(once.text, '# ');
      expect(
          toggleComment(once.text, 0, 0, EditorLanguage.python).text, '');
      final spaces = toggleComment('  ', 0, 0, EditorLanguage.python);
      expect(spaces.text, '  # ');
      expect(toggleComment(spaces.text, 0, 0, EditorLanguage.python).text,
          '  ');
    });
    test('javascript and sql line comments', () {
      final js =
          toggleComment('let a = 1;', 5, 5, EditorLanguage.javascript);
      expect(js.text, '// let a = 1;');
      expect(js.selStart, 8);
      expect(
          toggleComment('SELECT 1', 0, 0, EditorLanguage.sql).text,
          '-- SELECT 1');
      expect(toggleComment('-- SELECT 1', 0, 0, EditorLanguage.sql).text,
          'SELECT 1');
    });
    test('css block comment per line, toggle twice restores', () {
      final once = toggleComment('color: red;', 0, 0, EditorLanguage.css);
      expect(once.text, '/* color: red; */');
      expect(toggleComment(once.text, 0, 0, EditorLanguage.css).text,
          'color: red;');
      const String block = 'a {\n  color: red;\n}';
      final wrapped =
          toggleComment(block, 0, block.length, EditorLanguage.css);
      expect(wrapped.text, '/* a { */\n  /* color: red; */\n/* } */');
      final back = toggleComment(wrapped.text, wrapped.selStart,
          wrapped.selEnd, EditorLanguage.css);
      expect(back.text, block);
    });
    test('css uncomment without spaces and blank line', () {
      expect(toggleComment('/*color*/', 0, 0, EditorLanguage.css).text,
          'color');
      final blank = toggleComment('', 0, 0, EditorLanguage.css);
      expect(blank.text, '/*  */');
      expect(toggleComment(blank.text, 0, 0, EditorLanguage.css).text, '');
    });
    test('html comment per line, indented, blank', () {
      final once =
          toggleComment('<p>hi</p>', 0, 0, EditorLanguage.html);
      expect(once.text, '<!-- <p>hi</p> -->');
      expect(toggleComment(once.text, 0, 0, EditorLanguage.html).text,
          '<p>hi</p>');
      expect(toggleComment('  <p>hi</p>', 0, 0, EditorLanguage.html).text,
          '  <!-- <p>hi</p> -->');
      final blank = toggleComment('', 0, 0, EditorLanguage.html);
      expect(blank.text, '<!--  -->');
      expect(toggleComment(blank.text, 0, 0, EditorLanguage.html).text, '');
    });
    test('reversed selection is normalised', () {
      final r = toggleComment('x=1', 3, 0, EditorLanguage.python);
      expect(r.text, '# x=1');
      expect(r.selStart, 0);
      expect(r.selEnd, 5);
    });
  });

  group('duplicateLine', () {
    test('single line, selection moves onto the copy', () {
      final r = duplicateLine('a\nb\nc', 2, 2);
      expect(r.text, 'a\nb\nb\nc');
      expect(r.selStart, 4);
      expect(r.selEnd, 4);
    });
    test('last line without trailing newline', () {
      final r = duplicateLine('a\nb', 2, 2);
      expect(r.text, 'a\nb\nb');
      expect(r.selStart, 4);
    });
    test('multi-line selection', () {
      final r = duplicateLine('a\nb\nc', 0, 3);
      expect(r.text, 'a\nb\na\nb\nc');
      expect(r.selStart, 4);
      expect(r.selEnd, 7);
    });
    test('indentation is copied; empty text', () {
      expect(duplicateLine('x\n  y\nz', 4, 4).text, 'x\n  y\n  y\nz');
      final r = duplicateLine('', 0, 0);
      expect(r.text, '\n');
      expect(r.selStart, 1);
    });
  });

  group('deleteLine', () {
    test('middle line, cursor keeps its place', () {
      final r = deleteLine('a\nb\nc', 2, 2);
      expect(r.text, 'a\nc');
      expect(r.selStart, 2);
      expect(r.selEnd, 2);
    });
    test('column is preserved, then clamped to the new line', () {
      final r = deleteLine('aaa\nbbb\nccc', 5, 5);
      expect(r.text, 'aaa\nccc');
      expect(r.selStart, 5);
      final clamped = deleteLine('a\nlongline\nc', 10, 10);
      expect(clamped.text, 'a\nc');
      expect(clamped.selStart, 3);
    });
    test('first and last lines leave no stray blank line', () {
      expect(deleteLine('a\nb', 0, 0).text, 'b');
      final last = deleteLine('a\nb', 2, 2);
      expect(last.text, 'a');
      expect(last.selStart, 1);
      final lastTwo = deleteLine('a\nb\nc', 2, 5);
      expect(lastTwo.text, 'a');
      expect(lastTwo.selStart, 1);
    });
    test('deleting everything', () {
      final r = deleteLine('a\nb', 0, 3);
      expect(r.text, '');
      expect(r.selStart, 0);
      expect(deleteLine('abc', 1, 1).text, '');
    });
    test('trailing-newline cases', () {
      // The empty last line: removing it removes the newline.
      final empty = deleteLine('a\n', 2, 2);
      expect(empty.text, 'a');
      expect(empty.selStart, 1);
      // A line before a trailing newline keeps the newline.
      final b = deleteLine('a\nb\n', 2, 2);
      expect(b.text, 'a\n');
      expect(b.selStart, 2);
    });
    test('selection ending at column 0 deletes only earlier lines', () {
      expect(deleteLine('a\nb\nc', 0, 2).text, 'b\nc');
    });
  });

  group('lineColAt / offsetOfLine', () {
    test('lineColAt is 1-based and clamped', () {
      expect(lineColAt('', 0), (line: 1, column: 1));
      expect(lineColAt('abc', 0), (line: 1, column: 1));
      expect(lineColAt('abc', 3), (line: 1, column: 4));
      expect(lineColAt('ab\ncd', 2), (line: 1, column: 3));
      expect(lineColAt('ab\ncd', 3), (line: 2, column: 1));
      expect(lineColAt('ab\ncd', 5), (line: 2, column: 3));
      expect(lineColAt('ab\ncd', 99), (line: 2, column: 3));
      expect(lineColAt('ab\ncd', -1), (line: 1, column: 1));
    });
    test('offsetOfLine is 1-based and clamped to the last line', () {
      const String text = 'ab\ncd\nef';
      expect(offsetOfLine(text, 1), 0);
      expect(offsetOfLine(text, 2), 3);
      expect(offsetOfLine(text, 3), 6);
      expect(offsetOfLine(text, 99), 6);
      expect(offsetOfLine(text, 0), 0);
      expect(offsetOfLine(text, -5), 0);
      expect(offsetOfLine('', 5), 0);
      expect(offsetOfLine('ab\n', 2), 3);
      expect(offsetOfLine('ab\n', 3), 3);
    });
    test('round trip', () {
      const String text = 'one\ntwo\nthree';
      for (int line = 1; line <= 3; line++) {
        expect(lineColAt(text, offsetOfLine(text, line)).line, line);
      }
    });
  });

  group('foldRangesFor', () {
    test('javascript nested bracket blocks', () {
      const String code = 'function f() {\n  if (x) {\n    go();\n  }\n}';
      expect(foldRangesFor(code, EditorLanguage.javascript),
          <FoldRange>[const FoldRange(0, 4), const FoldRange(1, 3)]);
    });
    test('single-line blocks do not fold', () {
      expect(foldRangesFor('if (x) { go(); }', EditorLanguage.javascript),
          isEmpty);
      expect(foldRangesFor('', EditorLanguage.javascript), isEmpty);
    });
    test('brackets in strings and comments are ignored', () {
      const String code = 'const s = "{";\n// }\nfunction f() {\n}';
      expect(foldRangesFor(code, EditorLanguage.javascript),
          <FoldRange>[const FoldRange(2, 3)]);
    });
    test('arrays and objects fold; same start keeps the outermost', () {
      expect(
          foldRangesFor('const a = [\n1,\n2\n];', EditorLanguage.javascript),
          <FoldRange>[const FoldRange(0, 3)]);
      const String code = 'function f() { if (x) {\n  go();\n  }\n}';
      expect(foldRangesFor(code, EditorLanguage.javascript),
          <FoldRange>[const FoldRange(0, 3)]);
    });
    test('a mismatched closer does not lose later folds', () {
      const String code = 'function f() {\n  ]\n  go();\n}';
      expect(foldRangesFor(code, EditorLanguage.javascript),
          <FoldRange>[const FoldRange(0, 3)]);
    });
    test('python indentation blocks', () {
      const String code =
          'def f():\n    x = 1\n    if x:\n        print(x)\nprint(f())';
      expect(foldRangesFor(code, EditorLanguage.python),
          <FoldRange>[const FoldRange(0, 3), const FoldRange(2, 3)]);
    });
    test('python: trailing blanks excluded, else folds separately', () {
      const String code = 'if x:\n    a()\n\n\nelse:\n    b()\n';
      expect(foldRangesFor(code, EditorLanguage.python),
          <FoldRange>[const FoldRange(0, 1), const FoldRange(4, 5)]);
    });
    test('python: one-liners, dict brackets, comment after colon', () {
      expect(foldRangesFor('if x: pass', EditorLanguage.python), isEmpty);
      expect(foldRangesFor('x = {\n  "a": 1,\n}', EditorLanguage.python),
          <FoldRange>[const FoldRange(0, 2)]);
      expect(
          foldRangesFor('if x:  # check\n    a()', EditorLanguage.python),
          <FoldRange>[const FoldRange(0, 1)]);
    });
    test('html paired tags; void and same-line tags do not fold', () {
      const String code = '<div>\n  <p>hi</p>\n  <br>\n</div>';
      expect(foldRangesFor(code, EditorLanguage.html),
          <FoldRange>[const FoldRange(0, 3)]);
      const String list = '<ul>\n<li>\ntext\n</li>\n</ul>';
      expect(foldRangesFor(list, EditorLanguage.html),
          <FoldRange>[const FoldRange(0, 4), const FoldRange(1, 3)]);
    });
    test('html tags inside comments are ignored', () {
      const String code = '<!-- <div> -->\n<p>\nhi\n</p>';
      expect(foldRangesFor(code, EditorLanguage.html),
          <FoldRange>[const FoldRange(1, 3)]);
    });
    test('css blocks and media query', () {
      const String code = 'body {\n  color: red;\n}\n'
          '@media (max-width: 600px) {\n  body { margin: 0; }\n}';
      expect(foldRangesFor(code, EditorLanguage.css),
          <FoldRange>[const FoldRange(0, 2), const FoldRange(3, 5)]);
    });
    test('sql brackets fold, BEGIN/END does not', () {
      expect(
          foldRangesFor(
              'CREATE TABLE t (\n  id INTEGER\n);', EditorLanguage.sql),
          <FoldRange>[const FoldRange(0, 2)]);
      expect(foldRangesFor('BEGIN;\nSELECT 1;\nEND;', EditorLanguage.sql),
          isEmpty);
    });
    test('FoldRange equality', () {
      expect(const FoldRange(0, 3), const FoldRange(0, 3));
      expect(const FoldRange(0, 3), isNot(const FoldRange(0, 4)));
    });
  });

  group('matchingBracket', () {
    test('at the bracket, either direction, nested types', () {
      const String text = '(a[b]c)';
      expect(matchingBracket(text, 0), 6);
      expect(matchingBracket(text, 6), 0);
      expect(matchingBracket(text, 2), 4);
      expect(matchingBracket(text, 4), 2);
    });
    test('cursor just after a bracket; between a pair; at end', () {
      expect(matchingBracket('(a[b]c)', 1), 6);
      expect(matchingBracket('()', 1), 0);
      expect(matchingBracket('(a)', 3), 0);
      expect(matchingBracket('(a)', 99), 0); // clamped
    });
    test('no bracket, empty text, unclosed, mismatched nesting', () {
      expect(matchingBracket('abc', 1), isNull);
      expect(matchingBracket('', 0), isNull);
      expect(matchingBracket('(a', 0), isNull);
      expect(matchingBracket('a)', 1), isNull);
      expect(matchingBracket('([)]', 0), isNull);
    });
    test('brackets in strings and comments are ignored', () {
      expect(
          matchingBracket('f(")", x)', 1,
              language: EditorLanguage.javascript),
          8);
      expect(matchingBracket('f(x) // )', 1), 3);
      expect(matchingBracket('f(x) # )', 1, language: EditorLanguage.python),
          3);
      expect(matchingBracket('f(x) # )', 1), 3); // generic heuristic
      expect(matchingBracket('"("', 1), isNull); // inside a string
    });
    test('css id selector and sql comment need the right rules', () {
      const String css = '#id {\n  color: red;\n}';
      expect(matchingBracket(css, 4, language: EditorLanguage.css),
          css.length - 1);
      expect(matchingBracket(css, 4), css.length - 1); // generic too
      expect(
          matchingBracket('SELECT (1) -- )', 7,
              language: EditorLanguage.sql),
          9);
    });
    test('html comment brackets are ignored', () {
      const String text = '<!-- ( -->\n<p>(x)</p>';
      final int open = text.indexOf('(x)');
      expect(matchingBracket(text, open, language: EditorLanguage.html),
          open + 2);
    });
  });

  group('autocomplete snippet search (v1.1.0)', () {
    List<String> labels(EditorLanguage lang, String text) =>
        suggestionsFor(lang, text, text.length)
            .map((CompletionItem e) => e.label)
            .toList();

    test('substring: typing log finds console.log first', () {
      expect(labels(EditorLanguage.javascript, 'log').first,
          'console.log');
    });
    test('segment search: element, color, hover', () {
      expect(labels(EditorLanguage.javascript, 'element'),
          contains('document.getElementById'));
      final List<String> css = labels(EditorLanguage.css, 'col');
      expect(css.first, 'color');
      expect(css, contains('background-color'));
      expect(labels(EditorLanguage.css, 'hover'), contains(':hover'));
    });
    test('detail search and fuzzy subsequence', () {
      expect(labels(EditorLanguage.python, 'loop'), contains('for'));
      expect(labels(EditorLanguage.javascript, 'clg'),
          contains('console.log'));
    });
    test('css tokens keep -, @, # and leading .', () {
      expect(currentToken('font-s', 6), (0, 'font-s'));
      expect(labels(EditorLanguage.css, 'font-s'), contains('font-size'));
      expect(labels(EditorLanguage.css, '@med'), contains('@media'));
      expect(labels(EditorLanguage.css, '#id'), contains('#id'));
      expect(labels(EditorLanguage.css, '.cl'), contains('.class'));
    });
    test('applying .class replaces the dot too (no ..class)', () {
      final CompletionItem item =
          suggestionsFor(EditorLanguage.css, '.cl', 3)
              .firstWhere((CompletionItem e) => e.label == '.class');
      final TextEditingValue out = applyCompletion(
        const TextEditingValue(
          text: '.cl',
          selection: TextSelection.collapsed(offset: 3),
        ),
        item,
      );
      expect(out.text, '.class {\n  \n}');
    });
    test('new snippets exist per language, still strictly separated', () {
      expect(labels(EditorLanguage.python, 'main'), contains('main'));
      expect(labels(EditorLanguage.javascript, 'fet'), contains('fetch'));
      expect(labels(EditorLanguage.html, 'div.c'),
          contains('div.container'));
      expect(labels(EditorLanguage.html, 'meta:v'), contains('meta:vp'));
      expect(labels(EditorLanguage.css, '@key'), contains('@keyframes'));
      expect(labels(EditorLanguage.css, '.cont'), contains('.container'));
      expect(labels(EditorLanguage.sql, 'prim'), contains('PRIMARY KEY'));
      expect(labels(EditorLanguage.sql, 'cas'), contains('CASE'));
      expect(labels(EditorLanguage.python, 'fetch'),
          isNot(contains('fetch')));
      expect(labels(EditorLanguage.html, 'fet'), isNot(contains('fetch')));
    });
  });
}
