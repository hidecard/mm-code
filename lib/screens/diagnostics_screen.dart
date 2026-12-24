import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../app.dart';
import '../runtime/js_runner.dart';
import '../runtime/loopback_server.dart';
import '../runtime/python_runner.dart';
import '../runtime/runtime_types.dart';
import '../runtime/webview_host.dart';

enum _Status { pass, fail, record, running }

class _DiagResult {
  final String name;
  String detail;
  _Status status;

  _DiagResult(this.name, this.detail, this.status);
}

/// Phone-gate measurements for the Pyodide Python runtime
/// (SPIKE_REPORT §7): cold/warm load, hello, interactive input, error
/// display, Stop, memory (process RSS), benchmarks, output flood,
/// repeat runs. Results can be shared as text.
class DiagnosticsScreen extends StatefulWidget {
  const DiagnosticsScreen({super.key});

  @override
  State<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends State<DiagnosticsScreen> {
  final WebViewHostController _host = WebViewHostController();
  final WebViewHostController _jsHost = WebViewHostController();
  final LoopbackAssetServer _server = LoopbackAssetServer();
  PythonRunner? _runner;
  JsRunner? _jsRunner;
  final List<_DiagResult> _results = [];
  bool _busy = false;
  bool _hasRunPython = false;
  int? _rssBeforeLoad;

  PythonRunner get _py {
    _runner ??= PythonRunner(_host, _server);
    return _runner!;
  }

  JsRunner get _js {
    _jsRunner ??= JsRunner(_jsHost);
    return _jsRunner!;
  }

  @override
  void initState() {
    super.initState();
    _rssBeforeLoad = ProcessInfo.currentRss;
  }

  @override
  void dispose() {
    _runner?.dispose();
    _jsRunner?.dispose();
    _server.stop();
    super.dispose();
  }

  void _setResult(String name, String detail, _Status status) {
    if (!mounted) return;
    setState(() {
      final existing = _results.where((r) => r.name == name).toList();
      if (existing.isEmpty) {
        _results.add(_DiagResult(name, detail, status));
      } else {
        existing.first.detail = detail;
        existing.first.status = status;
      }
    });
  }

  Future<RunOutcome> _collect(
    String code, {
    Duration timeout = const Duration(seconds: 30),
    List<String> stdin = const [],
  }) async {
    final outcome = await collectRun(
      _py,
      code,
      timeout: timeout,
      stdin: stdin,
    );
    _hasRunPython = true;
    return outcome;
  }

  String _rssMb(int bytes) =>
      '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

  Future<void> _testCold() async {
    const name = '1. Cold load (first Python run)';
    final wasCold = !_hasRunPython;
    _setResult(name, 'running…', _Status.running);
    final rssBefore = _rssBeforeLoad ?? ProcessInfo.currentRss;
    final watch = Stopwatch()..start();
    final outcome = await _collect('print("မင်္ဂလာပါ")');
    watch.stop();
    final rssAfter = ProcessInfo.currentRss;
    final loadMs = _py.lastLoadMs ?? watch.elapsedMilliseconds;
    final deltaMb = (rssAfter - rssBefore) / (1024 * 1024);
    final okOutput = outcome.stdout.contains('မင်္ဂလာပါ');
    _setResult(
      name,
      '${wasCold ? 'cold' : 'NOT cold (Python already ran in this screen)'}'
      ' • total ${watch.elapsedMilliseconds} ms'
      ' • load $loadMs ms (gate ≤ 6000 ms)'
      ' • SAB: ${_py.sabAvailable}'
      ' • output ok: $okOutput'
      ' • stdout: ${outcome.stdout.trim()}'
      '${outcome.stderr.isEmpty ? '' : ' • stderr: ${outcome.stderr.trim()}'}',
      !wasCold
          ? _Status.record
          : (loadMs <= 6000 && okOutput ? _Status.pass : _Status.fail),
    );
    _setResult(
      '7. Memory (process RSS, not PSS)',
      'before ${_rssMb(rssBefore)} • after load ${_rssMb(rssAfter)}'
      ' • delta ${deltaMb.toStringAsFixed(1)} MB (gate ≤ 150 MB)'
      ' • process RSS only; true PSS needs dumpsys/ActivityManager',
      deltaMb <= 150 ? _Status.pass : _Status.fail,
    );
  }

  /// Load-stage trace (v1.3.2): server → page → worker → Pyodide
  /// import → load → ready, plus loopback request log. If Python
  /// never becomes ready, this shows exactly where it stopped.
  Future<void> _testStages() async {
    const name = '0. Python load stages';
    _setResult(name, 'running…', _Status.running);
    final diag = await _py.diagnostics();
    final stages = (diag['stages'] as List?)?.join('\n') ?? '(none)';
    final requests =
        (diag['serverRequests'] as List?)?.join('\n') ?? '(none)';
    _setResult(
      name,
      'ready: ${diag['ready']} • last stage: ${diag['lastStage']}'
      '${diag['lastLoadError'] != null ? '\nload error: ${diag['lastLoadError']}' : ''}'
      '${diag['error'] != null ? '\nerror: ${diag['error']}' : ''}'
      '\n--- stages ---\n$stages'
      '\n--- loopback requests (port ${diag['serverPort']}) ---\n$requests',
      diag['ready'] == true ? _Status.pass : _Status.fail,
    );
  }

  Future<void> _testWarm() async {
    const name = '2. Warm load (terminate + reload)';
    _setResult(name, 'running…', _Status.running);
    // Terminate the current runtime, then load again from scratch.
    await _py.stop();
    _runner?.dispose();
    _runner = null;
    final watch = Stopwatch()..start();
    final outcome = await _collect('print("မင်္ဂလာပါ")');
    watch.stop();
    final loadMs = _py.lastLoadMs ?? watch.elapsedMilliseconds;
    final okOutput = outcome.stdout.contains('မင်္ဂလာပါ');
    _setResult(
      name,
      'total ${watch.elapsedMilliseconds} ms • load $loadMs ms'
      ' (gate ≤ 3000 ms) • SAB: ${_py.sabAvailable}'
      ' • output ok: $okOutput',
      loadMs <= 3000 && okOutput ? _Status.pass : _Status.fail,
    );
  }

  Future<void> _testHello() async {
    const name = '3. Hello run (Burmese print)';
    _setResult(name, 'running…', _Status.running);
    final watch = Stopwatch()..start();
    final outcome = await _collect('print("မင်္ဂလာပါ")');
    watch.stop();
    final okOutput = outcome.stdout.trim() == 'မင်္ဂလာပါ';
    _setResult(
      name,
      '${watch.elapsedMilliseconds} ms (gate ≤ 300 ms after ready)'
      ' • stdout: ${outcome.stdout.trim()} • Burmese ok: $okOutput',
      watch.elapsedMilliseconds <= 300 && okOutput
          ? _Status.pass
          : _Status.fail,
    );
  }

  Future<void> _testInput() async {
    const name = '4. Interactive input (2x input())';
    _setResult(name, 'running…', _Status.running);
    final answers = ['မောင်မောင်', '12'];
    var answerIndex = 0;
    var inputRequests = 0;
    final stdout = StringBuffer();
    final stderr = StringBuffer();
    final watch = Stopwatch()..start();
    final completer = Completer<void>();
    late final StreamSubscription<RunEvent> sub;
    sub = _py
        .run(
      'name = input("နာမည်: ")\n'
      'age = int(input("အသက်: "))\n'
      'print(name, age + 1)',
      timeout: const Duration(seconds: 30),
      stdin: const [],
    )
        .listen(
      (event) {
        switch (event.kind) {
          case RunEventKind.stdout:
            stdout.write(event.text);
            break;
          case RunEventKind.stderr:
            stderr.write(event.text);
            break;
          case RunEventKind.inputRequest:
            inputRequests++;
            if (answerIndex < answers.length) {
              _py.sendInput(answers[answerIndex++]);
            } else {
              _py.sendInput('');
            }
            break;
          case RunEventKind.done:
            if (!completer.isCompleted) completer.complete();
            break;
          case RunEventKind.clear:
          case RunEventKind.info:
            break;
        }
      },
      onError: (Object e) {
        stderr.write('$e');
        if (!completer.isCompleted) completer.complete();
      },
      onDone: () {
        if (!completer.isCompleted) completer.complete();
      },
    );
    await completer.future.timeout(
      const Duration(seconds: 35),
      onTimeout: () {},
    );
    await sub.cancel();
    watch.stop();
    _hasRunPython = true;
    final out = stdout.toString();
    final ok = out.contains('မောင်မောင်') && out.contains('13');
    _setResult(
      name,
      '${watch.elapsedMilliseconds} ms • input requests: $inputRequests'
      ' • SAB: ${_py.sabAvailable} (record yes/no)'
      ' • stdout: ${out.trim().replaceAll('\n', ' / ')}'
      '${stderr.isEmpty ? '' : ' • stderr: ${stderr.toString().trim()}'}',
      ok ? _Status.pass : _Status.fail,
    );
  }

  Future<void> _testErrors() async {
    const name = '5. Error display (clean traceback)';
    _setResult(name, 'running…', _Status.running);
    final nameError = await _collect('x = 1\nprint(y)');
    final indentError = await _collect('if True:\nprint("hi")');
    bool clean(RunOutcome o, String type) =>
        o.stderr.contains(type) && !o.stderr.contains('_pyodide');
    final ok = clean(nameError, 'NameError') &&
        clean(indentError, 'IndentationError');
    _setResult(
      name,
      'NameError clean: ${clean(nameError, 'NameError')}'
      ' • IndentationError clean: ${clean(indentError, 'IndentationError')}'
      '\n--- NameError stderr ---\n${nameError.stderr.trim()}'
      '\n--- IndentationError stderr ---\n${indentError.stderr.trim()}',
      ok ? _Status.pass : _Status.fail,
    );
  }

  Future<void> _testStop() async {
    const name = '6. Stop infinite loop';
    _setResult(name, 'running loop for 3 s…', _Status.running);
    final completer = Completer<void>();
    late final StreamSubscription<RunEvent> sub;
    sub = _py
        .run(
      'while True:\n    pass',
      timeout: const Duration(seconds: 60),
      stdin: const [],
    )
        .listen(
      (event) {
        if (event.kind == RunEventKind.done &&
            !completer.isCompleted) {
          completer.complete();
        }
      },
      onError: (Object e) {
        if (!completer.isCompleted) completer.complete();
      },
      onDone: () {
        if (!completer.isCompleted) completer.complete();
      },
    );
    _hasRunPython = true;
    await Future<void>.delayed(const Duration(seconds: 3));
    final watch = Stopwatch()..start();
    await _py.stop();
    await completer.future.timeout(
      const Duration(seconds: 10),
      onTimeout: () {},
    );
    watch.stop();
    await sub.cancel();
    final stopMs = watch.elapsedMilliseconds;
    // Next run must work (interrupt) or reload within the warm gate.
    final reloadWatch = Stopwatch()..start();
    final outcome = await _collect('print("မင်္ဂလာပါ")');
    reloadWatch.stop();
    final nextOk = outcome.stdout.contains('မင်္ဂလာပါ');
    _setResult(
      name,
      'stop latency $stopMs ms (gate ≤ 1000 ms)'
      ' • next run ${reloadWatch.elapsedMilliseconds} ms'
      ' • next run ok: $nextOk'
      ' • SAB: ${_py.sabAvailable}',
      stopMs <= 1000 && nextOk ? _Status.pass : _Status.fail,
    );
  }

  Future<void> _testBenchmarks() async {
    const name = '8. Benchmarks';
    _setResult(name, 'running…', _Status.running);
    final cases = <String, String>{
      'sum(1e6)': 'print(sum(range(1000000)))',
      'fib(25)': 'def fib(n):\n'
          '    return n if n < 2 else fib(n - 1) + fib(n - 2)\n'
          'print(fib(25))',
      'sort 100k': 'import random\n'
          'data = [random.random() for _ in range(100000)]\n'
          'data.sort()\n'
          'print(len(data))',
    };
    final parts = <String>[];
    for (final entry in cases.entries) {
      final watch = Stopwatch()..start();
      final outcome = await _collect(entry.value);
      watch.stop();
      parts.add(
        '${entry.key}: ${watch.elapsedMilliseconds} ms'
        ' (out ${outcome.stdout.trim()})',
      );
    }
    _setResult(
      name,
      '${parts.join(' • ')} • record only (sum ≤ 1000 ms expected)',
      _Status.record,
    );
  }

  Future<void> _testFlood() async {
    const name = '9. Output flood (20k lines)';
    _setResult(name, 'running…', _Status.running);
    final watch = Stopwatch()..start();
    final outcome = await _collect(
      'for i in range(20000):\n    print(i)',
      timeout: const Duration(seconds: 60),
    );
    watch.stop();
    final lineCount = outcome.stdout.isEmpty
        ? 0
        : outcome.stdout.split('\n').length;
    final rss = ProcessInfo.currentRss;
    _setResult(
      name,
      '${watch.elapsedMilliseconds} ms • stdout lines received: $lineCount'
      ' • chars: ${outcome.stdout.length}'
      ' • RSS now ${_rssMb(rss)}'
      ' • check the UI stayed responsive and a cap message shows'
      ' in the playground (record only here)',
      _Status.record,
    );
  }

  Future<void> _testRepeat() async {
    const name = '10. Repeat hello 10x';
    _setResult(name, 'running…', _Status.running);
    final times = <int>[];
    var allOk = true;
    for (var i = 0; i < 10; i++) {
      final watch = Stopwatch()..start();
      final outcome = await _collect('print("မင်္ဂလာပါ")');
      watch.stop();
      times.add(watch.elapsedMilliseconds);
      if (!outcome.stdout.contains('မင်္ဂလာပါ')) allOk = false;
    }
    _setResult(
      name,
      'times ms: ${times.join(', ')} • all ok: $allOk',
      allOk ? _Status.pass : _Status.fail,
    );
  }

  // ---- JavaScript smoke tests -------------------------------------------------

  Future<RunOutcome> _collectJs(
    String code, {
    List<String> stdin = const [],
  }) {
    return collectRun(
      _js,
      code,
      timeout: const Duration(seconds: 15),
      stdin: stdin,
    );
  }

  Future<void> _testJsArithmetic() async {
    const name = 'JS 1. console.log arithmetic';
    _setResult(name, 'running…', _Status.running);
    final watch = Stopwatch()..start();
    final outcome = await _collectJs('console.log(3500 * 3);');
    watch.stop();
    final ok = outcome.stdout.trim() == '10500' &&
        outcome.stderr.trim().isEmpty;
    _setResult(
      name,
      '${watch.elapsedMilliseconds} ms • stdout: ${outcome.stdout.trim()}'
      '${outcome.stderr.isEmpty ? '' : ' • stderr: ${outcome.stderr.trim()}'}',
      ok ? _Status.pass : _Status.fail,
    );
  }

  Future<void> _testJsPrompt() async {
    const name = 'JS 2. prompt() queued input';
    _setResult(name, 'running…', _Status.running);
    final watch = Stopwatch()..start();
    final outcome = await _collectJs(
      'const name = prompt("နာမည်:");\n'
      'console.log("မင်္ဂလာပါ " + name);',
      stdin: const ['မောင်မောင်'],
    );
    watch.stop();
    final ok = outcome.stdout.contains('မင်္ဂလာပါ မောင်မောင်');
    _setResult(
      name,
      '${watch.elapsedMilliseconds} ms'
      ' • stdout: ${outcome.stdout.trim().replaceAll('\n', ' / ')}'
      '${outcome.stderr.isEmpty ? '' : ' • stderr: ${outcome.stderr.trim()}'}',
      ok ? _Status.pass : _Status.fail,
    );
  }

  Future<void> _testJsError() async {
    const name = 'JS 3. ReferenceError clean';
    _setResult(name, 'running…', _Status.running);
    final outcome = await _collectJs('console.log(noSuchName);');
    final ok = outcome.stderr.contains('ReferenceError') &&
        !outcome.stderr.contains('_pyodide');
    _setResult(
      name,
      'stderr: ${outcome.stderr.trim()}',
      ok ? _Status.pass : _Status.fail,
    );
  }

  Future<void> _runOne(Future<void> Function() test) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await test();
    } catch (e) {
      _setResult('Error', '$e', _Status.fail);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runAll() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _testStages();
      await _testCold();
      await _testHello();
      await _testInput();
      await _testErrors();
      await _testBenchmarks();
      await _testFlood();
      await _testRepeat();
      await _testStop();
      await _testWarm();
      await _testJsArithmetic();
      await _testJsPrompt();
      await _testJsError();
    } catch (e) {
      _setResult('Error', '$e', _Status.fail);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _reportText() {
    final buffer = StringBuffer()
      ..writeln('Mm Code runtime diagnostics (phone gate)')
      ..writeln('Platform: ${Platform.operatingSystem} '
          '${Platform.operatingSystemVersion}')
      ..writeln('Processors: ${Platform.numberOfProcessors}')
      ..writeln('SAB available: ${_runner?.sabAvailable ?? 'unknown'}')
      ..writeln('Date: ${DateTime.now().toIso8601String()}')
      ..writeln('');
    for (final result in _results) {
      buffer.writeln(
        '[${result.status.name.toUpperCase()}] ${result.name}',
      );
      buffer.writeln(result.detail);
      buffer.writeln('');
    }
    return buffer.toString();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final scheme = Theme.of(context).colorScheme;

    Widget testButton(String label, Future<void> Function() test) {
      return OutlinedButton(
        onPressed: _busy ? null : () => _runOne(test),
        child: Text(label),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(s.diagnostics),
        actions: [
          IconButton(
            icon: const Icon(Icons.share_outlined),
            tooltip: s.shareResults,
            onPressed: _results.isEmpty
                ? null
                : () => Share.share(_reportText()),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          WebViewHost(controller: _host, visible: false),
          WebViewHost(controller: _jsHost, visible: false),
          Text(s.diagnosticsNote),
          const SizedBox(height: 8),
          Text(
            '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _busy ? null : _runAll,
            icon: const Icon(Icons.play_arrow),
            label: Text(s.runAllTests),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              testButton('0 Stages', _testStages),
              testButton('1 Cold', _testCold),
              testButton('2 Warm', _testWarm),
              testButton('3 Hello', _testHello),
              testButton('4 Input', _testInput),
              testButton('5 Errors', _testErrors),
              testButton('6 Stop', _testStop),
              testButton('8 Benchmarks', _testBenchmarks),
              testButton('9 Flood 20k', _testFlood),
              testButton('10 Repeat 10x', _testRepeat),
              testButton('JS 1 Arithmetic', _testJsArithmetic),
              testButton('JS 2 Prompt', _testJsPrompt),
              testButton('JS 3 Error', _testJsError),
            ],
          ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.only(top: 16),
              child: LinearProgressIndicator(),
            ),
          const SizedBox(height: 16),
          for (final result in _results)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: Icon(
                  switch (result.status) {
                    _Status.pass => Icons.check_circle_outline,
                    _Status.fail => Icons.cancel_outlined,
                    _Status.record => Icons.info_outline,
                    _Status.running => Icons.hourglass_empty,
                  },
                  color: switch (result.status) {
                    _Status.pass => scheme.primary,
                    _Status.fail => scheme.error,
                    _Status.record => scheme.onSurfaceVariant,
                    _Status.running => scheme.onSurfaceVariant,
                  },
                ),
                title: Text(result.name),
                subtitle: SelectableText(result.detail),
                trailing: Text(
                  switch (result.status) {
                    _Status.pass => 'PASS',
                    _Status.fail => 'FAIL',
                    _Status.record => s.recordOnly,
                    _Status.running => '…',
                  },
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          if (_results.isNotEmpty)
            OutlinedButton.icon(
              onPressed: () => Share.share(_reportText()),
              icon: const Icon(Icons.share_outlined),
              label: Text(s.shareResults),
            ),
        ],
      ),
    );
  }
}
