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

/// Blank file set for a brand-new file/project on [page]
/// (Smith, 2026-12-24: "file အသစ်ယူမရပါ" — the old new-file button
/// silently reset the editor to the starter code with no name or
/// language choice, so no new file ever appeared).
Map<String, String> blankFilesFor(EditorLanguage page) {
  switch (page) {
    case EditorLanguage.python:
      return {'main.py': ''};
    case EditorLanguage.javascript:
      return {'main.js': ''};
    case EditorLanguage.sql:
      return {'query.sql': ''};
    case EditorLanguage.html:
      return {'index.html': '', 'style.css': '', 'script.js': ''};
    case EditorLanguage.css:
      return {
        'index.html': '<!DOCTYPE html>\n<html lang="my">\n<head>\n'
            '  <meta charset="utf-8">\n'
            '  <link rel="stylesheet" href="style.css">\n'
            '  <title></title>\n</head>\n<body>\n\n</body>\n</html>\n',
        'style.css': '',
        'script.js': '',
      };
    case EditorLanguage.webJavascript:
      // Blank web trio: script.js empty/comment only, never the
      // main.js prompt() starter.
      return {'index.html': '', 'style.css': '', 'script.js': ''};
  }
}

/// Free editor + run, one VS Code-style page per language
/// (main.py / main.js / index.html / style.css / script.js /
/// query.sql tabs;
/// switching tab switches page, each page shows only its own file,
/// its own Run and its own output). Also used to open a saved
/// project (pass [project]); saving then updates that project.
class PlaygroundScreen extends StatefulWidget {
  final Project? project;
  final CodeLanguage initialLanguage;

  /// Page to open first (e.g. CSS page for a new style.css file).
  final EditorLanguage? initialPage;

  const PlaygroundScreen({
    super.key,
    this.project,
    this.initialLanguage = CodeLanguage.python,
    this.initialPage,
  });

  @override
  State<PlaygroundScreen> createState() => _PlaygroundScreenState();
}

class _PlaygroundScreenState extends State<PlaygroundScreen> {
  /// Current language page (VS Code tab).
  late EditorLanguage _page;
  int? _projectId;
  String? _projectName;

  late final CodeEditingController _pyController;
  late final CodeEditingController _jsController;
  late final CodeEditingController _sqlController;
  late final CodeEditingController _htmlController;
  late final CodeEditingController _cssController;
  late final CodeEditingController _webJsController;
  int _previewVersion = 0;
  bool _showPreview = false;

  /// Queued prompt()/confirm() answers for the preview dialog
  /// bridge (html_preview.dart) — never a native WebView dialog.
  List<String> _previewInputs = [];
  bool _waitingPreviewInput = false;
  bool _previewDialogOpen = false;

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
    _page = widget.initialPage ??
        (project?.language ?? widget.initialLanguage).editorLanguage;
    _projectId = project?.id;
    _projectName = project?.name;

    String fileOr(List<String> names, String fallback) {
      if (project != null) {
        for (final name in names) {
          if (project.files.containsKey(name)) return project.files[name]!;
        }
      }
      return fallback;
    }

    _pyController = CodeEditingController(
      text: fileOr(['main.py'], kPythonStarter),
      language: EditorLanguage.python,
    );
    _jsController = CodeEditingController(
      // main.js (standalone JavaScript page) is SEPARATE from the
      // web preview's script.js. Its starter calls prompt() as a
      // teaching example; sharing one controller leaked that
      // starter into blank HTML projects, and the preview WebView
      // showed a native prompt dialog (Smith, 2026-12-24).
      text: fileOr(
        ['main.js'],
        // Legacy standalone JS projects stored code as script.js.
        (project != null &&
                project.language == CodeLanguage.javascript &&
                project.files.containsKey('script.js'))
            ? project.files['script.js']!
            : kJsStarter,
      ),
      language: EditorLanguage.javascript,
    );
    _webJsController = CodeEditingController(
      text: fileOr(['script.js'], kHtmlStarter['script.js']!),
      language: EditorLanguage.webJavascript,
    );
    _sqlController = CodeEditingController(
      text: fileOr(['query.sql'], kSqlStarter),
      language: EditorLanguage.sql,
    );
    _htmlController = CodeEditingController(
      text: fileOr(['index.html'], kHtmlStarter['index.html']!),
      language: EditorLanguage.html,
    );
    _cssController = CodeEditingController(
      text: fileOr(['style.css'], kHtmlStarter['style.css']!),
      language: EditorLanguage.css,
    );
    // A project whose main file uses a custom name: fall back to its
    // main code on its own page.
    if (project != null && project.files.isNotEmpty) {
      final known = {'main.py', 'main.js', 'script.js', 'query.sql',
        'index.html', 'style.css'};
      if (!project.files.keys.any(known.contains)) {
        _controllerFor(project.language.editorLanguage).text =
            project.mainCode;
      }
    }
  }

  CodeEditingController _controllerFor(EditorLanguage page) {
    switch (page) {
      case EditorLanguage.python:
        return _pyController;
      case EditorLanguage.javascript:
        return _jsController;
      case EditorLanguage.html:
        return _htmlController;
      case EditorLanguage.css:
        return _cssController;
      case EditorLanguage.webJavascript:
        return _webJsController;
      case EditorLanguage.sql:
        return _sqlController;
    }
  }

  List<CodeEditingController> get _allControllers => [
        _pyController,
        _jsController,
        _sqlController,
        _htmlController,
        _cssController,
        _webJsController,
      ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final dark = Theme.of(context).brightness == Brightness.dark;
    for (final c in _allControllers) {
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
    for (final c in _allControllers) {
      c.dispose();
    }
    _inputController.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  CodeEditingController get _controller => _controllerFor(_page);

  bool get _isWebPage =>
      _page == EditorLanguage.html ||
      _page == EditorLanguage.css ||
      _page == EditorLanguage.webJavascript;

  Map<String, String> get _webFiles => {
        'index.html': _htmlController.text,
        'style.css': _cssController.text,
        'script.js': _webJsController.text,
      };

  Map<String, String> get _currentFiles {
    switch (_page) {
      case EditorLanguage.python:
        return {'main.py': _pyController.text};
      case EditorLanguage.javascript:
        return {'main.js': _jsController.text};
      case EditorLanguage.sql:
        return {'query.sql': _sqlController.text};
      case EditorLanguage.html:
      case EditorLanguage.css:
      case EditorLanguage.webJavascript:
        return _webFiles;
    }
  }

  /// Hide output/preview: it appears only after Run/Preview is
  /// pressed, and editing or switching page hides it again
  /// (Smith, 2026-12-24).
  void _hideOutput() {
    _hasRun = false;
    _showPreview = false;
    _previewInputs = [];
    _waitingPreviewInput = false;
    _lines.clear();
    _sqlResult = null;
    _lastStderr = '';
    _lastErrorType = null;
    _lastErrorLine = null;
  }

  void _switchPage(EditorLanguage page) {
    if (page == _page) return;
    setState(() {
      _page = page;
      _hideOutput();
    });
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
    if (_page == EditorLanguage.sql) {
      await _runSql();
      return;
    }
    if (_isWebPage) {
      setState(() {
        _hasRun = true;
        _showPreview = true;
        _previewVersion++;
        _previewInputs = [];
        _waitingPreviewInput = false;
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
    if (_page == EditorLanguage.python) {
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
    if (_waitingPreviewInput) {
      // Preview prompt(): queue the answer and re-run the preview
      // document; the dialog bridge returns it to prompt(). Close
      // the keyboard so the preview pane (collapsed while typing)
      // is visible again.
      FocusScope.of(context).unfocus();
      setState(() {
        _waitingPreviewInput = false;
        _previewInputs = [..._previewInputs, text];
        _lines.clear();
        _previewVersion++;
      });
      return;
    }
    setState(() => _waitingInput = false);
    _activeRunner?.sendInput(text);
  }

  /// Preview prompt()/confirm() (dialog bridge, html_preview.dart):
  /// collect the answer in-app — pinned input bar for prompt(),
  /// OK/Cancel dialog for confirm() — then re-run the preview with
  /// the answer queued. Never a native WebView dialog.
  Future<void> _onPreviewNeedInput(
    String prompt,
    bool isConfirm,
    String defaultValue,
  ) async {
    if (!mounted || _waitingPreviewInput || _previewDialogOpen) return;
    if (!isConfirm) {
      setState(() {
        _waitingPreviewInput = true;
        _inputPrompt = prompt;
      });
      _inputController.text = defaultValue;
      if (prompt.isNotEmpty) _addLines(prompt, info: true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _inputFocus.requestFocus();
      });
      return;
    }
    _previewDialogOpen = true;
    final s = AppScope.of(context).s;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(prompt),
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
    if (!mounted) return;
    setState(() {
      _previewInputs = [..._previewInputs, '${ok == true}'];
      _lines.clear();
      _previewVersion++;
    });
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
        initial: '${_page.label} project',
      );
      if (name == null || !mounted) return;
    }
    final project = Project(
      id: _projectId,
      name: name!,
      language: _page.codeLanguage,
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
      if (_isWebPage) {
        final location = await getSaveLocation(
          acceptedTypeGroups: const [
            XTypeGroup(label: 'ZIP', extensions: ['zip']),
          ],
          suggestedName: '$baseName.zip',
        );
        if (location == null) return;
        await File(location.path).writeAsBytes(buildZip(_currentFiles));
      } else {
        final ext = _page.fileExtension;
        final location = await getSaveLocation(
          acceptedTypeGroups: [
            XTypeGroup(label: _page.label, extensions: [ext]),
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
    if (_isWebPage) {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/mm-code-project.zip');
      await file.writeAsBytes(buildZip(_currentFiles));
      await Share.shareXFiles([XFile(file.path)]);
    } else {
      await Share.share(_controller.text);
    }
  }

  /// New file: name + language page choice, creates a blank file,
  /// saves it as a project and opens it on its page. (The old
  /// button only reset the editor to starter code — no dialog, no
  /// new file, nothing saved.)
  Future<void> _newFile() async {
    final state = AppScope.of(context);
    final s = state.s;
    final nameController = TextEditingController();
    EditorLanguage chosen = _page;
    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(s.tr('File အသစ်', 'New file')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: nameController,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: s.projectName,
                  hintText: s.tr('ဥပမာ — ကျွန်တော့် page', 'e.g. My page'),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final lang in EditorLanguage.values.where(
                      (l) => l != EditorLanguage.webJavascript))
                    ChoiceChip(
                      label: Text('${lang.label} · ${lang.fileName}'),
                      selected: chosen == lang,
                      onSelected: (_) =>
                          setDialogState(() => chosen = lang),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(s.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(s.tr('ဖန်တီးမယ်', 'Create')),
            ),
          ],
        ),
      ),
    );
    final name = nameController.text.trim();
    nameController.dispose();
    if (created != true || !mounted) return;
    final files = blankFilesFor(chosen);
    final project = Project(
      name: name.isEmpty ? '${chosen.label} project' : name,
      language: chosen.codeLanguage,
      files: files,
      updatedAt: DateTime.now(),
    );
    final id = await state.repo.saveProject(project);
    if (!mounted) return;
    setState(() {
      _projectId = id;
      _projectName = project.name;
      _page = chosen;
      _hideOutput();
      // Blank the new file's page (and web companions for web pages).
      if (files.containsKey('main.py')) _pyController.text = '';
      if (files.containsKey('main.js')) _jsController.text = '';
      if (files.containsKey('query.sql')) _sqlController.text = '';
      if (files.containsKey('index.html')) {
        _htmlController.text = files['index.html']!;
        _cssController.text = files['style.css'] ?? '';
        _webJsController.text = files['script.js'] ?? '';
      }
      for (final c in _allControllers) {
        c.selection = const TextSelection.collapsed(offset: 0);
      }
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(s.saved)));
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
            onPressed: busy ? null : _newFile,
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
          // VS Code-style file tabs: one page per language. Switching
          // tab switches page — only that language's file, Run and
          // output are shown (Smith, 2026-12-24).
          _buildTabBar(context, busy),
          if (_page == EditorLanguage.python)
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
          if (_page == EditorLanguage.sql) _buildSqlPicker(context),
          Expanded(
            flex: 3,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: CodeEditor(
                key: ValueKey(_page),
                controller: _controller,
                fontSize: state.fontSize,
                readOnly: false,
                onChanged: (_) {
                  // Editing hides output/preview again; it reappears
                  // only when Run/Preview is pressed.
                  if (_hasRun && !_running && !_sqlRunning && mounted) {
                    setState(_hideOutput);
                  }
                },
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
                    _isWebPage
                        ? Icons.visibility_outlined
                        : Icons.play_arrow,
                  ),
                  label: Text(_isWebPage ? s.preview : s.run),
                ),
                const SizedBox(width: 8),
                if (_running)
                  OutlinedButton.icon(
                    onPressed: _stop,
                    icon: const Icon(Icons.stop),
                    label: Text(s.stop),
                  ),
                if (_page == EditorLanguage.sql) ...[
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
          if (_waitingInput || _waitingPreviewInput)
            _buildInputBar(context),
          if (!_hasRun && !_waitingInput && !_waitingPreviewInput)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Text(
                _isWebPage
                    ? s.tr('Preview နှိပ်မှ page ပေါ်မယ်',
                        'Press Preview to see the page')
                    : s.tr('Run နှိပ်မှ output ပေါ်မယ်',
                        'Press Run to see output'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color:
                          Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ),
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
                  if (_isWebPage && _showPreview)
                    SizedBox(
                      height: 320,
                      child: HtmlPreview(
                        key: ValueKey(_previewVersion),
                        html: _htmlController.text,
                        css: _cssController.text,
                        js: _webJsController.text,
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
                  if (_page == EditorLanguage.sql)
                    _buildSqlResult(context)
                  else
                    ConsoleView(
                      lines: _lines.isEmpty
                          ? [ConsoleLine.info(s.noOutput)]
                          : _lines,
                      fontSize: state.fontSize - 1,
                    ),
                  ErrorExplainCard(
                    language: _page.codeLanguage,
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

  /// VS Code-style file tab bar: main.py | main.js | index.html |
  /// style.css | script.js | query.sql | + (new file).
  Widget _buildTabBar(BuildContext context, bool busy) {
    final s = AppScope.of(context).s;
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      color: dark ? const Color(0xFF16161E) : const Color(0xFFF3F4F6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final lang in EditorLanguage.values)
              InkWell(
                onTap: busy ? null : () => _switchPage(lang),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: lang == _page
                        ? (dark
                            ? const Color(0xFF1A1B26)
                            : Colors.white)
                        : Colors.transparent,
                    border: Border(
                      top: BorderSide(
                        color: lang == _page
                            ? scheme.primary
                            : Colors.transparent,
                        width: 2,
                      ),
                      right: BorderSide(color: scheme.outlineVariant),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.description_outlined,
                        size: 16,
                        color: lang == _page
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        lang.fileName,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 13,
                          fontWeight: lang == _page
                              ? FontWeight.w700
                              : FontWeight.w400,
                          color: lang == _page
                              ? scheme.onSurface
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        lang.label,
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            IconButton(
              icon: const Icon(Icons.add),
              tooltip: s.tr('File အသစ်', 'New file'),
              onPressed: busy ? null : _newFile,
            ),
          ],
        ),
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
