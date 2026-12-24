import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../app.dart';
import '../domain/zip_writer.dart';
import '../models/models.dart';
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

const String kPythonStarter = '''# မင်္ဂလာပါ။ ဒီမှာ Python code ရေးပြီး Run နှိပ်ပါ။
name = input("သင့်နာမည်: ")
print("မင်္ဂလာပါ", name)

price = 3500
qty = 3
print("စုစုပေါင်း:", price * qty, "ကျပ်")
''';

const String kJsStarter = r'''// မင်္ဂလာပါ။ ဒီမှာ JavaScript code ရေးပြီး Run နှိပ်ပါ။
const name = prompt("သင့်နာမည်:");
console.log("မင်္ဂလာပါ " + name);

const price = 3500;
const qty = 3;
console.log("စုစုပေါင်း: " + price * qty + " ကျပ်");
''';

const String kSqlStarter = '''-- ဆိုင် sample database မှာ query ရေးပြီး Run နှိပ်ပါ။
SELECT name_my, price_mmk, stock
FROM products
ORDER BY price_mmk DESC
LIMIT 5;
''';

const Map<String, String> kHtmlStarter = {
  'index.html': '''<!DOCTYPE html>
<html lang="my">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>ကျွန်တော့် စာမျက်နှာ</title>
</head>
<body>
  <h1>မင်္ဂလာပါ</h1>
  <p>HTML, CSS, JavaScript ကို ပြင်ပြီး Preview ကြည့်ပါ။</p>
  <button id="btn">နှိပ်ကြည့်ပါ</button>
</body>
</html>
''',
  'style.css': '''body {
  font-family: sans-serif;
  padding: 24px;
}

h1 {
  color: #00796b;
}

button {
  background: #00796b;
  color: white;
  border: none;
  border-radius: 8px;
  padding: 10px 20px;
}
''',
  'script.js': '''document.getElementById("btn").addEventListener("click", function () {
  console.log("ခလုတ် နှိပ်လိုက်ပါတယ်");
});
''',
};

Map<String, String> starterFiles(CodeLanguage language) {
  switch (language) {
    case CodeLanguage.python:
      return {'main.py': kPythonStarter};
    case CodeLanguage.javascript:
      return {'main.js': kJsStarter};
    case CodeLanguage.sql:
      return {'query.sql': kSqlStarter};
    case CodeLanguage.html:
      return Map<String, String>.from(kHtmlStarter);
  }
}

/// Free editor + run for the four languages. Also used to open a saved
/// project (pass [project]); saving then updates that project.
class PlaygroundScreen extends StatefulWidget {
  final Project? project;
  final CodeLanguage initialLanguage;

  const PlaygroundScreen({
    super.key,
    this.project,
    this.initialLanguage = CodeLanguage.python,
  });

  @override
  State<PlaygroundScreen> createState() => _PlaygroundScreenState();
}

class _PlaygroundScreenState extends State<PlaygroundScreen> {
  late CodeLanguage _language;
  int? _projectId;
  String? _projectName;

  late final CodeEditingController _pyController;
  late final CodeEditingController _jsController;
  late final CodeEditingController _sqlController;
  late final Map<String, CodeEditingController> _htmlControllers;
  String _htmlFile = 'index.html';
  int _previewVersion = 0;
  bool _showPreview = false;

  final List<ConsoleLine> _lines = [];
  String _lastStderr = '';
  String? _lastErrorType;
  int? _lastErrorLine;
  bool _running = false;
  bool _waitingInput = false;

  /// Output/console stays hidden until Run is pressed (Smith,
  /// 2026-12-24: "Code တွေကို run ကိုနှိပ်မှ မြင်ရချင်တာပါ").
  bool _hasRun = false;
  String _inputPrompt = '';
  final TextEditingController _inputController = TextEditingController();
  final FocusNode _inputFocus = FocusNode();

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
  bool _sqlRunning = false;

  @override
  void initState() {
    super.initState();
    final project = widget.project;
    _language = project?.language ?? widget.initialLanguage;
    _projectId = project?.id;
    _projectName = project?.name;

    String fileOr(String name, String fallback) {
      if (project != null &&
          project.language == _language &&
          project.files.containsKey(name)) {
        return project.files[name]!;
      }
      return fallback;
    }

    _pyController = CodeEditingController(
      text: fileOr('main.py', kPythonStarter),
      language: CodeLanguage.python,
      dark: false,
    );
    _jsController = CodeEditingController(
      text: fileOr('main.js', kJsStarter),
      language: CodeLanguage.javascript,
      dark: false,
    );
    _sqlController = CodeEditingController(
      text: fileOr('query.sql', kSqlStarter),
      language: CodeLanguage.sql,
      dark: false,
    );
    _htmlControllers = {
      'index.html': CodeEditingController(
        text: fileOr('index.html', kHtmlStarter['index.html']!),
        language: CodeLanguage.html,
        dark: false,
      ),
      'style.css': CodeEditingController(
        text: fileOr('style.css', kHtmlStarter['style.css']!),
        language: CodeLanguage.html,
        dark: false,
      ),
      'script.js': CodeEditingController(
        text: fileOr('script.js', kHtmlStarter['script.js']!),
        language: CodeLanguage.javascript,
        dark: false,
      ),
    };
    // A project in one language still gets starters in the others, but its
    // own files may use different names: fall back to its main code.
    if (project != null && project.files.isNotEmpty) {
      final main = project.mainCode;
      switch (project.language) {
        case CodeLanguage.python:
          if (!project.files.containsKey('main.py')) {
            _pyController.text = main;
          }
          break;
        case CodeLanguage.javascript:
          if (!project.files.containsKey('main.js')) {
            _jsController.text = main;
          }
          break;
        case CodeLanguage.sql:
          if (!project.files.containsKey('query.sql')) {
            _sqlController.text = main;
          }
          break;
        case CodeLanguage.html:
          break;
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final dark = Theme.of(context).brightness == Brightness.dark;
    _pyController.dark = dark;
    _jsController.dark = dark;
    _sqlController.dark = dark;
    for (final c in _htmlControllers.values) {
      c.dark = dark;
    }
  }

  @override
  void dispose() {
    _runSub?.cancel();
    _jsRunner?.dispose();
    _pyRunner?.dispose();
    _server.stop();
    _sqlRunner.dispose();
    _pyController.dispose();
    _jsController.dispose();
    _sqlController.dispose();
    for (final c in _htmlControllers.values) {
      c.dispose();
    }
    _inputController.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  CodeEditingController get _controller {
    switch (_language) {
      case CodeLanguage.python:
        return _pyController;
      case CodeLanguage.javascript:
        return _jsController;
      case CodeLanguage.sql:
        return _sqlController;
      case CodeLanguage.html:
        return _htmlControllers[_htmlFile]!;
    }
  }

  Map<String, String> get _currentFiles {
    switch (_language) {
      case CodeLanguage.python:
        return {'main.py': _pyController.text};
      case CodeLanguage.javascript:
        return {'main.js': _jsController.text};
      case CodeLanguage.sql:
        return {'query.sql': _sqlController.text};
      case CodeLanguage.html:
        return {
          for (final e in _htmlControllers.entries) e.key: e.value.text,
        };
    }
  }

  void _addLines(String text, {bool error = false, bool info = false}) {
    if (text.isEmpty) return;
    final parts = text.split('\n');
    // Drop a single trailing empty piece from a final newline.
    if (parts.isNotEmpty && parts.last.isEmpty) parts.removeLast();
    setState(() {
      for (final part in parts) {
        _lines.add(ConsoleLine(part, isError: error, isInfo: info));
      }
      // Keep the console bounded on output floods.
      if (_lines.length > 2000) {
        _lines.removeRange(0, _lines.length - 2000);
      }
    });
  }

  Future<void> _run() async {
    final state = AppScope.of(context);
    if (_language == CodeLanguage.sql) {
      await _runSql();
      return;
    }
    if (_language == CodeLanguage.html) {
      setState(() {
        _hasRun = true;
        _showPreview = true;
        _previewVersion++;
        _lines.clear();
        _lastStderr = '';
      });
      return;
    }
    if (_running) return;
    final code = _controller.text;
    FocusScope.of(context).unfocus();
    setState(() {
      _hasRun = true;
      _running = true;
      _waitingInput = false;
      _inputPrompt = '';
      _lines.clear();
      _lastStderr = '';
      _lastErrorType = null;
      _lastErrorLine = null;
    });
    final CodeRunner runner;
    if (_language == CodeLanguage.python) {
      _pyRunner ??= PythonRunner(_pyHost, _server);
      runner = _pyRunner!;
    } else {
      _jsRunner ??= JsRunner(_jsHost);
      runner = _jsRunner!;
    }
    _activeRunner = runner;
    await _runSub?.cancel();
    _runSub = runner
        .run(
      code,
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
            // Pinned input bar (below the Run row) with the prompt as
            // its label, autofocused. Previously the input field sat
            // inside the console scroll area, below the fold and
            // under the keyboard, so prompt() looked stuck and the
            // only visible action was Stop.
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

  Future<void> _stop() async {
    await _activeRunner?.stop();
    if (mounted) {
      setState(() {
        _running = false;
        _waitingInput = false;
      });
    }
  }

  void _sendInput() {
    final text = _inputController.text;
    _inputController.clear();
    _addLines('> $text', info: true);
    setState(() => _waitingInput = false);
    _activeRunner?.sendInput(text);
  }

  Future<void> _runSql() async {
    if (_sqlRunning) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _hasRun = true;
      _sqlRunning = true;
      _lastStderr = '';
      _lastErrorType = null;
      _lastErrorLine = null;
    });
    try {
      final result = await _sqlRunner.run(
        _sqlController.text,
        sampleDbId: _sampleDbId,
      );
      if (!mounted) return;
      setState(() {
        _sqlResult = result;
        if (result.error != null && result.error!.isNotEmpty) {
          _lastStderr = result.error!;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _lastStderr = '$e');
    } finally {
      if (mounted) setState(() => _sqlRunning = false);
    }
  }

  Future<void> _saveProject() async {
    final state = AppScope.of(context);
    final s = state.s;
    var name = _projectName;
    if (_projectId == null) {
      name = await nameDialog(
        context,
        s: s,
        title: s.saveAsProject,
        initial: '${_language.label} project',
      );
      if (name == null || !mounted) return;
    }
    final project = Project(
      id: _projectId,
      name: name!,
      language: _language,
      files: _currentFiles,
      updatedAt: DateTime.now(),
    );
    final id = await state.repo.saveProject(project);
    if (!mounted) return;
    setState(() {
      _projectId = id;
      _projectName = name;
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(s.saved)));
  }

  Future<void> _export() async {
    final state = AppScope.of(context);
    final s = state.s;
    try {
      final baseName = (_projectName ?? 'mm-code').replaceAll(
        RegExp(r'[^\w\- ]'),
        '',
      );
      if (_language == CodeLanguage.html) {
        final location = await getSaveLocation(
          acceptedTypeGroups: const [
            XTypeGroup(label: 'ZIP', extensions: ['zip']),
          ],
          suggestedName: '$baseName.zip',
        );
        if (location == null) return;
        await File(location.path).writeAsBytes(buildZip(_currentFiles));
      } else {
        final ext = _language.fileExtension;
        final location = await getSaveLocation(
          acceptedTypeGroups: [
            XTypeGroup(label: _language.label, extensions: [ext]),
          ],
          suggestedName: '$baseName.$ext',
        );
        if (location == null) return;
        await File(location.path)
            .writeAsBytes(utf8.encode(_controller.text));
      }
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(s.saved)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(s.exportFailed)));
      }
    }
  }

  Future<void> _share() async {
    if (_language == CodeLanguage.html) {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/mm-code-project.zip');
      await file.writeAsBytes(buildZip(_currentFiles));
      await Share.shareXFiles([XFile(file.path)]);
    } else {
      await Share.share(_controller.text);
    }
  }

  void _newBlank() {
    setState(() {
      _projectId = null;
      _projectName = null;
      _lines.clear();
      _sqlResult = null;
      _lastStderr = '';
      _showPreview = false;
      _hasRun = false;
    });
    final files = starterFiles(_language);
    switch (_language) {
      case CodeLanguage.python:
        _pyController.text = files['main.py']!;
        break;
      case CodeLanguage.javascript:
        _jsController.text = files['main.js']!;
        break;
      case CodeLanguage.sql:
        _sqlController.text = files['query.sql']!;
        break;
      case CodeLanguage.html:
        for (final e in files.entries) {
          _htmlControllers[e.key]?.text = e.value;
        }
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final busy = _running || _sqlRunning;
    final bool keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Scaffold(
      // Inner scaffold handles the keyboard inset; HomeShell's outer
      // scaffold has resizeToAvoidBottomInset: false so the inset is
      // not applied twice (which squeezed the editor to nothing).
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        title: Text(_projectName ?? s.playground),
        actions: [
          IconButton(
            icon: const Icon(Icons.note_add_outlined),
            tooltip: s.newProject,
            onPressed: busy ? null : _newBlank,
          ),
          IconButton(
            icon: const Icon(Icons.save_outlined),
            tooltip: s.save,
            onPressed: _saveProject,
          ),
          IconButton(
            icon: const Icon(Icons.file_download_outlined),
            tooltip: s.export,
            onPressed: _export,
          ),
          IconButton(
            icon: const Icon(Icons.share_outlined),
            tooltip: s.share,
            onPressed: _share,
          ),
        ],
      ),
      body: Column(
        children: [
          // Hidden runtime hosts (JS + Python run inside these).
          WebViewHost(controller: _jsHost, visible: false),
          WebViewHost(controller: _pyHost, visible: false),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SegmentedButton<CodeLanguage>(
                segments: [
                  for (final lang in CodeLanguage.values)
                    ButtonSegment(
                      value: lang,
                      label: Text(lang.label),
                    ),
                ],
                selected: {_language},
                onSelectionChanged: busy
                    ? null
                    : (selection) {
                        setState(() {
                          _language = selection.first;
                          _projectId = null;
                          _projectName = null;
                          _lines.clear();
                          _lastStderr = '';
                          _sqlResult = null;
                          _showPreview = false;
                          _hasRun = false;
                        });
                      },
              ),
            ),
          ),
          if (_language == CodeLanguage.python)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  s.pythonNote,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color:
                            Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ),
            ),
          if (_language == CodeLanguage.html)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  for (final file in _htmlControllers.keys)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(file),
                        selected: _htmlFile == file,
                        onSelected: (_) =>
                            setState(() => _htmlFile = file),
                      ),
                    ),
                ],
              ),
            ),
          if (_language == CodeLanguage.sql) _buildSqlPicker(context),
          Expanded(
            flex: 3,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: CodeEditor(
                key: ValueKey(
                  '${_language.id}-${_language == CodeLanguage.html ? _htmlFile : ''}',
                ),
                controller: _controller,
                fontSize: state.fontSize,
                readOnly: false,
              ),
            ),
          ),
          SymbolRow(controller: _controller),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              children: [
                FilledButton.icon(
                  onPressed: busy ? null : _run,
                  icon: Icon(
                    _language == CodeLanguage.html
                        ? Icons.visibility_outlined
                        : Icons.play_arrow,
                  ),
                  label: Text(
                    _language == CodeLanguage.html ? s.preview : s.run,
                  ),
                ),
                const SizedBox(width: 8),
                if (_running)
                  OutlinedButton.icon(
                    onPressed: _stop,
                    icon: const Icon(Icons.stop),
                    label: Text(s.stop),
                  ),
                if (_language == CodeLanguage.sql) ...[
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: _sqlRunning
                        ? null
                        : () async {
                            await _sqlRunner.reset(_sampleDbId);
                            if (mounted) {
                              setState(() => _sqlResult = null);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(s.dbResetDone)),
                              );
                            }
                          },
                    icon: const Icon(Icons.restart_alt),
                    label: Text(s.resetDb),
                  ),
                ],
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.undo),
                  onPressed: () => _controller.undo(),
                ),
                IconButton(
                  icon: const Icon(Icons.redo),
                  onPressed: () => _controller.redo(),
                ),
                IconButton(
                  icon: const Icon(Icons.clear_all),
                  tooltip: s.clear,
                  onPressed: () => setState(() {
                    _lines.clear();
                    _sqlResult = null;
                    _lastStderr = '';
                    _hasRun = false;
                    _showPreview = false;
                  }),
                ),
              ],
            ),
          ),
          if (_waitingInput) _buildInputBar(context),
          // Output appears only after Run; while the keyboard is up
          // it collapses so the editor keeps usable height.
          if (_hasRun && !keyboardOpen)
            Expanded(
              flex: 2,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_language == CodeLanguage.html && _showPreview)
                    SizedBox(
                      height: 320,
                      child: HtmlPreview(
                        key: ValueKey(_previewVersion),
                        html: _htmlControllers['index.html']!.text,
                        css: _htmlControllers['style.css']!.text,
                        js: _htmlControllers['script.js']!.text,
                        onConsole: (level, message) {
                          if (!mounted) return;
                          _addLines(
                            message,
                            error: level.toLowerCase().contains('error'),
                          );
                        },
                      ),
                    ),
                  if (_language == CodeLanguage.sql)
                    _buildSqlResult(context)
                  else
                    ConsoleView(
                      lines: _lines.isEmpty
                          ? [ConsoleLine.info(s.noOutput)]
                          : _lines,
                      fontSize: state.fontSize - 1,
                    ),
                  ErrorExplainCard(
                    language: _language,
                    stderr: _lastStderr,
                    s: s,
                    errorType: _lastErrorType,
                    errorLine: _lastErrorLine,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Pinned input bar shown while prompt()/input() waits. It sits
  /// directly under the Run row, always visible above the keyboard,
  /// labelled with the program's prompt, and autofocused. No timeout
  /// runs while waiting (runners cancel their timer on needInput).
  Widget _buildInputBar(BuildContext context) {
    final s = AppScope.of(context).s;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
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
                _inputPrompt.isNotEmpty ? _inputPrompt : s.waitingInput,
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
    );
  }

  Widget _buildSqlPicker(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final sample = kSampleDatabases[_sampleDbId];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('${s.sampleDb}: '),
              const SizedBox(width: 8),
              for (final entry in kSampleDatabases.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(
                      state.myanmar ? entry.value.labelMm : entry.value.labelEn,
                    ),
                    selected: _sampleDbId == entry.key,
                    onSelected: (_) => setState(() {
                      _sampleDbId = entry.key;
                      _sqlResult = null;
                    }),
                  ),
                ),
            ],
          ),
          if (sample != null)
            ExpansionTile(
              title: Text(s.schema),
              tilePadding: EdgeInsets.zero,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: SelectableText(
                    sample.schemaDescription,
                    style: const TextStyle(fontFamily: 'monospace'),
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    s.sampleDataNote,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildSqlResult(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final result = _sqlResult;
    if (_sqlRunning) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (result == null) {
      return ConsoleView(
        lines: [ConsoleLine.info(s.noOutput)],
        fontSize: state.fontSize - 1,
      );
    }
    if (result.error != null && result.error!.isNotEmpty) {
      return ConsoleView(
        lines: [ConsoleLine.error(result.error!)],
        fontSize: state.fontSize - 1,
      );
    }
    if (!result.isSelect) {
      return ConsoleView(
        lines: [
          ConsoleLine.info(
            result.message.isNotEmpty ? result.message : '${s.rowsAffected}: ${result.rows.length}',
          ),
        ],
        fontSize: state.fontSize - 1,
      );
    }
    if (result.rows.isEmpty) {
      return ConsoleView(
        lines: [ConsoleLine.info(s.noRows)],
        fontSize: state.fontSize - 1,
      );
    }
    return SingleChildScrollView(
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
    );
  }
}
