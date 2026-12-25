/// Python runner: Pyodide 314.0.8 (CPython 3.14.2) in a module
/// Worker inside the hidden WebView (Pyodide 314 requires a module
/// worker; main-thread fallback on any worker init failure),
/// assets served by [LoopbackAssetServer].
///
/// Behaviour (adapted from the M0 spike proof):
///  * The worker loads once and stays alive across runs; the page is
///    loaded lazily on first use and preloads Pyodide immediately.
///  * input(): true interactive input via SharedArrayBuffer when the
///    WebView grants it under cross-origin isolation (COOP/COEP from
///    the loopback server). Phone-unverified: whether Android WebView
///    grants SAB here is a spike gate item. Without SAB, input uses
///    collect-and-re-run (EOF → ask user → re-run with the answer
///    queued; side effects repeat, label honestly in UI).
///  * Stop/timeout: graceful interrupt first (SAB byte = 2 →
///    KeyboardInterrupt, interpreter survives), wait up to 1 s, else
///    terminate the worker; the next run reloads Pyodide and says so.
///  * Errors arrive structured: stderr event carries the clean
///    student-frame traceback plus [RunEvent.errorType]/[RunEvent.errorLine]
///    for the Burmese explanation mapping.
///  * Output is coalesced and capped at 2000 lines / 200 KB.
///  * Project files: [run] accepts [files] written into MEMFS before the
///    run; changed/new text files come back through [onFilesChanged].
///    MEMFS vanishes when the worker dies, so sync every run. Limits:
///    relative names only, 50 files, 64 KB each, 256 KB total, binary
///    skipped, deletions not reported.
///  * open() is ALLOWED inside the MEMFS sandbox (Python ch.09 file
///    exercises depend on it); persistence is the file sync above.
///  * turtle/tkinter do not exist in Pyodide; importing them gets an
///    honest Burmese/English note appended to stderr.
///  * If the Pyodide assets are missing from the bundle, the runner
///    reports that clearly and never fakes execution.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show AssetManifest, rootBundle;

import '../domain/pip_packages.dart';
import 'loopback_server.dart';
import 'runtime_types.dart';
import 'webview_host.dart';

class PythonRunner implements CodeRunner {
  PythonRunner(this.host, this.server) {
    _subscription = host.messages.listen(_onMessage);
  }

  final WebViewHostController host;
  final LoopbackAssetServer server;

  /// Called with changed/new project text files after each run
  /// (see library doc for limits). May be null.
  void Function(Map<String, String> files)? onFilesChanged;

  /// Package specs to re-install once Python is ready (persisted
  /// list from the Packages UI). Installing downloads wheels, so
  /// this needs internet; failures are reported through
  /// [onPackageEvent], never hidden. Set before first use.
  List<String> packagesToRestore = const [];

  /// Human-readable package events (restore progress/results).
  void Function(String message)? onPackageEvent;

  bool _restoreStarted = false;
  final List<Completer<PipInstallResult>> _pipInstallWaiters = [];
  Completer<List<PipPackage>>? _pipListWaiter;

  bool get isInstallingPackage => _pipInstallWaiters.isNotEmpty;

  late final StreamSubscription<String> _subscription;
  bool _pageLoaded = false;
  bool _disposed = false;
  bool _needsReloadInfo = false;

  // Diagnostics from the worker 'ready' message.
  int? _lastLoadMs;
  bool? _sabAvailable;
  bool? _crossOriginIsolated;
  String? _runtimeMode; // 'worker' | 'main' (fallback)
  String? _pythonVersion;
  Completer<void>? _readyCompleter;

  /// Load stages seen from the page/worker (server-started,
  /// page-loaded, worker-starting, worker-started,
  /// pyodide-importing, pyodide-imported, pyodide-loading,
  /// pyodide-loaded, ready) with elapsed ms. Shown in run output
  /// and diagnostics so a phone screenshot pinpoints where load
  /// stops (Smith v1.3.1: silent 60s timeout).
  final List<String> loadStages = [];
  final Stopwatch _stageWatch = Stopwatch();
  String? _lastLoadError;

  String get lastLoadStage =>
      loadStages.isEmpty ? 'none' : loadStages.last;

  /// Milliseconds the last Pyodide load took, once known.
  int? get lastLoadMs => _lastLoadMs;

  /// Whether SharedArrayBuffer interactive input is available, once known.
  bool? get sabAvailable => _sabAvailable;

  /// Whether the runner page is cross-origin isolated, once known.
  bool? get crossOriginIsolated => _crossOriginIsolated;

  /// 'worker' or 'main' (main-thread fallback), once known.
  String? get runtimeMode => _runtimeMode;

  StreamController<RunEvent>? _controller;
  String _code = '';
  Duration _timeout = const Duration(seconds: 5);
  List<String> _inputs = [];
  Map<String, String> _files = const {};
  bool _waitingInput = false;
  bool _waitingInteractive = false;
  bool _stopRequested = false;
  bool _timeoutRequested = false;
  Timer? _timer;
  Timer? _escalateTimer;

  String? _nextErrorType;
  String? _nextErrorMsg;
  int? _nextErrorLine;

  int _outputChars = 0;
  int _outputLines = 0;
  final StringBuffer _pendingStdout = StringBuffer();
  Timer? _flushTimer;

  @override
  bool get isRunning => _controller != null;

  @override
  Stream<RunEvent> run(
    String code, {
    required Duration timeout,
    List<String> stdin = const [],
    Map<String, String> files = const {},
  }) {
    if (isRunning) {
      return Stream.fromIterable(const [
        RunEvent(RunEventKind.stderr,
            'Program တစ်ခု run နေဆဲဖြစ်ပါသည် (A program is already running)\n'),
        RunEvent(RunEventKind.done, '', exitCode: -1),
      ]);
    }
    _code = code;
    // Execution timeout floor 10s (Smith phone v1.3.0: simple
    // print timed out at 5s). Pyodide cold load is NOT counted:
    // _start waits for 'ready' before _attempt arms this timer.
    _timeout = timeout < const Duration(seconds: 10)
        ? const Duration(seconds: 10)
        : timeout;
    _inputs = List<String>.of(stdin);
    _files = files;
    _waitingInput = false;
    _waitingInteractive = false;
    _stopRequested = false;
    _timeoutRequested = false;
    _nextErrorType = null;
    _nextErrorMsg = null;
    _nextErrorLine = null;
    final controller = StreamController<RunEvent>();
    _controller = controller;
    unawaited(_start());
    return controller.stream;
  }

  /// Loads Python if needed and reports runtime facts for the
  /// diagnostics screen: loadMs, sabAvailable, crossOriginIsolated,
  /// pythonVersion, ready. Never throws; failures come back as
  /// `{'ready': false, 'error': ...}`.
  Future<Map<String, Object?>> diagnostics() async {
    try {
      await _ensurePage();
      if (_lastLoadMs == null) {
        _readyCompleter ??= Completer<void>();
        await _readyCompleter!.future
            .timeout(const Duration(seconds: 60));
      }
      return {
        'ready': _lastLoadMs != null,
        'loadMs': _lastLoadMs,
        'sabAvailable': _sabAvailable,
        'crossOriginIsolated': _crossOriginIsolated,
        'mode': _runtimeMode,
        'pythonVersion': _pythonVersion,
        'stages': List<String>.of(loadStages),
        'lastStage': lastLoadStage,
        'lastLoadError': _lastLoadError,
        'serverPort': server.port,
        'serverRequests': List<String>.of(server.requestLog),
      };
    } catch (error) {
      return {'ready': false, 'error': '$error'};
    }
  }

  Future<void> _ensurePage() async {
    if (_pageLoaded) return;
    // Never fake execution: if the bundled assets are absent, say so.
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final assets = manifest.listAssets();
    const required = [
      'assets/pyodide/pyodide.js',
      'assets/pyodide/pyodide.asm.mjs',
      'assets/pyodide/pyodide.asm.wasm',
      'assets/pyodide/python_stdlib.zip',
    ];
    final missing = required.where((a) => !assets.contains(a)).toList();
    if (missing.isNotEmpty) {
      throw StateError(
        'Python asset မတွေ့ပါ (Pyodide assets missing from app bundle: '
        '${missing.join(', ')})',
      );
    }
    _stageWatch
      ..reset()
      ..start();
    loadStages.clear();
    _lastLoadError = null;
    await server.start();
    _recordStage('server-started', 'port ${server.port}');
    await host.loadUrl(server.url('runner/python.html'));
    _pageLoaded = true;
    // Belt-and-braces: page auto-starts the worker on load, but
    // ask explicitly too (older cached page / race safety).
    try {
      await host.runJs('window.mmPreload && window.mmPreload();');
    } catch (_) {
      // Page may still be navigating; its own auto-start covers it.
    }
  }

  void _recordStage(String stage, [String detail = '']) {
    final entry = '$stage @${_stageWatch.elapsedMilliseconds}ms'
        '${detail.isEmpty ? '' : ' ($detail)'}';
    if (loadStages.isEmpty || loadStages.last != entry) {
      loadStages.add(entry);
    }
    if (isRunning && _lastLoadMs == null) {
      _emit(RunEvent(RunEventKind.info, 'Python stage: $entry\n'));
    }
  }

  /// Reset so the next run reloads page+worker from scratch
  /// (retry after a load timeout/error instead of waiting on a
  /// dead page forever).
  void _resetForRetry() {
    _pageLoaded = false;
    _lastLoadMs = null;
    _readyCompleter = null;
    _restoreStarted = false;
    unawaited(host.runJs('if (window.mmTerminate) window.mmTerminate();')
        .catchError((Object _) {}));
  }

  Future<void> _start() async {
    try {
      await _ensurePage();
      if (!isRunning || _stopRequested) return; // stopped while loading
      if (_lastLoadMs == null) {
        // Cold load (first run / after terminate): show progress
        // and wait up to 60s. This wait is outside the execution
        // timeout — previously the 5s timer armed immediately and
        // a cold Pyodide load on the phone ate the whole budget,
        // so even print() reported MmCodeTimeout.
        _emit(const RunEvent(RunEventKind.info,
            'Python ပြင်နေတယ်… (Preparing Python, first run '
            'takes a few seconds)\n'));
        _readyCompleter ??= Completer<void>();
        try {
          await _readyCompleter!.future
              .timeout(const Duration(seconds: 60));
        } on TimeoutException {
          final stages = loadStages.join(' → ');
          _resetForRetry();
          throw StateError(
            'Python စတင်တာ အချိန်ကုန်သွားပါပြီ (Python load timed '
            'out after 60s). Last stage: $lastLoadStage. '
            'Stages: ${stages.isEmpty ? 'none — page never reported' : stages}. '
            'Run ကို ထပ်နှိပ်ပြီး ပြန်ကြိုးစားပါ (tap Run to retry).',
          );
        }
        if (!isRunning || _stopRequested) return;
      }
      if (_needsReloadInfo) {
        _needsReloadInfo = false;
        _emit(const RunEvent(RunEventKind.info,
            'Python ကို ပြန်စတင်နေပါသည်… (Reloading Python…)\n'));
      }
      await _attempt();
    } catch (error) {
      _emit(RunEvent(RunEventKind.stderr, '$error\n'));
      _finish(-1);
    }
  }

  Future<void> _attempt() async {
    _outputChars = 0;
    _outputLines = 0;
    _armTimer();
    await host.runJs(
      'window.mmRun(${jsonEncode(_code)}, ${jsonEncode(_inputs)}, '
      '${jsonEncode(_files)});',
    );
  }

  void _armTimer() {
    _timer?.cancel();
    // Paused while waiting for input; re-armed on answer / re-run.
    _timer = Timer(_timeout, () {
      _timeoutRequested = true;
      unawaited(_gracefulThenEscalate());
    });
  }

  /// Graceful interrupt, then hard terminate if the run has not
  /// finished within 1 s. Used by both Stop and timeout.
  Future<void> _gracefulThenEscalate() async {
    try {
      await host.runJs('if (window.mmStop) window.mmStop();');
    } catch (_) {
      // Page not ready; escalation below still terminates.
    }
    _escalateTimer?.cancel();
    _escalateTimer = Timer(const Duration(seconds: 1), () {
      if (!isRunning) return;
      unawaited(host.runJs('if (window.mmTerminate) window.mmTerminate();'));
      _needsReloadInfo = true;
      _restoreStarted = false;
      _lastLoadMs = null;
      _readyCompleter = null;
      // Reload the runner page on next run: in main-thread
      // fallback mode a wedged (infinite-loop) page cannot even
      // process mmTerminate, but navigation interrupts it. In
      // worker mode the worker is dead anyway, so this costs the
      // same Pyodide reload either way.
      _pageLoaded = false;
      _finishStopOrTimeout();
    });
  }

  void _finishStopOrTimeout() {
    _flushStdout();
    if (_timeoutRequested) {
      _emit(RunEvent(
        RunEventKind.stderr,
        'အချိန်ကုန်သွားပါပြီ — program ကို ရပ်လိုက်ပါသည် '
        '(Timeout: program stopped after ${_timeout.inSeconds}s) '
        '[$kTimeoutMarker]\n',
      ));
      _finish(-1);
    } else {
      _emit(const RunEvent(RunEventKind.info, 'ရပ်လိုက်ပါပြီ (Stopped)\n'));
      _finish(-2);
    }
  }

  void _onMessage(String raw) {
    if (_disposed) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return;
    }
    if (decoded is! Map) return;
    final type = decoded['type'];

    if (type == 'ready') {
      _recordStage('ready');
      _lastLoadMs = (decoded['loadMs'] as num?)?.toInt();
      _sabAvailable = decoded['sab'] == true;
      _crossOriginIsolated = decoded['crossOriginIsolated'] == true;
      _runtimeMode = '${decoded['mode'] ?? 'worker'}';
      _pythonVersion = '${decoded['pythonVersion'] ?? ''}';
      final completer = _readyCompleter;
      if (completer != null && !completer.isCompleted) completer.complete();
      unawaited(_restorePackages());
      if (isRunning) {
        _emit(RunEvent(
          RunEventKind.info,
          'Python အဆင်သင့်ဖြစ်ပါပြီ (Python $_pythonVersion ready, '
          '$_runtimeMode mode, loaded in ${_lastLoadMs}ms)\n',
        ));
      }
      return;
    }

    if (type == 'stage') {
      _recordStage('${decoded['stage'] ?? 'unknown'}',
          '${decoded['detail'] ?? ''}');
      return;
    }

    if (type == 'loadError') {
      _lastLoadError = '${decoded['error'] ?? 'unknown'}';
      _recordStage('load-error', _lastLoadError!);
      final completer = _readyCompleter;
      _readyCompleter = null;
      _pageLoaded = false; // next run reloads the page (retry)
      if (completer != null && !completer.isCompleted) {
        completer.completeError(StateError(
            'Python စတင်လို့ မရပါ (Python failed to load: '
            '${decoded['error'] ?? 'unknown'})'));
      }
      return;
    }
    if (type == 'pip-result') {
      final result = PipInstallResult(
        spec: '${decoded['spec'] ?? ''}',
        ok: decoded['ok'] == true,
        error: '${decoded['error'] ?? ''}',
        installed: parseInstalledPackages(decoded['installed']),
      );
      if (_pipInstallWaiters.isNotEmpty) {
        _pipInstallWaiters.removeAt(0).complete(result);
      }
      return;
    }
    if (type == 'pip-list') {
      final waiter = _pipListWaiter;
      _pipListWaiter = null;
      waiter?.complete(parseInstalledPackages(decoded['installed']));
      return;
    }

    if (!isRunning) return;
    final suppressing = _stopRequested || _timeoutRequested;
    switch (type) {
      case 'stdout':
        if (!suppressing) {
          _onOutput(RunEventKind.stdout, '${decoded['text'] ?? ''}');
        }
      case 'stderr':
        _flushStdout();
        if (!suppressing) {
          _onOutput(
            RunEventKind.stderr,
            '${decoded['text'] ?? ''}',
            errorType: _nextErrorType,
            errorLine: _nextErrorLine,
          );
          _maybeTurtleNote();
        }
        _nextErrorType = null;
        _nextErrorMsg = null;
        _nextErrorLine = null;
      case 'pyError':
        _nextErrorType = '${decoded['errorType'] ?? 'Error'}';
        _nextErrorMsg = '${decoded['msg'] ?? ''}';
        _nextErrorLine = (decoded['line'] as num?)?.toInt();
      case 'info':
        _flushStdout();
        _emit(RunEvent(RunEventKind.info, '${decoded['text'] ?? ''}'));
      case 'needInput':
        _flushStdout();
        _timer?.cancel();
        _waitingInput = true;
        _waitingInteractive = decoded['interactive'] == true;
        _emit(RunEvent(RunEventKind.inputRequest, '',
            prompt: '${decoded['prompt'] ?? ''}'));
      case 'done':
        _flushStdout();
        final files = decoded['files'];
        if (files is Map && files.isNotEmpty) {
          onFilesChanged?.call(
            files.map((k, v) => MapEntry('$k', '$v')),
          );
        }
        if (suppressing) {
          _escalateTimer?.cancel();
          _finishStopOrTimeout();
        } else {
          _finish((decoded['exitCode'] as num?)?.toInt() ?? 0);
        }
    }
  }

  void _maybeTurtleNote() {
    if (_nextErrorType != 'ModuleNotFoundError') return;
    final msg = _nextErrorMsg ?? '';
    if (!msg.contains('turtle') && !msg.contains('tkinter')) return;
    _emit(const RunEvent(
      RunEventKind.stderr,
      'မှတ်ချက်: turtle/tkinter ကို Mm Code တွင် run ၍ မရပါ '
      '(Note: turtle/tkinter cannot run in Mm Code — there is no GUI '
      'window here. Read the AtuThin lesson explanation instead.)\n',
    ));
  }

  void _onOutput(
    RunEventKind kind,
    String text, {
    String? errorType,
    int? errorLine,
  }) {
    if (text.isEmpty) return;
    _outputChars += text.length;
    _outputLines += '\n'.allMatches(text).length;
    if (_outputChars > kMaxOutputChars || _outputLines > kMaxOutputLines) {
      final excess = _outputChars - kMaxOutputChars;
      final keep = excess > 0 && excess < text.length
          ? text.substring(0, text.length - excess)
          : (excess >= text.length ? '' : text);
      if (keep.isNotEmpty) {
        if (kind == RunEventKind.stdout) {
          _pendingStdout.write(keep);
          _flushStdout();
        } else {
          _emit(RunEvent(kind, keep,
              errorType: errorType, errorLine: errorLine));
        }
      }
      // Flood: hard-terminate; a graceful interrupt may never be
      // reached between prints, and the worker must stop now.
      unawaited(host.runJs('if (window.mmTerminate) window.mmTerminate();'));
      _needsReloadInfo = true;
      _restoreStarted = false;
      _lastLoadMs = null;
      _readyCompleter = null;
      _pageLoaded = false; // see escalate path: navigation unwedges
      _emit(const RunEvent(
        RunEventKind.stderr,
        '\nOutput များလွန်းသဖြင့် ရပ်လိုက်ပါသည် '
        '(Output limit reached: 2000 lines / 200 KB — program stopped)\n',
      ));
      _finish(1);
      return;
    }
    if (kind == RunEventKind.stdout) {
      _pendingStdout.write(text);
      _flushTimer ??= Timer(const Duration(milliseconds: 16), _flushStdout);
    } else {
      _emit(RunEvent(kind, text, errorType: errorType, errorLine: errorLine));
    }
  }

  void _flushStdout() {
    _flushTimer?.cancel();
    _flushTimer = null;
    if (_pendingStdout.isEmpty) return;
    final text = _pendingStdout.toString();
    _pendingStdout.clear();
    _emit(RunEvent(RunEventKind.stdout, text));
  }

  @override
  void sendInput(String line) {
    if (!isRunning || !_waitingInput) return;
    _waitingInput = false;
    if (_waitingInteractive) {
      // SAB path: program continues where it blocked; no re-run.
      _waitingInteractive = false;
      _armTimer();
      unawaited(host.runJs('window.mmAnswerInput(${jsonEncode(line)});'));
    } else {
      // Re-run fallback: whole program from the top, answer queued.
      _inputs = [..._inputs, line];
      _emit(const RunEvent(RunEventKind.clear, ''));
      unawaited(_attempt().catchError((Object error) {
        _emit(RunEvent(RunEventKind.stderr, 'Run error: $error\n'));
        _finish(-1);
      }));
    }
  }

  @override
  Future<void> stop() async {
    if (!isRunning || _stopRequested) return;
    _stopRequested = true;
    _timer?.cancel();
    if (_lastLoadMs == null) {
      // Still cold-loading: nothing executing yet. Finish now;
      // _start sees _stopRequested after its ready-wait and the
      // queued run is dropped by mmTerminate below.
      unawaited(host.runJs('if (window.mmTerminate) window.mmTerminate();'));
      _needsReloadInfo = true;
      _restoreStarted = false;
      _readyCompleter = null;
      _finishStopOrTimeout();
      return;
    }
    if (_waitingInput && !_waitingInteractive) {
      // Re-run fallback: the program already ended at EOF and the
      // worker is idle. Sending an interrupt now would poison the
      // next run, so just finish.
      _finishStopOrTimeout();
      return;
    }
    await _gracefulThenEscalate();
  }

  void _emit(RunEvent event) {
    final controller = _controller;
    if (controller != null && !controller.isClosed) controller.add(event);
  }

  void _finish(int exitCode) {
    _timer?.cancel();
    _timer = null;
    _escalateTimer?.cancel();
    _escalateTimer = null;
    _flushTimer?.cancel();
    _flushTimer = null;
    _pendingStdout.clear();
    _waitingInput = false;
    _waitingInteractive = false;
    _stopRequested = false;
    _timeoutRequested = false;
    final controller = _controller;
    _controller = null;
    if (controller != null && !controller.isClosed) {
      controller.add(RunEvent(RunEventKind.done, '', exitCode: exitCode));
      unawaited(controller.close());
    }
  }

  Future<void> _ensureReady() async {
    await _ensurePage();
    if (_lastLoadMs == null) {
      _readyCompleter ??= Completer<void>();
      try {
        await _readyCompleter!.future
            .timeout(const Duration(seconds: 60));
      } on TimeoutException {
        _resetForRetry();
        throw StateError('Python စတင်တာ အချိန်ကုန်သွားပါပြီ '
            '(Python load timed out). Last stage: $lastLoadStage. '
            'ထပ်ကြိုးစားပါ (retry).');
      }
    }
  }

  /// Re-install persisted packages after Python (re)starts.
  /// Sequential, best-effort, each result reported. Needs internet.
  Future<void> _restorePackages() async {
    if (_restoreStarted || packagesToRestore.isEmpty) return;
    _restoreStarted = true;
    for (final spec in packagesToRestore) {
      onPackageEvent?.call(
          'Package ပြန် install လုပ်နေပါသည်: $spec (internet လိုပါတယ်)…');
      final result = await installPackage(spec);
      onPackageEvent?.call(result.ok
          ? 'Package အဆင်သင့်ဖြစ်ပါပြီ: $spec'
          : 'Package install မရပါ: $spec — ${explainPipError(result.error)} '
              '${result.error}');
    }
  }

  /// micropip.install([spec]). Downloads the wheel — needs
  /// internet. Returns the real micropip result/error; never fakes
  /// success. Refuses while a program is running.
  Future<PipInstallResult> installPackage(String spec) async {
    final normalized = normalizePackageSpec(spec);
    if (normalized == null) {
      return PipInstallResult(
        spec: spec,
        ok: false,
        error: 'Package နာမည် မမှန်ပါ (invalid package name): $spec',
      );
    }
    if (isRunning) {
      return PipInstallResult(
        spec: normalized,
        ok: false,
        error: 'Program run နေတုန်း install လုပ်လို့ မရပါ '
            '(stop the running program first)',
      );
    }
    try {
      await _ensureReady();
      final waiter = Completer<PipInstallResult>();
      _pipInstallWaiters.add(waiter);
      await host.runJs('window.mmPipInstall(${jsonEncode(normalized)});');
      return await waiter.future.timeout(
        const Duration(minutes: 5),
        onTimeout: () {
          _pipInstallWaiters.remove(waiter);
          return PipInstallResult(
            spec: normalized,
            ok: false,
            error: 'Install အချိန်ကုန်သွားပါပြီ (install timed out — '
                'check internet and try again)',
          );
        },
      );
    } catch (error) {
      return PipInstallResult(spec: normalized, ok: false, error: '$error');
    }
  }

  /// Currently installed packages (micropip.list()).
  Future<List<PipPackage>> listPackages() async {
    try {
      await _ensureReady();
      final waiter = Completer<List<PipPackage>>();
      _pipListWaiter = waiter;
      await host.runJs('window.mmPipList();');
      return await waiter.future.timeout(const Duration(minutes: 2),
          onTimeout: () => const []);
    } catch (_) {
      return const [];
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscription.cancel());
    if (isRunning) _finish(-2);
  }
}
