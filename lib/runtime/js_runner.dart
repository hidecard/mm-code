/// JavaScript runner: user code in a Blob Worker inside the hidden
/// WebView (see kJsRunnerHtml in runner_pages.dart).
///
/// Input semantics: prompt()/input() consume the pre-supplied queue;
/// when it runs dry the worker reports needInput, Dart asks the user,
/// then re-runs the whole program from the top with the answer appended
/// (a [RunEventKind.clear] event first). Side effects repeat between
/// attempts — random/clock output may change. There is no DOM and no
/// Node API in the worker. Stop/timeout terminate the worker, which is
/// a real, immediate stop; the next run creates a fresh worker.
///
/// Deviation from the spike: QuickJS FFI was recommended for JS, but
/// vendoring it per platform was unverifiable in the build VM, so V1
/// uses the WebView engine. QuickJS remains a later optimization.
library;

import 'dart:async';
import 'dart:convert';

import 'runner_pages.dart';
import 'runtime_types.dart';
import 'webview_host.dart';

class JsRunner implements CodeRunner {
  JsRunner(this.host) {
    _subscription = host.messages.listen(_onMessage);
  }

  final WebViewHostController host;

  late final StreamSubscription<String> _subscription;
  bool _pageLoaded = false;
  bool _disposed = false;

  StreamController<RunEvent>? _controller;
  String _code = '';
  Duration _timeout = const Duration(seconds: 5);
  List<String> _inputs = [];
  bool _waitingInput = false;
  Timer? _timer;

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
  }) {
    if (isRunning) {
      return Stream.fromIterable(const [
        RunEvent(RunEventKind.stderr,
            'Program တစ်ခု run နေဆဲဖြစ်ပါသည် (A program is already running)\n'),
        RunEvent(RunEventKind.done, '', exitCode: -1),
      ]);
    }
    _code = code;
    _timeout = timeout;
    _inputs = List<String>.of(stdin);
    _waitingInput = false;
    final controller = StreamController<RunEvent>();
    _controller = controller;
    unawaited(_start());
    return controller.stream;
  }

  Future<void> _start() async {
    try {
      if (!_pageLoaded) {
        await host.loadHtml(kJsRunnerHtml);
        _pageLoaded = true;
      }
      await _attempt();
    } catch (error) {
      _emit(RunEvent(RunEventKind.stderr,
          'JavaScript ကို စတင်၍ မရပါ (Could not start JavaScript): $error\n'));
      _finish(-1);
    }
  }

  Future<void> _attempt() async {
    _outputChars = 0;
    _outputLines = 0;
    _armTimer();
    await host.runJs(
      'window.mmRun(${jsonEncode(_code)}, ${jsonEncode(_inputs)});',
    );
  }

  void _armTimer() {
    _timer?.cancel();
    // The clock pauses while waiting for input (timer cancelled on
    // needInput, re-armed for the re-run attempt).
    _timer = Timer(_timeout, () {
      unawaited(host.runJs('if (window.mmTerminate) window.mmTerminate();'));
      _flushStdout();
      _emit(RunEvent(
        RunEventKind.stderr,
        'အချိန်ကုန်သွားပါပြီ — program ကို ရပ်လိုက်ပါသည် '
        '(Timeout: program stopped after ${_timeout.inSeconds}s) '
        '[$kTimeoutMarker]\n',
      ));
      _finish(-1);
    });
  }

  void _onMessage(String raw) {
    if (!isRunning || _disposed) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return;
    }
    if (decoded is! Map) return;
    final type = decoded['type'];
    switch (type) {
      case 'stdout':
        _onOutput(RunEventKind.stdout, '${decoded['text'] ?? ''}');
      case 'stderr':
        _flushStdout();
        _onOutput(RunEventKind.stderr, '${decoded['text'] ?? ''}');
      case 'info':
        _flushStdout();
        _emit(RunEvent(RunEventKind.info, '${decoded['text'] ?? ''}'));
      case 'needInput':
        _flushStdout();
        _timer?.cancel();
        _waitingInput = true;
        _emit(RunEvent(RunEventKind.inputRequest, '',
            prompt: '${decoded['prompt'] ?? ''}'));
      case 'done':
        _flushStdout();
        _finish((decoded['exitCode'] as num?)?.toInt() ?? 0);
    }
  }

  void _onOutput(RunEventKind kind, String text) {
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
          _emit(RunEvent(kind, keep));
        }
      }
      unawaited(host.runJs('if (window.mmTerminate) window.mmTerminate();'));
      _emit(const RunEvent(
        RunEventKind.stderr,
        '\nOutput များလွန်းသဖြင့် ရပ်လိုက်ပါသည် '
        '(Output limit reached: 2000 lines / 200 KB — program stopped)\n',
      ));
      _finish(1);
      return;
    }
    if (kind == RunEventKind.stdout) {
      // Coalesce the per-line chunk flood into ~60 fps batches.
      _pendingStdout.write(text);
      _flushTimer ??= Timer(const Duration(milliseconds: 16), _flushStdout);
    } else {
      _emit(RunEvent(kind, text));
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
    _inputs = [..._inputs, line];
    _emit(const RunEvent(RunEventKind.clear, ''));
    unawaited(_attempt().catchError((Object error) {
      _emit(RunEvent(RunEventKind.stderr, 'Run error: $error\n'));
      _finish(-1);
    }));
  }

  @override
  Future<void> stop() async {
    if (!isRunning) return;
    unawaited(host.runJs('if (window.mmTerminate) window.mmTerminate();'));
    _flushStdout();
    _emit(const RunEvent(
        RunEventKind.info, 'ရပ်လိုက်ပါပြီ (Stopped)\n'));
    _finish(-2);
  }

  void _emit(RunEvent event) {
    final controller = _controller;
    if (controller != null && !controller.isClosed) controller.add(event);
  }

  void _finish(int exitCode) {
    _timer?.cancel();
    _timer = null;
    _flushTimer?.cancel();
    _flushTimer = null;
    _pendingStdout.clear();
    _waitingInput = false;
    final controller = _controller;
    _controller = null;
    if (controller != null && !controller.isClosed) {
      controller.add(RunEvent(RunEventKind.done, '', exitCode: exitCode));
      unawaited(controller.close());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscription.cancel());
    if (isRunning) _finish(-2);
  }
}
