import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:url_launcher/url_launcher.dart';

import '../app.dart';
import '../domain/editor_ops.dart';
import '../domain/extensions.dart';
import '../domain/exercise_check.dart';
import '../models/models.dart';
import '../runtime/framework_preview.dart';
import '../runtime/html_preview.dart';
import '../runtime/js_runner.dart';
import '../runtime/loopback_server.dart';
import '../runtime/python_runner.dart';
import '../runtime/runtime_types.dart';
import '../runtime/sql_runner.dart';
import '../runtime/sql_sample.dart';
import '../runtime/webview_host.dart';
import '../widgets/code_editor.dart';
import '../widgets/common.dart';
import '../widgets/console_view.dart';
import '../widgets/symbol_row.dart';

enum _Result { none, correct, wrong }

class ExerciseScreen extends StatefulWidget {
  final Exercise exercise;

  const ExerciseScreen({super.key, required this.exercise});

  @override
  State<ExerciseScreen> createState() => _ExerciseScreenState();
}

class _ExerciseScreenState extends State<ExerciseScreen> {
  late final CodeEditingController _controller;
  late final CodeEditingController _solutionController;
  final TextEditingController _answerController = TextEditingController();
  final TextEditingController _inputController = TextEditingController();
  final FocusNode _inputFocus = FocusNode();
  String _inputPrompt = '';

  int _attempts = 0;
  int _hintsShown = 0;
  bool _solutionShown = false;
  bool _checking = false;
  bool _running = false;
  bool _waitingInput = false;
  _Result _result = _Result.none;
  String _feedback = '';

  final List<ConsoleLine> _lines = [];
  String _lastStderr = '';
  String? _lastErrorType;
  int? _lastErrorLine;

  final WebViewHostController _jsHost = WebViewHostController();
  final WebViewHostController _pyHost = WebViewHostController();
  final LoopbackAssetServer _server = LoopbackAssetServer();
  JsRunner? _jsRunner;
  PythonRunner? _pyRunner;
  CodeRunner? _activeRunner;
  StreamSubscription<RunEvent>? _runSub;

  final SqlRunner _sqlRunner = SqlRunner();
  String _sampleDbId = 'shop';
  SqlResult? _sqlResult;

  int _previewVersion = 0;
  bool _showPreview = false;
  String? _frameworkDocument;

  bool get _isFramework =>
      ex.language == CodeLanguage.react ||
      ex.language == CodeLanguage.vue ||
      ex.language == CodeLanguage.vite;

  /// Queued prompt()/confirm() answers for the preview dialog
  /// bridge — inline <script> in learner HTML must never show a
  /// native WebView dialog (html_preview.dart).
  List<String> _previewInputs = [];
  bool _previewDialogOpen = false;

  Exercise get ex => widget.exercise;
  bool get _isPredict => ex.type == ExerciseType.predict;
  bool get _isManual =>
      ex.type == ExerciseType.project &&
      ex.expectedOutput.trim().isEmpty &&
      ex.tests.isEmpty &&
      ex.htmlRequired.isEmpty &&
      ex.htmlForbidden.isEmpty;

  @override
  void initState() {
    super.initState();
    _sampleDbId = ex.db ?? 'shop';
    _controller = CodeEditingController(
      text: ex.starterCode,
      language: ex.language.editorLanguage,
      dark: false,
    );
    _solutionController = CodeEditingController(
      text: ex.solutionCode,
      language: ex.language.editorLanguage,
      dark: false,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final dark = Theme.of(context).brightness == Brightness.dark;
    _controller.dark = dark;
    _solutionController.dark = dark;
  }

  @override
  void dispose() {
    _runSub?.cancel();
    _jsRunner?.dispose();
    _pyRunner?.dispose();
    _server.stop();
    _sqlRunner.dispose();
    _controller.dispose();
    _solutionController.dispose();
    _answerController.dispose();
    _inputController.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  /// Editor shortcuts that make sense in an exercise: comment,
  /// duplicate/delete line. Save/find/replace/go-to-line/fold have
  /// no exercise meaning and are ignored.
  void _onEditorCommand(EditorCommand command) {
    if (_isPredict) return;
    final sel = _controller.selection;
    final start = sel.isValid ? sel.start : 0;
    final end = sel.isValid ? sel.end : 0;
    final ({String text, int selStart, int selEnd}) result;
    switch (command) {
      case EditorCommand.comment:
        result = toggleComment(
          _controller.text,
          start,
          end,
          _controller.language,
        );
        break;
      case EditorCommand.duplicateLine:
        result = duplicateLine(_controller.text, start, end);
        break;
      case EditorCommand.deleteLine:
        result = deleteLine(_controller.text, start, end);
        break;
      case EditorCommand.save:
      case EditorCommand.find:
      case EditorCommand.replace:
      case EditorCommand.goToLine:
      case EditorCommand.foldToggle:
      case EditorCommand.commandPalette:
      case EditorCommand.quickOpen:
      case EditorCommand.searchFiles:
      case EditorCommand.formatDocument:
        return;
    }
    _controller.markProgrammaticEdit();
    _controller.value = TextEditingValue(
      text: result.text,
      selection: TextSelection(
        baseOffset: result.selStart,
        extentOffset: result.selEnd,
      ),
    );
  }

  CodeRunner _runnerFor(CodeLanguage language) {
    if (language == CodeLanguage.python) {
      _pyRunner ??= PythonRunner(_pyHost, _server);
      return _pyRunner!;
    }
    _jsRunner ??= JsRunner(_jsHost);
    return _jsRunner!;
  }

  void _addLines(String text, {bool error = false, bool info = false}) {
    if (text.isEmpty) return;
    final parts = text.split('\n');
    if (parts.isNotEmpty && parts.last.isEmpty) parts.removeLast();
    setState(() {
      for (final part in parts) {
        _lines.add(ConsoleLine(part, isError: error, isInfo: info));
      }
      if (_lines.length > 2000) {
        _lines.removeRange(0, _lines.length - 2000);
      }
    });
  }

  /// Preview prompt()/confirm(): in-app dialog, answer queued,
  /// preview re-runs. Never a native WebView dialog.
  Future<void> _onPreviewNeedInput(
    String prompt,
    bool isConfirm,
    String defaultValue,
  ) async {
    if (!mounted || _previewDialogOpen) return;
    _previewDialogOpen = true;
    final s = AppScope.of(context).s;
    final answerController = TextEditingController(text: defaultValue);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(prompt),
            if (!isConfirm) ...[
              const SizedBox(height: 12),
              TextField(
                controller: answerController,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: s.inputHint,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                onSubmitted: (_) => Navigator.of(ctx).pop(true),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    _previewDialogOpen = false;
    final answer = isConfirm
        ? '${ok == true}'
        : (ok == true ? answerController.text : '');
    answerController.dispose();
    if (!mounted) return;
    setState(() {
      _previewInputs = [..._previewInputs, answer];
      _lines.clear();
      _previewVersion++;
    });
  }

  void _resetOutput() {
    _lines.clear();
    _lastStderr = '';
    _lastErrorType = null;
    _lastErrorLine = null;
    _sqlResult = null;
  }

  /// Manual interactive run (not a check): learner can type input.
  Future<void> _runManually() async {
    final state = AppScope.of(context);
    if (ex.language == CodeLanguage.sql) {
      setState(_resetOutput);
      final result = await _sqlRunner.run(
        _controller.text,
        sampleDbId: _sampleDbId,
      );
      if (!mounted) return;
      setState(() {
        _sqlResult = result;
        if (result.error != null && result.error!.isNotEmpty) {
          _lastStderr = result.error!;
        }
      });
      return;
    }
    if (ex.language == CodeLanguage.html) {
      setState(() {
        _showPreview = true;
        _previewVersion++;
        _previewInputs = [];
        _resetOutput();
      });
      return;
    }
    if (_isFramework) {
      setState(() {
        _showPreview = true;
        _previewVersion++;
        _previewInputs = [];
        _resetOutput();
      });
      await _buildFrameworkDocument();
      return;
    }
    if (_running || _checking) return;
    setState(() {
      _running = true;
      _waitingInput = false;
      _resetOutput();
    });
    final runner = _runnerFor(ex.language);
    _activeRunner = runner;
    await _runSub?.cancel();
    _runSub = runner
        .run(
      _controller.text,
      timeout: Duration(seconds: state.timeoutSeconds),
      stdin: const [],
    )
        .listen(
      (event) {
        if (!mounted) return;
        switch (event.kind) {
          case RunEventKind.stdout:
            _addLines(event.text);
            break;
          case RunEventKind.stderr:
            _lastStderr += '${event.text}\n';
            if (event.errorType != null) _lastErrorType = event.errorType;
            if (event.errorLine != null) _lastErrorLine = event.errorLine;
            _addLines(event.text, error: true);
            break;
          case RunEventKind.inputRequest:
            final prompt = event.prompt ?? event.text;
            setState(() {
              _waitingInput = true;
              _inputPrompt = prompt;
            });
            if (prompt.isNotEmpty) _addLines(prompt, info: true);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _inputFocus.requestFocus();
            });
            break;
          case RunEventKind.clear:
            setState(() => _lines.clear());
            break;
          case RunEventKind.info:
            _addLines(event.text, info: true);
            break;
          case RunEventKind.done:
            setState(() {
              _running = false;
              _waitingInput = false;
            });
            break;
        }
      },
      onError: (Object e) {
        if (!mounted) return;
        _addLines('$e', error: true);
        setState(() {
          _running = false;
          _waitingInput = false;
        });
      },
      onDone: () {
        if (!mounted) return;
        setState(() {
          _running = false;
          _waitingInput = false;
        });
      },
    );
  }

  /// React/Vue exercise preview from bundled offline assets.
  Future<void> _buildFrameworkDocument() async {
    try {
      final code = _controller.text;
      final String document;
      if (ex.language == CodeLanguage.vue) {
        document = buildVueDocument(
          code: code,
          vueJs: await rootBundle
              .loadString('assets/framework/vue.global.prod.js'),
          dialogInputs: _previewInputs,
        );
      } else {
        document = buildReactDocument(
          code: code,
          reactJs: await rootBundle
              .loadString('assets/framework/react.production.min.js'),
          reactDomJs: await rootBundle
              .loadString('assets/framework/react-dom.production.min.js'),
          dialogInputs: _previewInputs,
        );
      }
      if (mounted) setState(() => _frameworkDocument = document);
    } catch (e) {
      if (mounted) _addLines('Preview error: $e', error: true);
    }
  }

  Future<void> _check() async {
    final state = AppScope.of(context);
    final s = state.s;
    if (_checking || _running) return;

    if (_isManual) {
      await state.recordAttempt(ex, true);
      if (!mounted) return;
      setState(() {
        _attempts++;
        _result = _Result.correct;
        _feedback = s.wellDone;
      });
      return;
    }

    setState(() {
      _checking = true;
      _result = _Result.none;
      _feedback = '';
      _resetOutput();
    });

    bool ok = false;
    String feedback = '';

    try {
      if (_isPredict) {
        // Includes SQL predict: typed answer vs expected table text.
        ok = checkPredict(_answerController.text, ex.expectedOutput);
        if (!ok) {
          feedback = '${s.expectedOutput}:\n${ex.expectedOutput}';
        }
      } else if (ex.language == CodeLanguage.html || _isFramework) {
        ok = checkHtml(
          _controller.text,
          ex.htmlRequired,
          ex.htmlForbidden,
        );
        if (!ok) {
          // Same normalisation as checkHtml, to name what is missing.
          String normalize(String value) => value
              .toLowerCase()
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
          final normalizedCode = normalize(_controller.text);
          final missing = ex.htmlRequired
              .where((f) =>
                  f.trim().isNotEmpty &&
                  !normalizedCode.contains(normalize(f)))
              .toList();
          final forbiddenFound = ex.htmlForbidden
              .where((f) =>
                  f.trim().isNotEmpty &&
                  normalizedCode.contains(normalize(f)))
              .toList();
          final parts = <String>[];
          if (missing.isNotEmpty) {
            parts.add(
              '${s.tr('လိုနေသေးတာ', 'Still missing')}:\n'
              '${missing.map((f) => '• $f').join('\n')}',
            );
          }
          if (forbiddenFound.isNotEmpty) {
            parts.add(
              '${s.tr('မသုံးရတာ ပါနေတယ်', 'These should not be used')}:\n'
              '${forbiddenFound.map((f) => '• $f').join('\n')}',
            );
          }
          feedback = parts.join('\n\n');
        }
        // Show the preview alongside the verdict.
        _showPreview = true;
        _previewVersion++;
        _previewInputs = [];
        if (_isFramework) await _buildFrameworkDocument();
      } else if (ex.language == CodeLanguage.sql) {
        final SqlResult result;
        if (ex.verifySql != null && ex.verifySql!.trim().isNotEmpty) {
          // INSERT/UPDATE/DELETE exercise: run the learner statement on
          // fresh sample data, then compare the verification query result.
          result = await _sqlRunner.runWithVerify(
            _controller.text,
            ex.verifySql!,
            sampleDbId: _sampleDbId,
          );
        } else {
          // Fresh sample data for every check, so earlier experiments
          // (UPDATE/DELETE) cannot change the expected result.
          await _sqlRunner.reset(_sampleDbId);
          result = await _sqlRunner.run(
            _controller.text,
            sampleDbId: _sampleDbId,
          );
        }
        if (!mounted) return;
        setState(() => _sqlResult = result);
        if (result.error != null && result.error!.isNotEmpty) {
          _lastStderr = result.error!;
          ok = false;
        } else {
          final actual = serializeSqlResult(result.columns, result.rows);
          final expected = ex.tests.isNotEmpty
              ? ex.tests.first.expectedOutput
              : ex.expectedOutput;
          ok = outputMatches(actual, expected);
          if (!ok) {
            feedback =
                '${s.yourOutput}:\n$actual\n\n${s.expectedOutput}:\n$expected';
          }
        }
      } else {
        final runner = _runnerFor(ex.language);
        final timeout = Duration(seconds: state.timeoutSeconds);
        if (ex.tests.isNotEmpty) {
          ok = true;
          for (final test in ex.tests) {
            final program =
                buildTestProgram(ex.language, _controller.text, test);
            final outcome = await collectRun(
              runner,
              program,
              timeout: timeout,
              stdin: test.stdin,
            );
            if (!mounted) return;
            if (outcome.stdout.isNotEmpty) _addLines(outcome.stdout);
            if (outcome.stderr.isNotEmpty) {
              _lastStderr += '${outcome.stderr}\n';
              _addLines(outcome.stderr, error: true);
            }
            final passed = !outcome.timedOut &&
                outcome.stderr.trim().isEmpty &&
                outputMatches(outcome.stdout, test.expectedOutput);
            if (!passed) {
              ok = false;
              feedback = outcome.timedOut
                  ? s.timedOut
                  : '${s.testFailed}: ${test.name}\n'
                      '${s.yourOutput}:\n${outcome.stdout}\n'
                      '${s.expectedOutput}:\n${test.expectedOutput}';
              break;
            }
          }
          if (ok) feedback = s.allTestsPassed;
        } else {
          final outcome = await collectRun(
            runner,
            _controller.text,
            timeout: timeout,
            stdin: ex.stdin,
          );
          if (!mounted) return;
          if (outcome.stdout.isNotEmpty) _addLines(outcome.stdout);
          if (outcome.stderr.isNotEmpty) {
            _lastStderr = outcome.stderr;
            _addLines(outcome.stderr, error: true);
          }
          ok = !outcome.timedOut &&
              outputMatches(outcome.stdout, ex.expectedOutput);
          if (!ok) {
            feedback = outcome.timedOut
                ? s.timedOut
                : '${s.yourOutput}:\n${outcome.stdout}\n\n'
                    '${s.expectedOutput}:\n${ex.expectedOutput}';
          }
        }
      }
    } catch (e) {
      ok = false;
      feedback = '$e';
    }

    await state.recordAttempt(ex, ok);
    if (!mounted) return;
    setState(() {
      _checking = false;
      _attempts++;
      _result = ok ? _Result.correct : _Result.wrong;
      _feedback = ok
          ? (feedback.isEmpty ? s.wellDone : '${s.wellDone}\n$feedback')
          : feedback;
      if (!ok && _attempts >= 3) _solutionShown = true;
    });
  }

  Future<void> _openLesson() async {
    final s = AppScope.of(context).s;
    final url = ex.lessonUrl.isNotEmpty
        ? ex.lessonUrl
        : atuthinUrlFor(ex.language);
    if (url.isEmpty) {
      // No verified AtuThin course for this language (e.g. Vue).
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(s.tr(
          'ဒီ language အတွက် AtuThin သင်ခန်းစာ မရှိသေးပါ',
          'No AtuThin course for this language yet',
        )),
      ));
      return;
    }
    final ok = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(s.lessonLinkFailed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final scheme = Theme.of(context).colorScheme;
    final next = state.nextExercise(ex);
    final busy = _checking || _running;

    return Scaffold(
      appBar: AppBar(
        title: Text(ex.title(state.myanmar)),
        actions: [
          IconButton(
            icon: const Icon(Icons.menu_book_outlined),
            tooltip: s.lessonLink,
            onPressed: _openLesson,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          WebViewHost(controller: _jsHost, visible: false),
          WebViewHost(controller: _pyHost, visible: false),
          Row(
            children: [
              Chip(label: Text(ex.language.label)),
              const SizedBox(width: 8),
              DifficultyDots(difficulty: ex.difficulty),
              const Spacer(),
              Text('${s.attemptsLeft}: $_attempts'),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            ex.prompt(state.myanmar),
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          if (_isManual) ...[
            const SizedBox(height: 8),
            Text(
              s.selfCheckNote,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            height: 260,
            child: CodeEditor(
              controller: _controller,
              fontSize: state.editorSettings.fontSize,
              settings: state.effectiveSettings,
              enableSnippets: snippetsEnabled(
                  state.disabledExtensions, ex.language.editorLanguage),
              enableHighlight: languageSupportEnabled(
                  state.disabledExtensions, ex.language.editorLanguage),
              onCommand: _onEditorCommand,
              readOnly: _isPredict,
            ),
          ),
          if (!_isPredict)
            SymbolRow(
              controller: _controller,
              tabSize: state.editorSettings.tabSize,
            ),
          if (_isPredict) ...[
            const SizedBox(height: 12),
            Text(s.predictHint),
            const SizedBox(height: 8),
            TextField(
              controller: _answerController,
              minLines: 1,
              maxLines: 6,
              style: const TextStyle(fontFamily: 'monospace'),
              decoration: InputDecoration(
                hintText: s.answerHint,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
          if (ex.language == CodeLanguage.sql && !_isPredict) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Text('${s.sampleDb}: '),
                const SizedBox(width: 8),
                for (final entry in kSampleDatabases.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(
                        state.myanmar
                            ? entry.value.labelMm
                            : entry.value.labelEn,
                      ),
                      selected: _sampleDbId == entry.key,
                      onSelected: busy
                          ? null
                          : (_) => setState(() => _sampleDbId = entry.key),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if ((ex.language == CodeLanguage.html || _isFramework) && !_isPredict)
                OutlinedButton.icon(
                  onPressed: busy ? null : _runManually,
                  icon: const Icon(Icons.visibility_outlined),
                  label: Text(s.preview),
                )
              else if (!_isPredict && !_isManual)
                OutlinedButton.icon(
                  onPressed: busy ? null : _runManually,
                  icon: const Icon(Icons.play_arrow),
                  label: Text(s.run),
                ),
              if (_running)
                OutlinedButton.icon(
                  onPressed: () async {
                    await _activeRunner?.stop();
                    if (mounted) {
                      setState(() {
                        _running = false;
                        _waitingInput = false;
                      });
                    }
                  },
                  icon: const Icon(Icons.stop),
                  label: Text(s.stop),
                ),
              FilledButton.icon(
                onPressed: busy ? null : _check,
                icon: Icon(
                  _isManual ? Icons.check_circle_outline : Icons.fact_check_outlined,
                ),
                label: Text(_isManual ? s.markDone : s.check),
              ),
              if (ex.hintsMm.isNotEmpty &&
                  _hintsShown < ex.hintsMm.length)
                TextButton.icon(
                  onPressed: () => setState(() => _hintsShown++),
                  icon: const Icon(Icons.lightbulb_outline),
                  label: Text(
                    '${s.showHint} (${_hintsShown + 1}/${ex.hintsMm.length})',
                  ),
                ),
              if (_attempts >= 1 && !_solutionShown)
                TextButton.icon(
                  onPressed: () => setState(() => _solutionShown = true),
                  icon: const Icon(Icons.visibility_outlined),
                  label: Text(s.showSolution),
                ),
            ],
          ),
          if (_waitingInput)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Material(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _inputPrompt.isNotEmpty
                            ? _inputPrompt
                            : s.waitingInput,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _inputController,
                              focusNode: _inputFocus,
                              autofocus: true,
                              textInputAction: TextInputAction.send,
                              decoration: InputDecoration(
                                hintText: s.inputHint,
                                border: const OutlineInputBorder(),
                                isDense: true,
                                filled: true,
                              ),
                              onSubmitted: (_) => _sendInput(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.icon(
                            onPressed: _sendInput,
                            icon: const Icon(Icons.send),
                            label: Text(s.tr('ပို့မယ်', 'Send')),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_checking)
            const Padding(
              padding: EdgeInsets.only(top: 16),
              child: LinearProgressIndicator(),
            ),
          for (var i = 0; i < _hintsShown && i < ex.hintsMm.length; i++)
            Card(
              margin: const EdgeInsets.only(top: 12),
              child: ListTile(
                leading: const Icon(Icons.lightbulb_outline),
                title: Text('${s.hint} ${i + 1}'),
                subtitle: Text(ex.hintsMm[i]),
              ),
            ),
          if (_result != _Result.none)
            Card(
              color: _result == _Result.correct
                  ? scheme.primaryContainer
                  : scheme.errorContainer,
              margin: const EdgeInsets.only(top: 16),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          _result == _Result.correct
                              ? Icons.check_circle_outline
                              : Icons.cancel_outlined,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _result == _Result.correct ? s.correct : s.wrong,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                    if (_feedback.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      SelectableText(_feedback),
                    ],
                    if (_result == _Result.correct && next != null) ...[
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: () {
                          Navigator.of(context).pushReplacement(
                            MaterialPageRoute(
                              builder: (_) =>
                                  ExerciseScreen(exercise: next),
                            ),
                          );
                        },
                        icon: const Icon(Icons.arrow_forward),
                        label: Text(s.next),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          if (_isFramework && _showPreview) ...[
            const SizedBox(height: 16),
            SizedBox(
              height: 320,
              child: _frameworkDocument == null
                  ? const Center(child: CircularProgressIndicator())
                  : FrameworkPreview(
                      key: ValueKey(_previewVersion),
                      document: _frameworkDocument!,
                      onConsole: (level, message) {
                        if (!mounted) return;
                        _addLines(
                          message,
                          error: level.toLowerCase().contains('error'),
                        );
                      },
                      onAlert: (message) {
                        if (!mounted) return;
                        _addLines('alert: $message', info: true);
                      },
                      onNeedInput: _onPreviewNeedInput,
                    ),
            ),
          ],
          if (ex.language == CodeLanguage.html && _showPreview) ...[
            const SizedBox(height: 16),
            SizedBox(
              height: 320,
              child: HtmlPreview(
                key: ValueKey(_previewVersion),
                html: _controller.text,
                css: '',
                js: '',
                dialogInputs: _previewInputs,
                onConsole: (level, message) {
                  if (!mounted) return;
                  _addLines(
                    message,
                    error: level.toLowerCase().contains('error'),
                  );
                },
                onAlert: (message) {
                  if (!mounted) return;
                  _addLines('alert: $message', info: true);
                },
                onNeedInput: _onPreviewNeedInput,
              ),
            ),
          ],
          if (_lines.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(s.output,
                style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            SizedBox(
              height: 180,
              child: ConsoleView(
                lines: _lines,
                fontSize: state.fontSize - 1,
              ),
            ),
          ],
          if (ex.language == CodeLanguage.sql && _sqlResult != null)
            _buildSqlResult(context),
          ErrorExplainCard(
            language: ex.language,
            stderr: _lastStderr,
            s: s,
            errorType: _lastErrorType,
            errorLine: _lastErrorLine,
          ),
          if (_solutionShown) ...[
            const SizedBox(height: 20),
            Text(
              s.solution,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 220,
              child: CodeEditor(
                controller: _solutionController,
                fontSize: state.editorSettings.fontSize,
                settings: state.effectiveSettings,
                enableHighlight: languageSupportEnabled(
                    state.disabledExtensions,
                    ex.language.editorLanguage),
                readOnly: true,
              ),
            ),
          ],
          const SizedBox(height: 20),
          OutlinedButton.icon(
            onPressed: _openLesson,
            icon: const Icon(Icons.menu_book_outlined),
            label: Text(s.lessonLink),
          ),
        ],
      ),
    );
  }

  void _sendInput() {
    final text = _inputController.text;
    _inputController.clear();
    _addLines('> $text', info: true);
    setState(() => _waitingInput = false);
    _activeRunner?.sendInput(text);
  }

  Widget _buildSqlResult(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final result = _sqlResult!;
    if (result.error != null && result.error!.isNotEmpty) {
      return const SizedBox.shrink();
    }
    if (!result.isSelect || result.rows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: ConsoleView(
          lines: [
            ConsoleLine.info(
              result.isSelect
                  ? s.noRows
                  : (result.message.isNotEmpty ? result.message : '${s.rowsAffected}: ${result.rows.length}'),
            ),
          ],
          fontSize: state.fontSize - 1,
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columns: [
            for (final col in result.columns) DataColumn(label: Text(col)),
          ],
          rows: [
            for (final row in result.rows)
              DataRow(
                cells: [
                  for (final cell in row)
                    DataCell(Text(cell?.toString() ?? 'NULL')),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
