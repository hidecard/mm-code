/// v1.4.0 VS Code features A: terminal versions/shell/chain/
/// redirect, Command Palette fuzzy, workspace Search, Outline/
/// breadcrumbs, Problems basic check, Format.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mm_code/domain/terminal.dart';
import 'package:mm_code/domain/vscode_features.dart';
import 'package:mm_code/widgets/vscode_panels.dart';

void main() {
  group('terminal versions (Smith screenshot)', () {
    test('git/node --version have honest version text', () {
      expect(isVersionArg(['--version']), isTrue);
      expect(isVersionArg(['-v']), isTrue);
      expect(isVersionArg(['-V']), isTrue);
      expect(isVersionArg(['status']), isFalse);
      expect(toolVersionText('git'), contains('GitHub API'));
      expect(toolVersionText('node'), contains('JavaScript runtime'));
      expect(toolVersionText('python'), contains('3.14.2'));
      expect(toolVersionText('python3'), contains('Pyodide'));
      expect(toolVersionText('npm'), isNotNull);
      expect(toolVersionText('pip'), contains('micropip'));
      expect(toolVersionText('vite'), isNotNull);
      expect(toolVersionText('ls'), isNull);
    });

    test('new shell commands are listed + in help', () {
      for (final cmd in [
        'mkdir', 'touch', 'rm', 'mv', 'cp', 'tree', 'head', 'tail',
        'grep', 'wc', 'date', 'whoami', 'history', 'vite',
      ]) {
        expect(kTerminalCommands, contains(cmd), reason: cmd);
        expect(terminalHelpText(), contains(cmd), reason: cmd);
      }
    });
  });

  group('chain + redirect parsing', () {
    test('&& splits outside quotes only', () {
      expect(splitCommandChain('cd mm && npm install'),
          ['cd mm', 'npm install']);
      expect(splitCommandChain('echo "a && b" && ls'),
          ['echo "a && b"', 'ls']);
      expect(splitCommandChain('ls'), ['ls']);
    });

    test('> and >> parse, quoted > ignored', () {
      final r = parseRedirect('echo hello > notes.txt');
      expect(r.command, 'echo hello');
      expect(r.target, 'notes.txt');
      expect(r.append, isFalse);
      final a = parseRedirect('echo more >> notes.txt');
      expect(a.append, isTrue);
      expect(a.target, 'notes.txt');
      expect(parseRedirect('echo "a > b"').target, isNull);
      expect(parseRedirect('ls').target, isNull);
    });
  });

  group('shell pure helpers', () {
    final files = {
      'src/App.jsx': 'function App() {}\nconst x = 1;\n',
      'src/util.js': 'export const greet = () => "hi";\n',
      'README.md': '# Hello\nApp docs\n',
    };

    test('tree lists folders first with count', () {
      final tree = terminalTree(files, '');
      expect(tree.first, '.');
      expect(tree.join('\n'), contains('src/'));
      expect(tree.join('\n'), contains('App.jsx'));
      expect(tree.last, '3 files');
    });

    test('grep finds with path:line, -i case', () {
      expect(terminalGrep(files, 'App'), isNotEmpty);
      expect(terminalGrep(files, 'app', caseSensitive: false).length,
          greaterThan(terminalGrep(files, 'app').length));
      expect(terminalGrep(files, 'zzz'), isEmpty);
      expect(
          terminalGrep(files, 'greet', paths: ['src/util.js']).single,
          contains('src/util.js:1'));
    });

    test('wc counts', () {
      final wc = terminalWc('one two\nthree\n');
      expect(wc.lines, 2);
      expect(wc.words, 3);
      expect(terminalWc('').lines, 0);
    });
  });

  group('fuzzy palette', () {
    test('subsequence + ranking', () {
      expect(fuzzyScore('pal', 'Command Palette'), isNotNull);
      expect(fuzzyScore('xyz', 'Command Palette'), isNull);
      expect(fuzzyScore('', 'anything'), 0);
      final items = [
        const PaletteItem(id: 'a', title: 'Open Terminal'),
        const PaletteItem(id: 'b', title: 'Format Document'),
        const PaletteItem(id: 'c', title: 'Search in Files'),
      ];
      expect(rankPaletteItems(items, 'term').first.id, 'a');
      expect(rankPaletteItems(items, 'fmt').first.id, 'b');
      expect(rankPaletteItems(items, '').length, 3);
      expect(rankPaletteItems(items, 'qqq'), isEmpty);
    });
  });

  group('workspace search', () {
    test('hits with line/column, case toggle, skips assets', () {
      final files = {
        'a.js': 'const App = 1;\napp();\n',
        'b.py': 'print("app")\n',
        'img.png': 'data:image/png;base64,app',
      };
      final insensitive = searchProjectFiles(files, 'app');
      expect(insensitive.total, 3);
      final sensitive =
          searchProjectFiles(files, 'app', caseSensitive: true);
      expect(sensitive.total, 2);
      expect(sensitive.hits.first.path, 'a.js');
      expect(sensitive.hits.first.line, 2);
      expect(searchProjectFiles(files, '  ').total, 0);
    });
  });

  group('outline + breadcrumbs', () {
    test('python def/class/method', () {
      final symbols = outlineSymbols('main.py', '''
class Shop:
    def total(self):
        return 1

def greet(name):
    print(name)
''');
      expect(symbols.map((s) => s.name), ['Shop', 'total', 'greet']);
      expect(symbols[1].kind, 'method');
      expect(symbolAtLine(symbols, 3)?.name, 'total');
    });

    test('react component + arrow + class', () {
      final symbols = outlineSymbols('src/App.jsx', '''
function App() { return null; }
const Counter = () => null;
class Helper {}
const plain = () => 1;
''');
      expect(symbols.map((s) => (s.name, s.kind)), [
        ('App', 'component'),
        ('Counter', 'component'),
        ('Helper', 'class'),
        ('plain', 'function'),
      ]);
    });

    test('css selectors, sql tables, json keys, md headings', () {
      expect(
          outlineSymbols('style.css', '.card {\n  color: red;\n}\n')
              .single
              .name,
          '.card');
      expect(
          outlineSymbols('q.sql', 'CREATE TABLE products (id INT);')
              .single
              .name,
          'products');
      expect(
          outlineSymbols('package.json', '{\n  "name": "mm",\n  "deps": {}\n}')
              .map((s) => s.name),
          ['name', 'deps']);
      expect(outlineSymbols('README.md', '# Title\n## Sub\n').length, 2);
    });

    test('breadcrumbs', () {
      expect(breadcrumbsFor('src/App.jsx', symbol: 'App'),
          ['src', 'App.jsx', 'App']);
      expect(breadcrumbsFor('main.py'), ['main.py']);
    });
  });

  group('problems basic check', () {
    test('bracket mismatch + unclosed + unterminated string', () {
      expect(checkFile('a.js', 'function f() { return 1; }'), isEmpty);
      final unclosed = checkFile('a.js', 'function f() {');
      expect(unclosed.single.message, contains('မပိတ်ရသေး'));
      expect(unclosed.single.line, 1);
      expect(checkFile('a.js', 'const x = (1];'), isNotEmpty);
      expect(checkFile('a.js', 'const s = "abc;'), isNotEmpty);
      // Brackets in strings/comments do not count.
      expect(checkFile('a.js', 'const s = "{"; // }\n'), isEmpty);
    });

    test('json parse error with line', () {
      expect(checkFile('package.json', '{"a": 1}'), isEmpty);
      final bad = checkFile('package.json', '{\n  "a": }');
      expect(bad.single.message, contains('JSON'));
      expect(bad.single.line, 2);
    });

    test('python missing colon, html unclosed tag', () {
      expect(checkFile('main.py', 'def greet()\n    print(1)\n'),
          isNotEmpty);
      expect(checkFile('main.py', 'def greet():\n    print(1)\n'),
          isEmpty);
      expect(
          checkFile('index.html', '<div><p>hi</p>').single.message,
          contains('div'));
      expect(checkFile('index.html', '<div><p>hi</p></div>'), isEmpty);
    });

    test('project check sorted, assets skipped', () {
      final problems = checkProjectProblems({
        'b.js': 'const x = (1;',
        'a.json': '{bad}',
        'img.png': 'data:image/png;base64,xxx',
      });
      expect(problems.map((p) => p.path), ['a.json', 'b.js']);
    });
  });

  group('format', () {
    test('json pretty', () {
      expect(formatCode('package.json', '{"a":1,"b":[1,2]}'),
          '{\n  "a": 1,\n  "b": [\n    1,\n    2\n  ]\n}\n');
    });

    test('js brace re-indent + trailing trim + final newline', () {
      final formatted = formatCode(
          'a.js', 'function f() {   \nreturn 1;\n}\n\n\n\nf();');
      expect(formatted, 'function f() {\n  return 1;\n}\n\nf();\n');
    });

    test('python keeps indent, collapses blanks', () {
      expect(formatCode('main.py', 'def f():\n    return 1  \n\n\n\nf()'),
          'def f():\n    return 1\n\nf()\n');
    });
  });

  group('palette widget', () {
    testWidgets('filter + tap returns id', (tester) async {
      String? chosen;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () async {
                chosen = await showCommandPalette(
                  context,
                  hint: 'command',
                  items: const [
                    PaletteItem(id: 'terminal', title: 'Open Terminal'),
                    PaletteItem(id: 'format', title: 'Format Document'),
                  ],
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'term');
      await tester.pumpAndSettle();
      expect(find.text('Open Terminal'), findsOneWidget);
      expect(find.text('Format Document'), findsNothing);
      await tester.tap(find.text('Open Terminal'));
      await tester.pumpAndSettle();
      expect(chosen, 'terminal');
    });
  });
}
