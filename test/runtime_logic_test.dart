/// Pure-logic tests for the runtime layer: no WebView, no device.
/// The runners themselves need a real WebView (first CI / phone gate);
/// everything testable without one is covered here.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mm_code/runtime/html_preview.dart';
import 'package:mm_code/runtime/runtime_types.dart';
import 'package:mm_code/runtime/sql_runner.dart';
import 'package:mm_code/runtime/sql_sample.dart';

void main() {
  group('buildHtmlDocument', () {
    test('contains the offline CSP', () {
      final doc = buildHtmlDocument(html: '<p>hi</p>', css: '', js: '');
      expect(doc, contains("default-src 'none'"));
      expect(doc, contains("script-src 'unsafe-inline'"));
      expect(doc, contains('Content-Security-Policy'));
    });

    test('inlines css in style and js in script at body end', () {
      final doc = buildHtmlDocument(
        html: '<h1>မင်္ဂလာပါ</h1>',
        css: 'h1 { color: red; }',
        js: 'console.log("hello");',
      );
      expect(doc, contains('<style>'));
      expect(doc, contains('h1 { color: red; }'));
      expect(doc, contains('<h1>မင်္ဂလာပါ</h1>'));
      expect(doc, contains('console.log("hello");'));
      // Learner JS comes after the body HTML.
      expect(doc.indexOf('console.log("hello")'),
          greaterThan(doc.indexOf('<h1>')));
      // Console capture is injected.
      expect(doc, contains('MmCode'));
    });

    test('escapes closing script/style tags inside learner code', () {
      final doc = buildHtmlDocument(
        html: '',
        css: 'a::after { content: "</style>"; }',
        js: 'var s = "</script>";',
      );
      expect(doc, contains(r'<\/script>'));
      expect(doc, contains(r'<\/style>'));
      // Only the real closing tags remain unescaped: console
      // capture, dialog bridge, learner script, one style.
      expect('</script>'.allMatches(doc).length, 3);
      expect('</style>'.allMatches(doc).length, 1);
    });
  });

  group('preview dialog bridge (no native dialogs)', () {
    test('overrides prompt/alert/confirm before learner JS runs', () {
      final doc = buildHtmlDocument(
        html: '<p>hi</p>',
        css: '',
        js: 'const n = prompt("name:"); alert(n); confirm("ok?");',
      );
      expect(doc, contains('window.prompt ='));
      expect(doc, contains('window.alert ='));
      expect(doc, contains('window.confirm ='));
      expect(doc, contains('__mmNeedInput'));
      expect(doc, contains("type: 'needInput'"));
      expect(doc, contains("type: 'alert'"));
      // Bridge is in <head>, before body HTML and learner script,
      // so inline <script>/onclick in learner HTML is covered too.
      expect(doc.indexOf('window.prompt ='),
          lessThan(doc.indexOf('<p>hi</p>')));
      expect(doc.indexOf('window.prompt ='),
          lessThan(doc.indexOf('const n = prompt')));
    });

    test('queued answers are embedded as a JSON queue', () {
      final js = buildDialogBridgeJs(['Aung', 'true']);
      expect(js, contains('var queue = ["Aung","true"];'));
      expect(js, contains('queue.shift()'));
      final doc = buildHtmlDocument(
        html: '',
        css: '',
        js: '',
        dialogInputs: const ['သီရိ'],
      );
      expect(doc, contains('var queue = ["သီရိ"];'));
    });

    test('empty queue throws needInput sentinel, never native', () {
      final js = buildDialogBridgeJs(const []);
      expect(js, contains('var queue = [];'));
      expect(js, contains("kind: 'prompt'"));
      expect(js, contains("kind: 'confirm'"));
    });
  });

  group('splitSqlStatements', () {
    test('splits on semicolons', () {
      expect(
        splitSqlStatements('SELECT 1; SELECT 2;'),
        ['SELECT 1', 'SELECT 2'],
      );
    });

    test('semicolon inside a string does not split', () {
      expect(
        splitSqlStatements("INSERT INTO t VALUES ('a;b'); SELECT * FROM t"),
        ["INSERT INTO t VALUES ('a;b')", 'SELECT * FROM t'],
      );
    });

    test("escaped single quote '' is handled", () {
      expect(
        splitSqlStatements("SELECT 'it''s; ok'; SELECT 2"),
        ["SELECT 'it''s; ok'", 'SELECT 2'],
      );
    });

    test('comments do not split or produce statements', () {
      expect(
        splitSqlStatements('-- hello; world\nSELECT 1; /* x; y */'),
        ['-- hello; world\nSELECT 1'],
      );
      expect(splitSqlStatements('  ; ; '), isEmpty);
      expect(splitSqlStatements(''), isEmpty);
    });
  });

  group('isBlockedSql / isSelectStatement', () {
    test('blocks attach/detach/vacuum/pragma', () {
      expect(isBlockedSql("ATTACH DATABASE 'x.db' AS x"), isTrue);
      expect(isBlockedSql('detach x'), isTrue);
      expect(isBlockedSql('VACUUM'), isTrue);
      expect(isBlockedSql('PRAGMA table_info(products)'), isTrue);
      expect(isBlockedSql('-- comment\nPRAGMA user_version'), isTrue);
    });

    test('allows normal statements', () {
      expect(isBlockedSql('SELECT * FROM products'), isFalse);
      expect(isBlockedSql("INSERT INTO t VALUES ('pragma')"), isFalse);
      expect(isBlockedSql('CREATE TABLE t (id INTEGER)'), isFalse);
    });

    test('select detection', () {
      expect(isSelectStatement('SELECT 1'), isTrue);
      expect(isSelectStatement('  select * from t'), isTrue);
      expect(isSelectStatement('WITH x AS (SELECT 1) SELECT * FROM x'),
          isTrue);
      expect(isSelectStatement('INSERT INTO t VALUES (1)'), isFalse);
      expect(isSelectStatement('UPDATE t SET a = 1'), isFalse);
    });
  });

  group('collectRun', () {
    test('answers inputRequest from the stdin queue, clear resets',
        () async {
      final runner = _FakeRunner();
      final outcome = await collectRun(
        runner,
        'name = input()',
        timeout: const Duration(seconds: 5),
        stdin: ['Smith'],
      );
      expect(runner.answers, ['Smith']);
      // First attempt output was cleared; only the re-run counts.
      expect(outcome.stdout, 'Hello Smith\n');
      expect(outcome.exitCode, 0);
      expect(outcome.timedOut, isFalse);
    });

    test('empty stdin queue answers with empty string', () async {
      final runner = _FakeRunner();
      final outcome = await collectRun(
        runner,
        'name = input()',
        timeout: const Duration(seconds: 5),
      );
      expect(runner.answers, ['']);
      expect(outcome.stdout, 'Hello \n');
    });

    test('timeout outcome is flagged', () async {
      final runner = _TimeoutRunner();
      final outcome = await collectRun(
        runner,
        'while True: pass',
        timeout: const Duration(seconds: 1),
      );
      expect(outcome.exitCode, -1);
      expect(outcome.timedOut, isTrue);
    });
  });

  group('kSampleDatabases', () {
    test('has shop and students seeded from asset files', () {
      expect(kSampleDatabases.keys, containsAll(['shop', 'students']));
      expect(kSampleDatabases['shop']!.assetPath, 'assets/db/shop.sql');
      expect(
          kSampleDatabases['students']!.assetPath, 'assets/db/students.sql');
    });

    test('schema descriptions match the real seed tables', () {
      final shop = kSampleDatabases['shop']!;
      expect(shop.schemaDescription, contains('products'));
      expect(shop.schemaDescription, contains('credit'));
      expect(shop.schemaDescription, contains('price_mmk'));
      final students = kSampleDatabases['students']!;
      expect(students.schemaDescription, contains('marks'));
      expect(students.schemaDescription, contains('fees'));
    });
  });
}

/// Fake runner with re-run input semantics: first attempt asks for
/// input, sendInput emits clear and the final output.
class _FakeRunner implements CodeRunner {
  final List<String> answers = [];
  StreamController<RunEvent>? _controller;
  bool _running = false;

  @override
  bool get isRunning => _running;

  @override
  Stream<RunEvent> run(
    String code, {
    required Duration timeout,
    List<String> stdin = const [],
  }) {
    _running = true;
    final controller = StreamController<RunEvent>();
    _controller = controller;
    scheduleMicrotask(() {
      controller.add(const RunEvent(RunEventKind.stdout, 'Name? '));
      controller.add(
          const RunEvent(RunEventKind.inputRequest, '', prompt: 'Name? '));
    });
    return controller.stream;
  }

  @override
  void sendInput(String line) {
    answers.add(line);
    final controller = _controller!;
    controller.add(const RunEvent(RunEventKind.clear, ''));
    controller.add(RunEvent(RunEventKind.stdout, 'Hello $line\n'));
    controller.add(const RunEvent(RunEventKind.done, '', exitCode: 0));
    _running = false;
    unawaited(controller.close());
  }

  @override
  Future<void> stop() async {}

  @override
  void dispose() {}
}

class _TimeoutRunner implements CodeRunner {
  @override
  bool get isRunning => false;

  @override
  Stream<RunEvent> run(
    String code, {
    required Duration timeout,
    List<String> stdin = const [],
  }) {
    return Stream.fromIterable([
      const RunEvent(RunEventKind.stderr, 'Timeout [$kTimeoutMarker]\n'),
      const RunEvent(RunEventKind.done, '', exitCode: -1),
    ]);
  }

  @override
  void sendInput(String line) {}

  @override
  Future<void> stop() async {}

  @override
  void dispose() {}
}
