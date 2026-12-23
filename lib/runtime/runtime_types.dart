/// Shared types for the Mm Code code runners (JavaScript and Python).
///
/// A runner executes one program at a time and reports everything that
/// happens as a stream of [RunEvent]s. The UI (console pane) and the
/// exercise auto-checker both consume the same stream; the checker usually
/// wants the collected result instead, which is what [collectRun] provides.
///
/// Exit-code conventions used by every runner in this folder:
///  * `0`  — program finished normally.
///  * `1`  — program raised an error (or produced too much output).
///  * `-1` — timeout, or the runner itself could not start (for example a
///           missing Pyodide asset). [RunOutcome.timedOut] is true only for
///           a real timeout; see [collectRun].
///  * `-2` — the user pressed Stop.
library;

/// The kind of a [RunEvent].
enum RunEventKind {
  /// Normal program output (console.log / print).
  stdout,

  /// Error output (console.error / traceback / runner error message).
  stderr,

  /// The program asked for input. [RunEvent.prompt] carries the prompt
  /// text (may be empty). Answer with [CodeRunner.sendInput].
  inputRequest,

  /// The program finished. [RunEvent.exitCode] is set.
  done,

  /// The console should be cleared. Runners emit this before re-running a
  /// program after an input answer (see the re-run semantics documented in
  /// js_runner.dart / python_runner.dart), so the user only sees the final
  /// run's output.
  clear,

  /// Informational runner message (for example "loading Python…").
  /// Not part of the program's own output.
  info,
}

/// One event from a running program.
class RunEvent {
  final RunEventKind kind;

  /// Output text for stdout/stderr/info events; empty otherwise.
  final String text;

  /// Set only for [RunEventKind.done].
  final int? exitCode;

  /// Set only for [RunEventKind.inputRequest] (may be an empty string).
  final String? prompt;

  /// Structured error type for a stderr event that carries a program
  /// error, e.g. `NameError` (Python) — the Burmese error-explanation
  /// mapping keys off this. Null for plain output.
  final String? errorType;

  /// 1-based source line of the error, when known.
  final int? errorLine;

  const RunEvent(
    this.kind,
    this.text, {
    this.exitCode,
    this.prompt,
    this.errorType,
    this.errorLine,
  });

  @override
  String toString() =>
      'RunEvent($kind, ${text.length} chars, exitCode: $exitCode, '
      'prompt: $prompt, errorType: $errorType, errorLine: $errorLine)';
}

/// A code runner for one language.
///
/// Implementations run user code inside a hidden WebView worker
/// (see webview_host.dart and runner_pages.dart). For JavaScript that is
/// a deliberate deviation from the spike's QuickJS recommendation:
/// vendoring QuickJS C sources per platform could not be verified in the
/// build VM, while the WebView engine (Chromium on Android, WKWebView on
/// macOS, WebView2 on Windows) is already on the device and also runs
/// Pyodide. QuickJS FFI (real interrupt handler, memory limits) stays a
/// later optimization. The trade-off now: JavaScript runs in a Worker,
/// so there is no DOM and no Node API in JS exercises, and prompt()
/// input uses the collect-and-re-run fallback. Python (Pyodide 314.0.8,
/// CPython 3.14.2) gets true interactive input() when the WebView grants
/// SharedArrayBuffer under cross-origin isolation, and the same re-run
/// fallback otherwise \u2014 whether Android WebView grants SAB here is a
/// phone-gate item, not yet verified on a device.
abstract class CodeRunner {
  /// Runs [code] and streams its events.
  ///
  /// [timeout] bounds one execution attempt; while the program is waiting
  /// for input the clock is paused, so a learner can think before typing.
  /// [stdin] pre-supplies input lines, consumed in order before the runner
  /// asks the user (used by the exercise checker).
  ///
  /// Only one program may run at a time; calling [run] while [isRunning]
  /// returns a stream that immediately fails with a stderr event and
  /// `done` exit code -1.
  Stream<RunEvent> run(
    String code, {
    required Duration timeout,
    List<String> stdin = const [],
  });

  /// Answers the pending [RunEventKind.inputRequest] with one line.
  /// Ignored when the program is not waiting for input.
  void sendInput(String line);

  /// Stops the current program (done event with exit code -2).
  /// No-op when nothing is running.
  Future<void> stop();

  /// Whether a program is currently running (including waiting for input).
  bool get isRunning;

  /// Releases subscriptions. The runner must not be used afterwards.
  void dispose();
}

/// The collected result of one finished run, for the exercise checker.
class RunOutcome {
  final String stdout;
  final String stderr;
  final int exitCode;

  /// True when the run ended because of the timeout (exit code -1 with a
  /// timeout message), as opposed to a runner start failure.
  final bool timedOut;

  const RunOutcome({
    required this.stdout,
    required this.stderr,
    required this.exitCode,
    required this.timedOut,
  });

  @override
  String toString() =>
      'RunOutcome(exitCode: $exitCode, timedOut: $timedOut, '
      'stdout: ${stdout.length} chars, stderr: ${stderr.length} chars)';
}

/// Marker text runners put in the stderr event when a run times out.
/// [collectRun] uses it to tell a timeout apart from other -1 failures.
const String kTimeoutMarker = 'MmCodeTimeout';

/// Runs [code] on [runner] and collects the whole outcome.
///
/// Input requests are answered from the [stdin] queue in order; when the
/// queue is empty the answer is the empty string, so a checker run never
/// blocks waiting for a human. A [RunEventKind.clear] event resets the
/// collected stdout (the program is being re-run after an input answer,
/// and only the final attempt's output counts). The future completes on
/// the [RunEventKind.done] event; if the stream closes without one, the
/// outcome has exit code -1.
Future<RunOutcome> collectRun(
  CodeRunner runner,
  String code, {
  required Duration timeout,
  List<String> stdin = const [],
}) async {
  final queue = List<String>.of(stdin);
  var stdout = StringBuffer();
  final stderr = StringBuffer();
  var exitCode = -1;
  var sawTimeout = false;
  var sawDone = false;

  await for (final event in runner.run(code, timeout: timeout, stdin: stdin)) {
    switch (event.kind) {
      case RunEventKind.stdout:
        stdout.write(event.text);
      case RunEventKind.stderr:
        stderr.write(event.text);
        if (event.text.contains(kTimeoutMarker)) sawTimeout = true;
      case RunEventKind.inputRequest:
        runner.sendInput(queue.isNotEmpty ? queue.removeAt(0) : '');
      case RunEventKind.clear:
        stdout = StringBuffer();
      case RunEventKind.info:
        break;
      case RunEventKind.done:
        exitCode = event.exitCode ?? 0;
        sawDone = true;
    }
    if (sawDone) break;
  }

  return RunOutcome(
    stdout: stdout.toString(),
    stderr: stderr.toString(),
    exitCode: exitCode,
    timedOut: sawTimeout && exitCode == -1,
  );
}

/// Maximum characters of stdout+stderr a runner forwards for one attempt
/// (200 KB). Beyond this the runner truncates, stops the program and
/// reports an error, so `while True: print(...)` cannot flood the UI or
/// memory. The spike measured 20,000 print lines arriving as 20,000
/// chunks; runners also coalesce chunks before emitting.
const int kMaxOutputChars = 200 * 1024;

/// Maximum lines of stdout+stderr forwarded for one attempt.
const int kMaxOutputLines = 2000;
