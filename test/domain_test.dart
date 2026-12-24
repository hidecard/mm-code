// Domain-layer tests for Mm Code.
//
// Relative imports are used so this file does not depend on the
// package name chosen in pubspec.yaml by the scaffolding stream.

import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/domain/editor_logic.dart';
import '../lib/domain/error_explain.dart';
import '../lib/domain/exercise_check.dart';
import '../lib/domain/highlight.dart';
import '../lib/domain/licence.dart';
import '../lib/domain/srs.dart';
import '../lib/domain/zip_writer.dart';
import '../lib/models/models.dart';

TextEditingValue _v(String text, int cursor) {
  return TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: cursor),
  );
}

TextEditingValue _sel(String text, int start, int end) {
  return TextEditingValue(
    text: text,
    selection: TextSelection(baseOffset: start, extentOffset: end),
  );
}

void main() {
  group('highlight.tokenize', () {
    const Map<EditorLanguage, String> samples = <EditorLanguage, String>{
      EditorLanguage.python:
          '# comment\ndef greet(name):\n    msg = f"Hello {name}"\n'
              '    print(msg, len(name), 42, 3.14)\n'
              "    s = '''multi\nline'''\n    return True\n",
      EditorLanguage.javascript:
          '// comment\nconst x = 10;\nfunction add(a, b) {\n'
              '  console.log(`sum \${a + b}`);\n  return Math.max(a, b);\n}\n'
              '/* block\ncomment */\nlet s = \'hi\';\n',
      EditorLanguage.html:
          '<!DOCTYPE html>\n<html>\n<head><style>\n'
              'body { color: red; margin: 0px; } /* css */\n'
              '</style></head>\n<body>\n<!-- note -->\n'
              '<h1 class="title">Hello</h1>\n'
              '<script>console.log("hi", 7);</script>\n'
              '</body>\n</html>\n',
      EditorLanguage.sql:
          '-- comment\nSELECT name, COUNT(*) AS total\nFROM students\n'
              "WHERE age >= 18 AND city = 'Yangon'\n"
              'GROUP BY name ORDER BY total DESC LIMIT 10;\n',
      EditorLanguage.css:
          '/* css */\nbody { color: #00796b; margin: 0px; '
              'display: flex; font-family: "sans-serif"; }\n'
              'h1 { font-size: 24px; }\n',
    };

    for (final MapEntry<EditorLanguage, String> e in samples.entries) {
      test('round-trips ${e.key}', () {
        final List<CodeToken> tokens = tokenize(e.value, e.key);
        expect(tokens.map((CodeToken t) => t.text).join(), e.value);
        final Set<TokenKind> kinds =
            tokens.map((CodeToken t) => t.kind).toSet();
        expect(kinds, contains(TokenKind.keyword));
        expect(kinds, contains(TokenKind.string));
        expect(kinds, contains(TokenKind.comment));
        expect(kinds, contains(TokenKind.number));
      });
    }

    test('python builtin and keyword kinds', () {
      final List<CodeToken> tokens =
          tokenize('print(len(x))', EditorLanguage.python);
      expect(
        tokens.where((CodeToken t) => t.text == 'print').single.kind,
        TokenKind.builtin,
      );
      expect(
        tokens.where((CodeToken t) => t.text == 'len').single.kind,
        TokenKind.builtin,
      );
    });

    test('never throws on partial code and round-trips', () {
      const List<String> partials = <String>[
        '',
        'def f(',
        'x = "unterminated',
        "y = '''triple",
        '/* open comment',
        '<div class="x',
        '<style>body { color:',
        "SELECT * FROM t WHERE x = 'open",
        '`template \${x}',
        'a = 1e+',
        '# only a comment',
      ];
      for (final EditorLanguage lang in EditorLanguage.values) {
        for (final String code in partials) {
          final List<CodeToken> tokens = tokenize(code, lang);
          expect(
            tokens.map((CodeToken t) => t.text).join(),
            code,
            reason: '$lang: $code',
          );
        }
      }
    });

    test('sql keywords are case-insensitive', () {
      final List<CodeToken> tokens =
          tokenize('select COUNT(*) from t', EditorLanguage.sql);
      expect(
        tokens.where((CodeToken t) => t.text == 'select').single.kind,
        TokenKind.keyword,
      );
      expect(
        tokens.where((CodeToken t) => t.text == 'COUNT').single.kind,
        TokenKind.builtin,
      );
    });
  });

  group('editor_logic', () {
    test('insertSymbol inserts a pair with cursor in the middle', () {
      final TextEditingValue r = insertSymbol(_v('x = ', 4), '(');
      expect(r.text, 'x = ()');
      expect(r.selection.start, 5);
      expect(r.selection.isCollapsed, isTrue);
    });

    test('insertSymbol wraps a selection in a pair', () {
      final TextEditingValue r = insertSymbol(_sel('print x', 6, 7), '(');
      expect(r.text, 'print (x)');
      expect(r.selection.start, 7);
      expect(r.selection.end, 8);
    });

    test('insertSymbol wraps a selection in quotes', () {
      final TextEditingValue r = insertSymbol(_sel('name', 0, 4), '"');
      expect(r.text, '"name"');
      expect(r.selection.start, 1);
      expect(r.selection.end, 5);
    });

    test('insertSymbol plain symbol replaces selection', () {
      final TextEditingValue r = insertSymbol(_sel('a ? b', 2, 3), '+');
      expect(r.text, 'a + b');
      expect(r.selection.start, 3);
    });

    test('indentSelection at a bare cursor inserts 4 spaces', () {
      final TextEditingValue r = indentSelection(_v('x = 1', 0));
      expect(r.text, '    x = 1');
      expect(r.selection.start, 4);
    });

    test('indentSelection indents every touched line', () {
      const String code = 'a = 1\nb = 2\nc = 3';
      final TextEditingValue r = indentSelection(_sel(code, 0, code.length));
      expect(r.text, '    a = 1\n    b = 2\n    c = 3');
      expect(r.selection.start, 4);
      expect(r.selection.end, r.text.length);
    });

    test('dedentSelection removes up to 4 spaces per line', () {
      const String code = '    a = 1\n  b = 2\nc = 3';
      final TextEditingValue r = dedentSelection(_sel(code, 0, code.length));
      expect(r.text, 'a = 1\nb = 2\nc = 3');
    });

    test('dedentSelection on cursor line only', () {
      final TextEditingValue r = dedentSelection(_v('    x = 1', 9));
      expect(r.text, 'x = 1');
      expect(r.selection.start, 5);
    });

    test('handleNewline copies indent', () {
      const String code = 'if x:\n    print(x)';
      final TextEditingValue r = handleNewline(_v(code, code.length));
      expect(r.text, '$code\n    ');
      expect(r.selection.start, r.text.length);
    });

    test('handleNewline adds indent after colon', () {
      const String code = 'if x:';
      final TextEditingValue r = handleNewline(_v(code, code.length));
      expect(r.text, 'if x:\n    ');
      expect(r.selection.start, r.text.length);
    });

    test('handleNewline adds indent after brace and splits pairs', () {
      final TextEditingValue r = handleNewline(_v('function f() {}', 14));
      expect(r.text, 'function f() {\n    \n}');
      expect(r.selection.start, 19);
    });

    test('handleNewline in empty file and mid-line (Enter key)', () {
      final TextEditingValue empty = handleNewline(_v('', 0));
      expect(empty.text, '\n');
      expect(empty.selection.start, 1);
      final TextEditingValue mid = handleNewline(_v('abcd', 2));
      expect(mid.text, 'ab\ncd');
      expect(mid.selection.start, 3);
    });

    test('handleNewline replaces selection', () {
      final TextEditingValue r = handleNewline(_sel('aXYZb', 1, 4));
      expect(r.text, 'a\nb');
      expect(r.selection.start, 2);
    });

    test('handleNewline between html tags keeps indent', () {
      const String code = '<body>\n  <h1></h1>';
      final TextEditingValue r =
          handleNewline(_v(code, code.length - 5));
      expect(r.text, '<body>\n  <h1>\n  </h1>');
    });

    test('lineCountOf', () {
      expect(lineCountOf(''), 1);
      expect(lineCountOf('a'), 1);
      expect(lineCountOf('a\nb'), 2);
      expect(lineCountOf('a\n'), 2);
      expect(lineCountOf('a\nb\nc'), 3);
    });
  });

  group('error_explain', () {
    test('python NameError from traceback', () {
      const String stderr = 'Traceback (most recent call last):\n'
          '  File "<exec>", line 2, in <module>\n'
          "NameError: name 'x' is not defined\n";
      final ErrorExplanation? e = explainPythonError(stderr);
      expect(e, isNotNull);
      expect(e!.errorType, 'NameError');
      expect(e.titleMm, contains('NameError'));
      expect(e.explainMm, isNotEmpty);
      expect(e.fixMm, isNotEmpty);
      expect(e.lessonUrl, 'https://www.atuthin.com/python');
    });

    test('python IndentationError', () {
      final ErrorExplanation? e = explainPythonError(
        'IndentationError: unexpected indent',
      );
      expect(e!.errorType, 'IndentationError');
    });

    test('explainPythonErrorType maps structured errors directly', () {
      final ErrorExplanation? e =
          explainPythonErrorType('ZeroDivisionError', 'division by zero');
      expect(e!.errorType, 'ZeroDivisionError');
      expect(e.fixMm, isNotEmpty);
    });

    test('explainPythonErrorType covers EOFError and KeyboardInterrupt',
        () {
      expect(
        explainPythonErrorType('EOFError', 'EOF when reading a line')!
            .errorType,
        'EOFError',
      );
      expect(
        explainPythonErrorType('KeyboardInterrupt', '')!.errorType,
        'KeyboardInterrupt',
      );
      // Bare type name at the end of a traceback also parses.
      expect(
        explainPythonError('Traceback...\nKeyboardInterrupt')!.errorType,
        'KeyboardInterrupt',
      );
    });

    test('unknown python error gets a generic explanation', () {
      final ErrorExplanation? e =
          explainPythonError('WeirdCustomError: something odd');
      expect(e, isNotNull);
      expect(e!.errorType, 'WeirdCustomError');
      expect(e.explainMm, contains('WeirdCustomError'));
    });

    test('no error line returns null', () {
      expect(explainPythonError('just some output\n'), isNull);
      expect(explainPythonErrorType('', ''), isNull);
    });

    test('extractPythonErrorLine takes the last frame', () {
      const String stderr = 'Traceback (most recent call last):\n'
          '  File "<exec>", line 5, in <module>\n'
          '  File "<exec>", line 2, in greet\n'
          "NameError: name 'x' is not defined\n";
      expect(extractPythonErrorLine(stderr), 2);
      expect(extractPythonErrorLine('no frames here'), isNull);
    });

    test('js ReferenceError', () {
      final ErrorExplanation? e =
          explainJsError('ReferenceError: x is not defined');
      expect(e!.errorType, 'ReferenceError');
      expect(e.fixMm, isNotEmpty);
      expect(e.lessonUrl, 'https://www.atuthin.com/js');
      expect(explainJsError('all good'), isNull);
    });

    test('extractJsErrorLine', () {
      expect(extractJsErrorLine('SyntaxError: bad token (line 3)'), 3);
      expect(extractJsErrorLine('TypeError: x is not a function'), isNull);
    });

    test('sql no such table / column / syntax / unique', () {
      expect(
        explainSqlError('no such table: student')!.errorType,
        'NoSuchTable',
      );
      expect(
        explainSqlError('no such column: nam')!.errorType,
        'NoSuchColumn',
      );
      expect(
        explainSqlError('near "SELEC": syntax error')!.errorType,
        'SyntaxError',
      );
      expect(
        explainSqlError('UNIQUE constraint failed: students.id')!
            .errorType,
        'UniqueConstraint',
      );
      expect(
        explainSqlError('no such table: t')!.lessonUrl,
        'https://www.atuthin.com/mysql',
      );
      expect(explainSqlError('some other failure')!.errorType, 'SqlError');
      expect(explainSqlError(''), isNull);
    });
  });

  group('srs', () {
    final DateTime now = DateTime(2026, 12, 23, 10);

    test('wrong resets to stage 0, due in 1 day', () {
      final SrsState s = srsAfterWrong(now);
      expect(s.stage, 0);
      expect(s.nextReview, now.add(const Duration(days: 1)));
    });

    test('correct advances stage and schedules interval', () {
      final SrsState s1 = srsAfterCorrect(0, now);
      expect(s1.stage, 1);
      expect(s1.nextReview, now.add(const Duration(days: 1)));

      final SrsState s2 = srsAfterCorrect(1, now);
      expect(s2.stage, 2);
      expect(s2.nextReview, now.add(const Duration(days: 3)));

      final SrsState s3 = srsAfterCorrect(2, now);
      expect(s3.stage, 3);
      expect(s3.nextReview, now.add(const Duration(days: 7)));
    });

    test('correct at stage 3 graduates', () {
      final SrsState s = srsAfterCorrect(3, now);
      expect(s.stage, 4);
      expect(s.nextReview, isNull);
      // Already-graduated stays graduated.
      expect(srsAfterCorrect(4, now).nextReview, isNull);
    });

    test('isDue', () {
      expect(isDue(null, now), isFalse);
      expect(isDue(now.subtract(const Duration(hours: 1)), now), isTrue);
      expect(isDue(now, now), isTrue);
      expect(isDue(now.add(const Duration(days: 1)), now), isFalse);
    });
  });

  group('exercise_check', () {
    test('normalizeOutput handles CRLF, trailing spaces, blank lines', () {
      expect(normalizeOutput('a  \r\nb\t\r\n\r\n'), 'a\nb');
      expect(normalizeOutput('a\n\nb\n'), 'a\n\nb');
      expect(normalizeOutput(''), '');
      expect(normalizeOutput('\n\n'), '');
      expect(normalizeOutput('  indented  '), '  indented');
    });

    test('outputMatches and checkPredict', () {
      expect(outputMatches('6\n', '6'), isTrue);
      expect(outputMatches('6', '7'), isFalse);
      expect(outputMatches('a\nb', 'a\n\nb'), isFalse);
      expect(checkPredict('Hello  \n', 'Hello'), isTrue);
      expect(checkPredict('hello', 'Hello'), isFalse);
    });

    test('buildTestProgram contains user code and harness', () {
      const ExerciseTest test = ExerciseTest(
        name: 'adds numbers',
        code: 'print(add(2, 3))',
        expectedOutput: '5',
      );
      final String program = buildTestProgram(
        CodeLanguage.python,
        'def add(a, b):\n    return a + b',
        test,
      );
      expect(program, contains('def add(a, b):'));
      expect(program, contains('print(add(2, 3))'));
      expect(program, contains('# --- Mm Code test: adds numbers ---'));
      expect(
        program.indexOf('def add'),
        lessThan(program.indexOf('print(add')),
      );

      final String js = buildTestProgram(
        CodeLanguage.javascript,
        'function add(a, b) { return a + b; }',
        test,
      );
      expect(js, contains('// --- Mm Code test:'));
    });

    test('checkHtml required/forbidden, case and whitespace', () {
      const String code = '<!DOCTYPE html>\n<html>\n<body>\n'
          '  <H1 class="title">\n    Hello\n  </H1>\n'
          '  <p>Welcome</p>\n</body>\n</html>';
      expect(
        checkHtml(code, <String>['<h1', 'hello', '<p>'], <String>[]),
        isTrue,
      );
      // Whitespace runs collapse before comparing.
      expect(
        checkHtml(
          '<p>  hello\n   world </p>',
          <String>['hello world'],
          <String>[],
        ),
        isTrue,
      );
      // Missing required fragment fails.
      expect(
        checkHtml(code, <String>['<img'], <String>[]),
        isFalse,
      );
      // Forbidden fragment present (any case) fails.
      expect(
        checkHtml(code, <String>['<h1'], <String>['<P>']),
        isFalse,
      );
      expect(
        checkHtml(code, <String>['<h1'], <String>['<script']),
        isTrue,
      );
      // Empty fragments are ignored.
      expect(checkHtml(code, <String>[''], <String>['']), isTrue);
    });

    test('serializeSqlResult', () {
      final String s = serializeSqlResult(
        <String>['name', 'age'],
        <List<Object?>>[
          <Object?>['Aung', 20],
          <Object?>['Su', null],
        ],
      );
      expect(s, 'name|age\nAung|20\nSu|NULL');
      expect(serializeSqlResult(<String>['x'], <List<Object?>>[]), 'x');
    });
  });

  group('zip_writer', () {
    test('crc32 known value', () {
      expect(crc32('123456789'.codeUnits), 0xCBF43926);
      expect(crc32(<int>[]), 0);
    });

    test('buildZip produces a stored ZIP with EOCD', () {
      final Uint8List zip = buildZip(<String, String>{
        'main.py': 'print("hi")\n',
        'notes/readme.txt': 'hello',
      });
      // Local file header signature PK\x03\x04.
      expect(zip.sublist(0, 4), <int>[0x50, 0x4B, 0x03, 0x04]);
      // End of central directory signature PK\x05\x06 at the end.
      final int eocdAt = zip.length - 22;
      expect(
        zip.sublist(eocdAt, eocdAt + 4),
        <int>[0x50, 0x4B, 0x05, 0x06],
      );
      // Entry counts in the EOCD.
      final ByteData bd = ByteData.sublistView(zip);
      expect(bd.getUint16(eocdAt + 8, Endian.little), 2);
      expect(bd.getUint16(eocdAt + 10, Endian.little), 2);
      // Central directory signature present.
      final int centralAt = bd.getUint32(eocdAt + 16, Endian.little);
      expect(
        zip.sublist(centralAt, centralAt + 4),
        <int>[0x50, 0x4B, 0x01, 0x02],
      );
      // Filenames and content are in the archive verbatim (stored).
      final String asText = String.fromCharCodes(zip);
      expect(asText, contains('main.py'));
      expect(asText, contains('notes/readme.txt'));
      expect(asText, contains('print("hi")'));
    });

    test('buildZip of no files is just an EOCD', () {
      final Uint8List zip = buildZip(<String, String>{});
      expect(zip.length, 22);
      expect(zip.sublist(0, 4), <int>[0x50, 0x4B, 0x05, 0x06]);
    });
  });

  group('licence', () {
    test('valid formats', () {
      expect(isValidLicenceFormat('MMCODE-AB12-CD34-EF56'), isTrue);
      expect(isValidLicenceFormat('mmcode-ab12-cd34-ef56'), isTrue);
      expect(isValidLicenceFormat('  MMCODE-AB12-CD34-EF56  '), isTrue);
    });

    test('invalid formats', () {
      expect(isValidLicenceFormat('MMCODE-AB12-CD34'), isFalse);
      expect(isValidLicenceFormat('MMCODE-AB12-CD34-EF567'), isFalse);
      expect(isValidLicenceFormat('XXXXXX-AB12-CD34-EF56'), isFalse);
      expect(isValidLicenceFormat('MMCODE-AB1!-CD34-EF56'), isFalse);
      expect(isValidLicenceFormat(''), isFalse);
    });

    test('normalizeLicence trims, strips spaces, uppercases', () {
      expect(
        normalizeLicence('  mmcode-ab12 cd34-ef56 '),
        'MMCODE-AB12CD34-EF56',
      );
    });
  });
}
