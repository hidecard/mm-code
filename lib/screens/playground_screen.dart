import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../app.dart';
import '../domain/editor_ops.dart';
import '../domain/extensions.dart';
import '../domain/file_tree.dart';
import '../domain/project_assets.dart';
import '../domain/tab_logic.dart';
import '../domain/vscode_features.dart';
import '../domain/zip_writer.dart';
import '../models/models.dart';
import '../data/framework_starters.dart';
import '../domain/pip_packages.dart';
import '../domain/npm_packages.dart';
import '../data/github_service.dart';
import '../runtime/framework_preview.dart';
import '../runtime/html_preview.dart';
import '../runtime/js_runner.dart';
import '../runtime/loopback_server.dart';
import '../runtime/python_runner.dart';
import '../runtime/runtime_types.dart';
import '../runtime/sql_runner.dart';
import '../runtime/sql_sample.dart';
import '../runtime/vite_preview.dart';
import '../runtime/webview_host.dart';
import '../state/app_state.dart';
import '../widgets/code_editor.dart';
import '../widgets/common.dart';
import '../widgets/console_view.dart';
import '../widgets/symbol_row.dart';
import '../widgets/vscode_panels.dart';
import 'extensions_screen.dart';
import 'git_panel_screen.dart';
import 'github_screen.dart';
import 'learn_screen.dart';
import 'run_result_screen.dart';
import 'settings_screen.dart';
import 'packages_screen.dart';
import 'terminal_screen.dart';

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
    case CodeLanguage.react:
      return Map<String, String>.from(kReactTemplateFiles);
    case CodeLanguage.vue:
      return Map<String, String>.from(kVueTemplateFiles);
    case CodeLanguage.vite:
      return Map<String, String>.from(kViteTemplateFiles);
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
    case EditorLanguage.react:
      return {'App.jsx': ''};
    case EditorLanguage.vue:
      return {'App.vue': ''};
  }
}

/// One saved project file opened as a tab, layered on top of the
/// six language starter pages. Each open file owns its controller,
/// language and dirty state; saving writes the whole project back
/// (sibling files come from [projectFiles], overridden by any other
/// open tabs of the same project).
class _OpenFile {
  _OpenFile({
    required this.projectId,
    required this.projectName,
    required this.projectLanguage,
    required this.fileName,
    required this.language,
    required this.controller,
    required this.savedText,
    required this.projectFiles,
  });

  final int projectId;
  String projectName;
  final CodeLanguage projectLanguage;

  /// Mutable: renaming a file/folder in the explorer moves its tab.
  String fileName;
  EditorLanguage language;
  final CodeEditingController controller;

  /// Text as last loaded/saved; dirty = controller differs.
  String savedText;

  /// Snapshot of the project's files (kept fresh on save), so web
  /// preview/save can include siblings that are not open as tabs.
  Map<String, String> projectFiles;

  bool get dirty => controller.text != savedText;
  String get key => '$projectId/$fileName';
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

  /// Code to preload on the initial page (lesson "Run in editor").
  final String? initialCode;

  /// Open the Preview result page immediately (terminal
  /// `npm run dev` on a created Vite project).
  final bool autoPreview;

  const PlaygroundScreen({
    super.key,
    this.project,
    this.initialLanguage = CodeLanguage.python,
    this.initialPage,
    this.initialCode,
    this.autoPreview = false,
  });

  @override
  State<PlaygroundScreen> createState() => _PlaygroundScreenState();
}

class _PlaygroundScreenState extends State<PlaygroundScreen>
    implements TerminalHost {
  /// Current language page (VS Code tab).
  late EditorLanguage _page;
  int? _projectId;
  String? _projectName;
  CodeLanguage? _projectLanguage;

  late final CodeEditingController _pyController;
  late final CodeEditingController _jsController;
  late final CodeEditingController _sqlController;
  late final CodeEditingController _htmlController;
  late final CodeEditingController _cssController;
  late final CodeEditingController _webJsController;
  late final CodeEditingController _reactController;
  late final CodeEditingController _vueController;

  /// Built React/Vue preview document (bundled framework assets
  /// inlined); null until Preview is pressed on those pages.
  String? _frameworkDocument;
  Future<String>? _reactJsFuture;
  Future<String>? _reactDomJsFuture;
  Future<String>? _vueJsFuture;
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

  // ---- Open-file tabs (v1.1.0) ------------------------------------
  // The six starter pages stay exactly as in v1.0.3; saved project
  // files opened from the explorer / restored session layer on top
  // as extra tabs. _activeFileIndex == -1 means a starter page is
  // the active document.
  final List<_OpenFile> _openFiles = [];
  int _activeFileIndex = -1;

  /// Split editor (v1.4.0): tab id shown in the second pane, or
  /// null when not split. Wide screens split right, phones stack.
  /// Focusing the second pane swaps it with the active tab, so
  /// Run/save/symbol-row always act on the focused document.
  String? _splitTabId;

  /// Starter pages currently open as tabs (v1.3.0: starter tabs are
  /// closable like any other tab; reopen via the + menu/explorer).
  /// Empty in project mode: opening a template/project shows ONLY
  /// that project's files, no unrelated starters (Smith,
  /// 2026-12-24).
  final Set<EditorLanguage> _openStarterPages = {};

  /// Expanded explorer folders, keyed '<projectId>:<folderPath>'.
  final Set<String> _expandedFolders = {};

  /// True when a starter page is the active document; false when an
  /// opened project file is active, or when no tab is open at all
  /// (empty state).
  bool _activeIsStarter = true;

  /// Snapshot of the opened project's files (project mode), kept so
  /// closed tabs can be reopened from the + menu/explorer even
  /// after every tab is closed.
  Map<String, String> _projectFilesSnapshot = {};

  /// Extra files in starter mode (vendor/ npm bundles, package.json)
  /// written from the Terminal; persisted in settings so npm
  /// installs survive restarts even before saving a project.
  Map<String, String> _extraFiles = {};
  GithubLink? _githubLinkCache;

  bool get _isProjectMode => widget.project != null;
  final GlobalKey<ScaffoldState> _scaffoldKey =
      GlobalKey<ScaffoldState>();

  /// Last saved/loaded text per starter page, for dirty dots.
  final Map<EditorLanguage, String> _savedStarterText = {};

  Future<List<Project>>? _explorerFuture;
  Timer? _autoSaveTimer;
  Timer? _sessionTimer;
  bool _sessionRestoreStarted = false;

  /// Only the home playground (no constructor project) owns the
  /// persisted session, so a pushed project screen never clobbers
  /// the restored tabs.
  bool get _ownsSession => widget.project == null;

  // ---- Find & replace ---------------------------------------------
  bool _findVisible = false;
  bool _replaceVisible = false;
  bool _caseSensitive = false;
  final TextEditingController _findController = TextEditingController();
  final TextEditingController _replaceController =
      TextEditingController();
  final FocusNode _findFocus = FocusNode();

  /// Index into the current match list, -1 = none selected yet.
  int _matchIndex = -1;

  // ---- Run result page (v1.3.0) ------------------------------------
  // Run/Preview opens a full-screen result page; execution state
  // stays here (warm runners) and the page rebuilds from this tick.
  final ValueNotifier<int> _resultTick = ValueNotifier<int>(0);
  bool _resultPageOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadTerminalState());
    final project = widget.project;
    _page = widget.initialPage ??
        (project?.language ?? widget.initialLanguage).editorLanguage;
    _projectId = project?.id;
    _projectName = project?.name;
    _projectLanguage = project?.language;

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
    _reactController = CodeEditingController(
      text: fileOr(['App.jsx', 'src/App.jsx'], kReactStarter),
      language: EditorLanguage.react,
    );
    _vueController = CodeEditingController(
      text: fileOr(['App.vue', 'src/App.vue'], kVueStarter),
      language: EditorLanguage.vue,
    );
    // Lesson example code preloads its language page.
    if (widget.initialCode != null && widget.initialCode!.isNotEmpty) {
      final target = switch (_page) {
        EditorLanguage.python => _pyController,
        EditorLanguage.javascript => _jsController,
        EditorLanguage.webJavascript => _webJsController,
        EditorLanguage.html => _htmlController,
        EditorLanguage.css => _cssController,
        EditorLanguage.sql => _sqlController,
        EditorLanguage.react => _reactController,
        EditorLanguage.vue => _vueController,
      };
      target.text = widget.initialCode!;
    }
    // A project whose main file uses a custom name: fall back to its
    // main code on its own page.
    if (project != null && project.files.isNotEmpty) {
      final known = {'main.py', 'main.js', 'script.js', 'query.sql',
        'index.html', 'style.css', 'App.jsx', 'App.vue', 'src/App.jsx',
        'src/App.vue'};
      if (!project.files.keys.any(known.contains)) {
        _controllerFor(project.language.editorLanguage).text =
            project.mainCode;
      }
    }
    for (final lang in EditorLanguage.values) {
      _savedStarterText[lang] = _controllerFor(lang).text;
    }
    if (project != null) {
      // Project mode: tabs are exactly the project's files (web
      // trio only for web projects, main.py only for a Python
      // template, ...). No starter tabs.
      _projectFilesSnapshot =
          Map<String, String>.from(project.files);
      _activeIsStarter = false;
      for (final fileName in projectTabFileNames(project.files)) {
        _openFiles.add(_makeOpenFile(project, fileName));
      }
      if (_openFiles.isNotEmpty) {
        var index = _openFiles.indexWhere(
          (f) => f.fileName == widget.initialPage?.fileName,
        );
        if (index < 0) {
          index = _openFiles.indexWhere(
            (f) => f.fileName == project.language.mainFileName,
          );
        }
        _activeFileIndex = index < 0 ? 0 : index;
        _page = _openFiles[_activeFileIndex].language;
      } else {
        _activeFileIndex = -1;
      }
    } else {
      _openStarterPages.addAll(EditorLanguage.values);
      _activeIsStarter = true;
    }
    for (final c in _allControllers) {
      c.addListener(_onAnyControllerChanged);
    }
    if (widget.autoPreview) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _hasActiveTab) _run();
      });
    }
  }

  /// Cursor moves (status bar), edits (dirty dot, auto-save,
  /// session persist) all funnel through here.
  void _onAnyControllerChanged() {
    if (!mounted) return;
    _scheduleAutoSave();
    _scheduleSessionPersist();
    // Defer: a controller can change while a parent is building
    // (e.g. session restore), and setState then would assert.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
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
      case EditorLanguage.react:
        return _reactController;
      case EditorLanguage.vue:
        return _vueController;
    }
  }

  List<CodeEditingController> get _allControllers => [
        _pyController,
        _jsController,
        _sqlController,
        _htmlController,
        _cssController,
        _webJsController,
        _reactController,
        _vueController,
      ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final dark = Theme.of(context).brightness == Brightness.dark;
    for (final c in _allControllers) {
      c.dark = dark;
    }
    for (final f in _openFiles) {
      f.controller.dark = dark;
    }
    if (_ownsSession && !_sessionRestoreStarted) {
      _sessionRestoreStarted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _restoreSession();
      });
    }
  }

  @override
  void dispose() {
    _autoSaveTimer?.cancel();
    _sessionTimer?.cancel();
    _runSub?.cancel();
    _jsRunner?.dispose();
    _pyRunner?.dispose();
    _server.stop();
    _sqlRunner.dispose();
    for (final c in _allControllers) {
      c.removeListener(_onAnyControllerChanged);
      c.dispose();
    }
    for (final f in _openFiles) {
      f.controller.removeListener(_onAnyControllerChanged);
      f.controller.dispose();
    }
    _inputController.dispose();
    _inputFocus.dispose();
    _findController.dispose();
    _replaceController.dispose();
    _findFocus.dispose();
    _resultTick.dispose();
    super.dispose();
  }

  _OpenFile? get _activeFile =>
      (_activeFileIndex >= 0 && _activeFileIndex < _openFiles.length)
          ? _openFiles[_activeFileIndex]
          : null;

  CodeEditingController get _controller =>
      _activeFile?.controller ?? _controllerFor(_page);

  bool get _hasActiveTab =>
      _activeFile != null ||
      (_activeIsStarter && _openStarterPages.contains(_page));

  /// Tab ids in tab-bar order (starters first, then project files).
  List<String> get _tabIds => [
        for (final lang in visibleStarterPages(
          projectMode: _isProjectMode,
          openStarterPages: _openStarterPages,
        ))
          starterTabId(lang),
        for (final f in _openFiles) fileTabId(f.projectId, f.fileName),
      ];

  String? get _activeTabId {
    final f = _activeFile;
    if (f != null) return fileTabId(f.projectId, f.fileName);
    if (_activeIsStarter && _openStarterPages.contains(_page)) {
      return starterTabId(_page);
    }
    return null;
  }

  /// Make [tabId] the active tab (null = empty state). Call inside
  /// setState.
  void _applyActiveTabId(String? tabId) {
    if (tabId == null) {
      _activeFileIndex = -1;
      _activeIsStarter = false;
      return;
    }
    if (isStarterTabId(tabId)) {
      final name = tabId.substring('starter:'.length);
      for (final lang in EditorLanguage.values) {
        if (lang.name == name) {
          _page = lang;
          break;
        }
      }
      _activeFileIndex = -1;
      _activeIsStarter = true;
      return;
    }
    final index = _openFiles.indexWhere(
      (f) => fileTabId(f.projectId, f.fileName) == tabId,
    );
    if (index >= 0) {
      _activeFileIndex = index;
      _activeIsStarter = false;
      _page = _openFiles[index].language;
    }
  }

  /// Controller/language/label for any tab id (split pane).
  (CodeEditingController, EditorLanguage, String)? _tabDocument(
      String tabId) {
    if (isStarterTabId(tabId)) {
      final name = tabId.substring('starter:'.length);
      for (final lang in EditorLanguage.values) {
        if (lang.name == name) {
          return (_controllerFor(lang), lang, lang.fileName);
        }
      }
      return null;
    }
    for (final f in _openFiles) {
      if (fileTabId(f.projectId, f.fileName) == tabId) {
        return (f.controller, f.language, f.fileName);
      }
    }
    return null;
  }

  void _toggleSplit() {
    setState(() {
      if (_splitTabId != null) {
        _splitTabId = null;
      } else {
        _splitTabId = _activeTabId;
      }
    });
  }

  /// Focus moved to the split pane: swap panes so the focused
  /// document becomes the active tab (Run/save/status follow).
  void _activateSplitPane() {
    final split = _splitTabId;
    final active = _activeTabId;
    if (split == null || active == null || split == active) return;
    if (_tabDocument(split) == null) return;
    setState(() {
      _splitTabId = active;
      _applyActiveTabId(split);
    });
  }

  Future<void> _openGitPanel() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => GitPanelScreen(host: this)),
    );
    if (mounted) setState(() {});
  }

  bool get _activeDirty {
    final f = _activeFile;
    if (f != null) return f.dirty;
    if (!_activeIsStarter) return false;
    return _controllerFor(_page).text !=
        (_savedStarterText[_page] ?? '');
  }

  bool get _isWebPage =>
      _page == EditorLanguage.html ||
      _page == EditorLanguage.css ||
      _page == EditorLanguage.webJavascript;

  /// React/Vue pages preview like web pages (bundled offline
  /// framework builds, see framework_preview.dart).
  bool get _isFrameworkPage =>
      _page == EditorLanguage.react ||
      _page == EditorLanguage.vue ||
      // Framework project: Preview works from any of its files
      // (package.json, index.html, src/main.jsx, ...), not only
      // App.jsx/App.vue — otherwise Run on package.json would
      // fall through to the Python runner.
      (_activeFile != null &&
          (_activeFile!.projectLanguage == CodeLanguage.react ||
              _activeFile!.projectLanguage == CodeLanguage.vue ||
              _activeFile!.projectLanguage == CodeLanguage.vite));

  bool get _isPreviewPage => _isWebPage || _isFrameworkPage;

  Map<String, String> get _webFiles {
    final f = _activeFile;
    if (f != null && f.projectLanguage == CodeLanguage.html) {
      // Preview the opened project's trio: siblings from the
      // snapshot, overridden by any open tabs of that project.
      final files = Map<String, String>.from(f.projectFiles);
      for (final open in _openFiles) {
        if (open.projectId == f.projectId) {
          files[open.fileName] = open.controller.text;
        }
      }
      // Keep every project file (image/font assets included) so
      // preview references can be inlined as data URIs.
      return {
        ...files,
        'index.html': files['index.html'] ?? '',
        'style.css': files['style.css'] ?? '',
        'script.js': files['script.js'] ?? '',
      };
    }
    return {
      'index.html': _htmlController.text,
      'style.css': _cssController.text,
      'script.js': _webJsController.text,
    };
  }

  Map<String, String> get _starterCurrentFiles {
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
      case EditorLanguage.react:
        return {'App.jsx': _reactController.text};
      case EditorLanguage.vue:
        return {'App.vue': _vueController.text};
    }
  }

  Map<String, String> get _currentFiles {
    final f = _activeFile;
    if (f == null && !_isProjectMode && _extraFiles.isNotEmpty) {
      return {..._starterCurrentFiles, ..._extraFiles};
    }
    if (f != null) {
      final files = Map<String, String>.from(f.projectFiles);
      for (final open in _openFiles) {
        if (open.projectId == f.projectId) {
          files[open.fileName] = open.controller.text;
        }
      }
      return files;
    }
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
      case EditorLanguage.react:
        return {'App.jsx': _reactController.text};
      case EditorLanguage.vue:
        return {'App.vue': _vueController.text};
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
    if (page == _page && _activeFile == null && _activeIsStarter) {
      return;
    }
    setState(() {
      // Switching to (or reopening) a starter page opens its tab.
      _openStarterPages.add(page);
      _page = page;
      _activeFileIndex = -1;
      _activeIsStarter = true;
      _matchIndex = -1;
      _hideOutput();
    });
    _scheduleSessionPersist();
  }

  void _activateFile(int index) {
    if (index < 0 || index >= _openFiles.length) return;
    setState(() {
      _activeFileIndex = index;
      _activeIsStarter = false;
      _page = _openFiles[index].language;
      _matchIndex = -1;
      _hideOutput();
    });
    _scheduleSessionPersist();
  }

  /// Build an open-file tab for [fileName] of [project] without
  /// activating it. script.js of a web project opens on the
  /// web-JavaScript page so it never mixes with the standalone
  /// main.js starter.
  _OpenFile _makeOpenFile(Project project, String fileName,
      {int? cursor}) {
    final EditorLanguage language;
    if (fileName == 'script.js' &&
        project.language == CodeLanguage.html) {
      language = EditorLanguage.webJavascript;
    } else {
      language = editorLanguageForFile(fileName);
    }
    final text = project.files[fileName] ?? '';
    final controller =
        CodeEditingController(text: text, language: language);
    if (cursor != null) {
      controller.selection = TextSelection.collapsed(
        offset: cursor.clamp(0, text.length).toInt(),
      );
    }
    controller.addListener(_onAnyControllerChanged);
    return _OpenFile(
      projectId: project.id!,
      projectName: project.name,
      projectLanguage: project.language,
      fileName: fileName,
      language: language,
      controller: controller,
      savedText: text,
      projectFiles: Map<String, String>.from(project.files),
    );
  }

  /// Open [fileName] of [project] as a tab (or switch to it if it
  /// is already open).
  void _openProjectFile(Project project, String fileName,
      {int? cursor}) {
    if (project.id == null) return;
    // Assets/placeholders are listed in the explorer, never tabs.
    if (!isEditablePath(fileName)) return;
    final existing = _openFiles.indexWhere(
      (f) => f.projectId == project.id && f.fileName == fileName,
    );
    if (existing >= 0) {
      _activateFile(existing);
      return;
    }
    final file = _makeOpenFile(project, fileName, cursor: cursor);
    file.controller.dark =
        Theme.of(context).brightness == Brightness.dark;
    if (project.id == _projectId) {
      _projectFilesSnapshot =
          Map<String, String>.from(project.files);
    }
    setState(() {
      _openFiles.add(file);
      _activeFileIndex = _openFiles.length - 1;
      _activeIsStarter = false;
      _page = file.language;
      _matchIndex = -1;
      _hideOutput();
    });
    _scheduleSessionPersist();
  }

  /// Unsaved-changes confirm shared by file-tab and starter-tab
  /// close. True = discard and close.
  Future<bool> _confirmDiscard(String name) async {
    final s = AppScope.of(context).s;
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(name),
        content: Text(s.tr(
          'မသိမ်းရသေးသော ပြင်ဆင်မှုများ ရှိသည်။ ပိတ်လိုက်ရင် ပျောက်မယ်။',
          'This file has unsaved changes. Closing will discard them.',
        )),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.tr('ပိတ်မယ်', 'Close anyway')),
          ),
        ],
      ),
    );
    return discard == true;
  }

  Future<void> _closeFile(int index) async {
    if (index < 0 || index >= _openFiles.length) return;
    final file = _openFiles[index];
    if (file.dirty) {
      if (!await _confirmDiscard(file.fileName) || !mounted) return;
    }
    final nextId = activeTabAfterClose(
      _tabIds,
      _activeTabId,
      fileTabId(file.projectId, file.fileName),
    );
    final wasActive = _activeTabId ==
        fileTabId(file.projectId, file.fileName);
    setState(() {
      if (file.projectId == _projectId) {
        // Keep the saved text so the tab can be reopened as-is.
        _projectFilesSnapshot[file.fileName] = file.savedText;
      }
      file.controller.removeListener(_onAnyControllerChanged);
      file.controller.dispose();
      _openFiles.removeAt(index);
      _applyActiveTabId(nextId);
      if (wasActive) _hideOutput();
      _matchIndex = -1;
    });
    _scheduleSessionPersist();
  }

  /// Close a starter tab (main.py / main.js / ...). The page can be
  /// reopened from the + menu or the explorer; closing the last
  /// tab shows the empty state.
  Future<void> _closeStarter(EditorLanguage page) async {
    final dirty = _controllerFor(page).text !=
        (_savedStarterText[page] ?? '');
    if (dirty) {
      if (!await _confirmDiscard(page.fileName) || !mounted) return;
    }
    final nextId = activeTabAfterClose(
      _tabIds,
      _activeTabId,
      starterTabId(page),
    );
    final wasActive = _activeTabId == starterTabId(page);
    setState(() {
      _openStarterPages.remove(page);
      if (dirty) {
        // Discard confirmed: reopening shows the saved text.
        _controllerFor(page).text = _savedStarterText[page] ?? '';
      }
      _applyActiveTabId(nextId);
      if (wasActive) _hideOutput();
      _matchIndex = -1;
    });
    _scheduleSessionPersist();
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

  /// Python runner with persisted pip packages wired for restore.
  Future<PythonRunner> _ensurePyRunner() async {
    final existing = _pyRunner;
    if (existing != null) return existing;
    final runner = PythonRunner(_pyHost, _server);
    _pyRunner = runner;
    runner.onPackageEvent = (message) {
      if (mounted) _addLines(message, info: true);
    };
    try {
      final state = AppScope.of(context);
      runner.packagesToRestore = decodePackageList(
          await state.repo.getSetting(kPipPackagesSettingKey));
    } catch (_) {
      // No saved packages / settings unavailable: restore nothing.
    }
    return runner;
  }

  // ---- Terminal host (v1.4: terminal/npm/GitHub) -------------------

  Future<void> _loadTerminalState() async {
    if (!mounted) return;
    try {
      final state = AppScope.of(context);
      if (!_isProjectMode) {
        final raw = await state.repo.getSetting('terminalExtraFiles');
        if (raw != null && raw.isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map && mounted) {
            setState(() {
              _extraFiles =
                  decoded.map((k, v) => MapEntry('$k', '$v'));
            });
          }
        }
      }
      final pid = _projectId;
      if (pid != null) {
        final raw = await state.repo.getSetting('githubLink:$pid');
        if (raw != null && raw.isNotEmpty) {
          _githubLinkCache = GithubLink.fromJson(jsonDecode(raw));
        }
      }
    } catch (_) {
      // Terminal state is best-effort; commands still work.
    }
  }


  // ---- VS Code features (v1.4.0) ------------------------------------
  // Command Palette / Quick Open, workspace Search, Outline +
  // breadcrumbs, Problems, Format. Logic: domain/vscode_features.

  /// All files search/problems/palette see: project files in
  /// project mode; every starter page + terminal extra files in
  /// playground mode.
  Map<String, String> get _searchFiles {
    if (_activeFile != null || _isProjectMode) return _currentFiles;
    return {
      'main.py': _pyController.text,
      'main.js': _jsController.text,
      'index.html': _htmlController.text,
      'style.css': _cssController.text,
      'script.js': _webJsController.text,
      'query.sql': _sqlController.text,
      'App.jsx': _reactController.text,
      'App.vue': _vueController.text,
      ..._extraFiles,
    };
  }

  String get _currentPath =>
      _activeFile?.fileName ?? _page.fileName;

  List<CodeProblem>? _problemsCache;
  int _problemsCacheKey = 0;

  List<CodeProblem> get _problems {
    final files = _searchFiles;
    var key = files.length;
    for (final e in files.entries) {
      key = Object.hash(key, e.key, e.value.length, e.value.hashCode);
    }
    if (_problemsCache == null || key != _problemsCacheKey) {
      _problemsCacheKey = key;
      _problemsCache = checkProjectProblems(files);
    }
    return _problemsCache!;
  }

  void _jumpToLine(int line, {int column = 1}) {
    final text = _controller.text;
    final start = offsetOfLine(text, line);
    final lineEnd = text.indexOf('\n', start);
    final end = lineEnd < 0 ? text.length : lineEnd;
    final cursor = (start + column - 1).clamp(start, end).toInt();
    _controller.selection = TextSelection(
      baseOffset: start,
      extentOffset: end == start ? cursor : end,
    );
  }

  /// Open [path] (from Search/Problems/palette) at [line].
  void _openFileAtLine(String path, int line, {int column = 1}) {
    // Already-open tab?
    final openIndex = _openFiles.indexWhere((f) => f.fileName == path);
    if (openIndex >= 0) {
      if (openIndex != _activeFileIndex) _activateFile(openIndex);
      _jumpToLine(line, column: column);
      return;
    }
    // Project file not open yet: open it as a tab.
    if (_isProjectMode && _projectFilesSnapshot.containsKey(path)) {
      final project = Project(
        id: _projectId,
        name: _projectName ?? 'project',
        language: _projectLanguage ?? _page.codeLanguage,
        files: Map<String, String>.from(_projectFilesSnapshot),
        updatedAt: DateTime.now(),
      );
      _openProjectFile(project, path);
      _jumpToLine(line, column: column);
      return;
    }
    // Starter page file.
    for (final lang in EditorLanguage.values) {
      if (lang.fileName == path) {
        _switchPage(lang);
        _jumpToLine(line, column: column);
        return;
      }
    }
    // Terminal extra file (vendor/, package.json in playground):
    // show it read-only-ish via snackbar path + open explorer.
    final s = AppScope.of(context).s;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(s.tr(
        '$path ကို editor tab အဖြစ် မဖွင့်နိုင်ပါ (terminal file)',
        '$path cannot open as an editor tab (terminal file)',
      )),
    ));
  }

  void _formatDocument() {
    if (!_hasActiveTab) return;
    final state = AppScope.of(context);
    final formatted = formatCode(
      _currentPath,
      _controller.text,
      tabSize: state.editorSettings.tabSize,
    );
    if (formatted == _controller.text) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(state.s.tr(
          'Format လုပ်ပြီးသားပါ (basic format)',
          'Already formatted (basic format)',
        )),
      ));
      return;
    }
    final cursor = _controller.selection.isValid
        ? _controller.selection.start
        : 0;
    final pos = lineColAt(_controller.text, cursor);
    _controller.markProgrammaticEdit();
    _controller.value = TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(
        offset: offsetOfLine(formatted, pos.line)
            .clamp(0, formatted.length)
            .toInt(),
      ),
    );
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(state.s.tr(
        'Format လုပ်ပြီးပါပြီ (basic format — undo နဲ့ ပြန်ဖျက်လို့ရပါတယ်)',
        'Formatted (basic format — undo to revert)',
      )),
    ));
  }

  Future<void> _cycleTheme() async {
    final state = AppScope.of(context);
    final themes = EditorThemeId.values;
    final next =
        themes[(themes.indexOf(state.editorSettings.theme) + 1) %
            themes.length];
    await state.setEditorSettings(
      state.editorSettings.copyWith(theme: next),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('Editor theme: ${next.label}'),
    ));
  }

  Future<void> _openSearchPanel() {
    return showSearchPanel(
      context,
      files: _searchFiles,
      onOpen: (path, line, column) =>
          _openFileAtLine(path, line, column: column),
    );
  }

  Future<void> _openOutlinePanel() {
    return showOutlinePanel(
      context,
      path: _currentPath,
      text: _controller.text,
      onJump: (line) => _jumpToLine(line),
    );
  }

  Future<void> _openProblemsPanel() {
    return showProblemsPanel(
      context,
      problems: _problems,
      onJump: (p) => _openFileAtLine(p.path, p.line, column: p.column),
    );
  }

  /// Command Palette (Ctrl+Shift+P) or Quick Open files (Ctrl+P).
  Future<void> _openCommandPalette({bool filesOnly = false}) async {
    final s = AppScope.of(context).s;
    final fileItems = [
      for (final path in (_searchFiles.keys.toList()..sort()))
        if (!path.endsWith('/.keep'))
          PaletteItem(
            id: 'open:$path',
            title: path.split('/').last,
            subtitle: path,
            keywords: 'open file $path',
          ),
    ];
    final commandItems = <PaletteItem>[
      PaletteItem(
          id: 'run',
          title: s.tr('Run / Preview', 'Run / Preview'),
          keywords: 'run preview execute'),
      PaletteItem(
          id: 'terminal',
          title: s.tr('Terminal ဖွင့်မယ်', 'Open Terminal'),
          keywords: 'terminal shell npm git pip'),
      PaletteItem(
          id: 'search',
          title: s.tr('File တွေထဲ ရှာမယ် (Search)', 'Search in Files'),
          subtitle: 'Ctrl+Shift+F',
          keywords: 'search grep find in files'),
      PaletteItem(
          id: 'outline',
          title: s.tr('Outline (symbol တွေ)', 'Outline'),
          keywords: 'outline symbols functions classes'),
      PaletteItem(
          id: 'problems',
          title: s.tr('Problems (syntax check)', 'Problems'),
          subtitle: '${_problems.length} problems',
          keywords: 'problems errors warnings diagnostics'),
      PaletteItem(
          id: 'format',
          title: s.tr('Format Document', 'Format Document'),
          subtitle: 'Shift+Alt+F',
          keywords: 'format prettier indent'),
      PaletteItem(
          id: 'find',
          title: s.tr('Find (ဒီ file ထဲ)', 'Find in File'),
          subtitle: 'Ctrl+F',
          keywords: 'find search'),
      PaletteItem(
          id: 'replace',
          title: s.tr('Replace', 'Replace'),
          subtitle: 'Ctrl+H',
          keywords: 'replace find'),
      PaletteItem(
          id: 'goToLine',
          title: s.tr('Go to Line', 'Go to Line'),
          subtitle: 'Ctrl+G',
          keywords: 'goto line jump'),
      PaletteItem(
          id: 'explorer',
          title: s.tr('File Explorer', 'File Explorer'),
          keywords: 'explorer files folders'),
      PaletteItem(
          id: 'newFile',
          title: s.tr('File အသစ် / Project အသစ်', 'New File / Project'),
          keywords: 'new file project create'),
      PaletteItem(
          id: 'save',
          title: s.tr('Save', 'Save'),
          subtitle: 'Ctrl+S',
          keywords: 'save'),
      PaletteItem(
          id: 'theme',
          title: s.tr('Editor Theme ပြောင်းမယ်', 'Change Editor Theme'),
          keywords: 'theme color dark light tokyo monokai'),
      PaletteItem(
          id: 'git',
          title: s.tr('GitHub ချိတ်မယ် / Git', 'GitHub / Git'),
          keywords: 'git github clone push pull'),
      PaletteItem(
          id: 'settings',
          title: s.tr('Settings', 'Settings'),
          keywords: 'settings preferences'),
      PaletteItem(
          id: 'lessons',
          title: s.tr('Lessons (သင်ခန်းစာတွေ)', 'Lessons'),
          keywords: 'lessons learn exercises'),
      PaletteItem(
          id: 'packages',
          title: s.tr('Python Packages (pip)', 'Python Packages (pip)'),
          keywords: 'pip packages python install'),
    ];
    final chosen = await showCommandPalette(
      context,
      items: filesOnly ? fileItems : [...commandItems, ...fileItems],
      hint: filesOnly
          ? s.tr('File နာမည် ရိုက်ပါ (Quick Open)', 'Type a file name')
          : s.tr('Command ရိုက်ပါ (Ctrl+Shift+P)', 'Type a command'),
    );
    if (chosen == null || !mounted) return;
    if (chosen.startsWith('open:')) {
      _openFileAtLine(chosen.substring(5), 1);
      return;
    }
    switch (chosen) {
      case 'run':
        if (_hasActiveTab) _run();
      case 'terminal':
        await _openTerminal();
      case 'search':
        await _openSearchPanel();
      case 'outline':
        await _openOutlinePanel();
      case 'problems':
        await _openProblemsPanel();
      case 'format':
        _formatDocument();
      case 'find':
        _openFind(replace: false);
      case 'replace':
        _openFind(replace: true);
      case 'goToLine':
        await _goToLineDialog();
      case 'explorer':
        _openExplorer();
      case 'newFile':
        await _newFile();
      case 'save':
        await _saveProject();
      case 'theme':
        await _cycleTheme();
      case 'git':
        await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const GithubScreen()),
        );
      case 'settings':
        await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const SettingsScreen()),
        );
      case 'lessons':
        await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const LearnScreen()),
        );
      case 'packages':
        _openPackages();
    }
  }

  /// Breadcrumb bar: project > folder > file > symbol (tap =
  /// outline). VS Code-style, under the tab bar.
  Widget _buildBreadcrumbs(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final cursor = _controller.selection.isValid
        ? _controller.selection.start
        : 0;
    final line = lineColAt(_controller.text, cursor).line;
    final symbol =
        symbolAtLine(outlineSymbols(_currentPath, _controller.text), line);
    final segments = breadcrumbsFor(_currentPath, symbol: symbol?.name);
    final projectName = _activeFile?.projectName ?? _projectName;
    return InkWell(
      onTap: _openOutlinePanel,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              if (projectName != null) ...[
                Icon(Icons.folder_outlined,
                    size: 14, color: scheme.onSurfaceVariant),
                const SizedBox(width: 4),
                Text(projectName,
                    style: TextStyle(
                        fontSize: 12, color: scheme.onSurfaceVariant)),
                Text('  ›  ',
                    style: TextStyle(
                        fontSize: 12, color: scheme.onSurfaceVariant)),
              ],
              for (var i = 0; i < segments.length; i++) ...[
                if (i > 0)
                  Text('  ›  ',
                      style: TextStyle(
                          fontSize: 12, color: scheme.onSurfaceVariant)),
                Text(
                  segments[i],
                  style: TextStyle(
                    fontSize: 12,
                    fontFamily: i == segments.length - 1 &&
                            symbol != null
                        ? null
                        : 'monospace',
                    fontWeight: i == segments.length - 1
                        ? FontWeight.w600
                        : FontWeight.w400,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(width: 6),
              Icon(Icons.account_tree_outlined,
                  size: 14, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openTerminal() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => TerminalScreen(host: this)),
    );
    if (mounted) setState(() {});
  }

  @override
  Map<String, String> get files => _currentFiles;

  @override
  String get projectName =>
      _activeFile?.projectName ?? _projectName ?? 'playground';

  @override
  int? get projectId => _activeFile?.projectId ?? _projectId;

  /// Terminal `npm run dev` on this project: close the terminal
  /// (top route) and open the Preview result page. Honest: this
  /// is the in-app preview, not a Vite dev server (no Node).
  @override
  void openPreview() {
    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) navigator.pop();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _hasActiveTab) _run();
    });
  }

  @override
  GithubLink? get githubLink => _githubLinkCache;

  @override
  Future<void> setGithubLink(GithubLink? link) async {
    _githubLinkCache = link;
    final pid = projectId;
    if (pid != null && mounted) {
      await AppScope.of(context).repo.setSetting(
            'githubLink:$pid',
            link == null ? '' : jsonEncode(link.toJson()),
          );
    }
  }

  Future<void> _persistProjectFiles(Map<String, String> files) async {
    final state = AppScope.of(context);
    final file = _activeFile;
    final pid = file?.projectId ?? _projectId;
    if (pid == null) return;
    await state.repo.saveProject(Project(
      id: pid,
      name: file?.projectName ?? _projectName ?? 'project',
      language: file?.projectLanguage ??
          _projectLanguage ??
          _page.codeLanguage,
      files: files,
      updatedAt: DateTime.now(),
    ));
    if (!mounted) return;
    setState(() {
      _projectFilesSnapshot = Map<String, String>.from(files);
      for (final open in _openFiles) {
        if (open.projectId == pid) {
          open.projectFiles = Map<String, String>.from(files);
        }
      }
    });
  }

  @override
  Future<void> writeFiles(Map<String, String> updates,
      {List<String> deletes = const []}) async {
    if (projectId != null) {
      final files = Map<String, String>.from(_currentFiles)
        ..addAll(updates);
      for (final d in deletes) {
        files.remove(d);
      }
      await _persistProjectFiles(files);
      // Refresh open tabs whose file was rewritten externally
      // (npm install -> package.json, Smith v1.3.1): without this
      // the tab kept showing the old text and the next
      // save/autosave silently reverted the update, because
      // _currentFiles overlays open-tab text on project files.
      if (!mounted) return;
      setState(() {
        for (final open in _openFiles) {
          final text = updates[open.fileName];
          if (text != null && open.controller.text != text) {
            final sel = open.controller.selection;
            open.controller.markProgrammaticEdit();
            open.controller.value = TextEditingValue(
              text: text,
              selection: TextSelection.collapsed(
                offset: sel.isValid
                    ? sel.start.clamp(0, text.length).toInt()
                    : 0,
              ),
            );
            open.savedText = text;
          }
        }
      });
    } else {
      setState(() {
        _extraFiles = {..._extraFiles, ...updates};
        for (final d in deletes) {
          _extraFiles.remove(d);
        }
      });
      if (mounted) {
        await AppScope.of(context)
            .repo
            .setSetting('terminalExtraFiles', jsonEncode(_extraFiles));
      }
    }
  }

  @override
  Future<void> replaceFiles(Map<String, String> files) async {
    if (projectId != null) {
      await _persistProjectFiles(files);
      // Refresh open tab contents from pulled files.
      if (!mounted) return;
      setState(() {
        for (final open in _openFiles) {
          final text = files[open.fileName];
          if (text != null) {
            open.controller.text = text;
            open.savedText = text;
          }
        }
      });
    } else {
      await writeFiles(files);
    }
  }

  @override
  Future<List<String>> pipInstall(String spec) async {
    final runner = await _ensurePyRunner();
    if (!mounted) return const [];
    final state = AppScope.of(context);
    final result = await runner.installPackage(spec);
    if (result.ok) {
      final saved = decodePackageList(
          await state.repo.getSetting(kPipPackagesSettingKey));
      final updated = upsertPackageSpec(saved, spec);
      await state.repo
          .setSetting(kPipPackagesSettingKey, encodePackageList(updated));
      runner.packagesToRestore = updated;
      return [
        '✓ $spec install ပြီးပါပြီ — import ${packageNameOf(spec).replaceAll('-', '_')}',
      ];
    }
    final explained = explainPipError(result.error);
    return [
      '✗ $spec install မရပါ',
      if (explained.isNotEmpty) explained,
      result.error,
    ];
  }

  @override
  Future<List<String>> pipList() async {
    final runner = await _ensurePyRunner();
    final installed = await runner.listPackages();
    if (installed.isEmpty) {
      return ['(pip package မရှိသေးပါ — pip install <pkg>)'];
    }
    return [for (final p in installed) '$p'];
  }

  @override
  Future<List<String>> runFile(String path) async {
    if (path.isEmpty) {
      // Run current tab: close terminal is caller's job; here we
      // execute and report where output went.
      unawaited(_executeRun());
      return ['▶ လက်ရှိ file run နေပါတယ် — editor result မှာ ကြည့်ပါ'];
    }
    final content = _currentFiles[path];
    if (content == null) return ['file မတွေ့ပါ: $path'];
    if (path.endsWith('.html') ||
        path.endsWith('.jsx') ||
        path.endsWith('.vue')) {
      unawaited(_executeRun());
      return ['▶ Preview ဖွင့်နေပါတယ် — editor ကို ပြန်သွားကြည့်ပါ'];
    }
    if (!mounted) return const [];
    final state = AppScope.of(context);
    final CodeRunner runner;
    final String code;
    if (path.endsWith('.py')) {
      runner = await _ensurePyRunner();
      code = content;
    } else {
      _jsRunner ??= JsRunner(_jsHost);
      runner = _jsRunner!;
      code = applyNpmImports(content, npmVendorBundles(_currentFiles));
    }
    final lines = <String>[];
    await for (final event in runner.run(
      code,
      timeout: Duration(seconds: state.timeoutSeconds),
      stdin: const [],
    )) {
      switch (event.kind) {
        case RunEventKind.stdout:
        case RunEventKind.stderr:
        case RunEventKind.info:
          lines.addAll(event.text.split('\n'));
        case RunEventKind.inputRequest:
          lines.add('(input လိုပါတယ်: ${event.prompt ?? ''} — '
              'editor Run ကနေ input ပေးပါ)');
          return lines;
        case RunEventKind.clear:
          lines.clear();
        case RunEventKind.done:
          lines.add('[exit ${event.exitCode ?? 0}]');
      }
    }
    return lines;
  }

  Future<void> _openPackages() async {
    final runner = await _ensurePyRunner();
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PackagesScreen(runner: runner),
      ),
    );
  }

  /// React/Vue preview: load bundled framework builds from assets
  /// (offline, no CDN), build the document, show it. Vite projects
  /// preview src/App.jsx here too — no dev server on phone.
  Future<void> _runFrameworkPreview({bool keepInputs = false}) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _hasRun = true;
      _showPreview = true;
      _previewVersion++;
      if (!keepInputs) _previewInputs = [];
      _waitingPreviewInput = false;
      _lines.clear();
      _lastStderr = '';
      _frameworkDocument = null;
    });
    try {
      final files = _currentFiles;
      // Vite project file set (npm create vite / template): entry
      // detection incl. App.tsx + vanilla src/main.js lives in
      // vite_preview.dart, shared with terminal `npm run build`.
      final viteDocument = await buildViteDocument(
        files,
        dialogInputs: _previewInputs,
      );
      if (viteDocument != null) {
        if (!mounted) return;
        setState(() => _frameworkDocument = viteDocument);
        return;
      }
      // Starter page: entry component is the editor text.
      final isVue = _page == EditorLanguage.vue ||
          _activeFile?.projectLanguage == CodeLanguage.vue;
      final code = _controller.text;
      // Companion CSS from the project (Vite src/index.css etc.).
      final css = inlineAssetReferences(
        [
          files['src/index.css'] ?? '',
          files['src/App.css'] ?? '',
          files['style.css'] ?? '',
        ].where((c) => c.isNotEmpty).join('\n'),
        files,
      );
      final String document;
      if (!isVue) {
        _reactJsFuture ??= rootBundle
            .loadString('assets/framework/react.production.min.js');
        _reactDomJsFuture ??= rootBundle
            .loadString('assets/framework/react-dom.production.min.js');
        document = buildReactDocument(
          code: inlineAssetReferences(code, files),
          reactJs: await _reactJsFuture!,
          reactDomJs: await _reactDomJsFuture!,
          css: css,
          dialogInputs: _previewInputs,
          npmBundles: npmVendorBundles(files),
        );
      } else {
        _vueJsFuture ??=
            rootBundle.loadString('assets/framework/vue.global.prod.js');
        document = buildVueDocument(
          code: inlineAssetReferences(code, files),
          vueJs: await _vueJsFuture!,
          css: css,
          dialogInputs: _previewInputs,
          npmBundles: npmVendorBundles(files),
        );
      }
      if (!mounted) return;
      setState(() => _frameworkDocument = document);
    } catch (e) {
      if (!mounted) return;
      _addLines('Preview error: $e', error: true);
    }
  }

  /// Pressing Run/Preview executes and opens the full-screen
  /// result page (Smith, 2026-12-24). Re-run from the result page
  /// executes again without pushing a second page.
  void _run() {
    if (!_hasActiveTab) return;
    unawaited(_executeRun());
    _openResultPage();
  }

  Future<void> _openResultPage() async {
    if (_resultPageOpen || !mounted) return;
    _resultPageOpen = true;
    final s = AppScope.of(context).s;
    final file = _activeFile;
    final title = _isPreviewPage
        ? '${s.preview} · ${file?.fileName ?? _page.fileName}'
        : '${s.output} · ${file?.fileName ?? _page.fileName}';
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RunResultScreen(
          title: title,
          listenable: _resultTick,
          bodyBuilder: _buildResultBody,
          isRunning: () => _running || _sqlRunning,
          onRerun: _run,
          onStop: () => unawaited(_stop()),
          onCopy: () => unawaited(_copyOutput()),
          onClear: _clearOutput,
        ),
      ),
    );
    _resultPageOpen = false;
    if (mounted) setState(() {});
  }

  Future<void> _copyOutput() async {
    final s = AppScope.of(context).s;
    await Clipboard.setData(ClipboardData(text: _outputText));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.tr('ကူးပြီးပါပြီ', 'Output copied'))),
      );
    }
  }

  void _clearOutput() {
    setState(() {
      _lines.clear();
      _sqlResult = null;
      _lastStderr = '';
      _lastErrorType = null;
      _lastErrorLine = null;
    });
  }

  Future<void> _executeRun() async {
    if (!_hasActiveTab) return;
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
    if (_isFrameworkPage) {
      await _runFrameworkPreview();
      return;
    }
    if (_running) return;
    final code = _page == EditorLanguage.javascript
        ? applyNpmImports(_controller.text, npmVendorBundles(_currentFiles))
        : _controller.text;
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
      runner = await _ensurePyRunner();
      if (!mounted) return;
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
      if (_isFrameworkPage) _runFrameworkPreview(keepInputs: true);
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
    if (_isFrameworkPage) _runFrameworkPreview(keepInputs: true);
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
    } catch (e) {
      if (!mounted) return;
      setState(() => _lastStderr = '$e');
    } finally {
      if (mounted) setState(() => _sqlRunning = false);
    }
  }

  /// Save the active document. An open project file saves its
  /// whole project; a starter page saves as before (name dialog on
  /// first save). [silent] is auto-save: no dialog, no snackbar,
  /// and nothing happens when there is no project to save into yet.
  Future<void> _saveProject({bool silent = false}) async {
    if (!_hasActiveTab) return;
    final state = AppScope.of(context);
    final s = state.s;
    final file = _activeFile;
    if (file != null) {
      final files = _currentFiles;
      await state.repo.saveProject(Project(
        id: file.projectId,
        name: file.projectName,
        language: file.projectLanguage,
        files: files,
        updatedAt: DateTime.now(),
      ));
      if (!mounted) return;
      setState(() {
        for (final open in _openFiles) {
          if (open.projectId == file.projectId) {
            open.savedText = open.controller.text;
            open.projectFiles = Map<String, String>.from(files);
          }
        }
        if (file.projectId == _projectId) {
          _projectFilesSnapshot = Map<String, String>.from(files);
        }
      });
      if (!silent) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(s.saved)));
      }
      return;
    }
    // Auto-save must never write a different starter page over
    // the opened project (manual save keeps the old behaviour:
    // the user explicitly pressed it on that page).
    if (silent &&
        _projectLanguage != null &&
        _page.codeLanguage != _projectLanguage) {
      return;
    }
    var name = _projectName;
    if (_projectId == null) {
      if (silent) return;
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
      _projectLanguage = _page.codeLanguage;
      // The saved page (and its web companions) are clean now.
      _savedStarterText[_page] = _controllerFor(_page).text;
      if (_isWebPage) {
        _savedStarterText[EditorLanguage.html] = _htmlController.text;
        _savedStarterText[EditorLanguage.css] = _cssController.text;
        _savedStarterText[EditorLanguage.webJavascript] =
            _webJsController.text;
      }
    });
    if (!silent) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(s.saved)));
    }
  }

  /// Debounced auto-save (2s after the last edit) when enabled in
  /// editor settings and the active document is dirty.
  void _scheduleAutoSave() {
    _autoSaveTimer?.cancel();
    if (!mounted) return;
    final settings = AppScope.of(context).editorSettings;
    if (!settings.autoSave || !_activeDirty) return;
    _autoSaveTimer = Timer(const Duration(seconds: 2), () {
      if (mounted && _activeDirty) _saveProject(silent: true);
    });
  }

  // ---- Session restore ----------------------------------------------
  // Persisted (home playground only) in the settings table as JSON:
  // open file tabs (project id + file name + cursor), the active
  // tab, and the starter page + its cursor. Best-effort: any bad
  // or stale data is ignored.

  void _scheduleSessionPersist() {
    if (!_ownsSession || !mounted) return;
    _sessionTimer?.cancel();
    _sessionTimer = Timer(const Duration(milliseconds: 800), () {
      if (mounted) _persistSession();
    });
  }

  Future<void> _persistSession() async {
    try {
      final state = AppScope.of(context);
      final active = _activeFile;
      final data = <String, Object?>{
        'files': [
          for (final f in _openFiles)
            {
              'projectId': f.projectId,
              'fileName': f.fileName,
              'cursor': f.controller.selection.isValid
                  ? f.controller.selection.start
                  : 0,
            },
        ],
        'activeFile': active?.key,
        'openStarters': [
          for (final lang in EditorLanguage.values)
            if (_openStarterPages.contains(lang)) lang.name,
        ],
        'activeIsStarter': _activeIsStarter,
        'page': _page.name,
        'pageCursor': _controllerFor(_page).selection.isValid
            ? _controllerFor(_page).selection.start
            : 0,
      };
      await state.repo
          .setSetting('playgroundSession', jsonEncode(data));
    } catch (e) {
      debugPrint('Mm Code: could not persist session: $e');
    }
  }

  Future<void> _restoreSession() async {
    try {
      final state = AppScope.of(context);
      final raw = await state.repo.getSetting('playgroundSession');
      if (raw == null || raw.isEmpty || !mounted) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final projects = await state.repo.listProjects();
      if (!mounted) return;
      final byId = {for (final p in projects) p.id: p};

      // Closed starter tabs stay closed across restarts (v1.3.0);
      // older sessions without the key keep all starters open.
      final openStarters = decoded['openStarters'];
      if (openStarters is List) {
        setState(() {
          _openStarterPages
            ..clear()
            ..addAll(EditorLanguage.values.where(
              (lang) => openStarters.contains(lang.name),
            ));
        });
      }
      final files = decoded['files'];
      if (files is List) {
        for (final entry in files) {
          if (entry is! Map) continue;
          final project = byId[(entry['projectId'] as num?)?.toInt()];
          final fileName = entry['fileName'] as String?;
          if (project == null || fileName == null) continue;
          if (!project.files.containsKey(fileName)) continue;
          _openProjectFile(
            project,
            fileName,
            cursor: (entry['cursor'] as num?)?.toInt(),
          );
        }
      }
      final activeKey = decoded['activeFile'] as String?;
      final activeIndex =
          _openFiles.indexWhere((f) => f.key == activeKey);
      if (activeIndex >= 0) {
        _activateFile(activeIndex);
      } else if (decoded['activeIsStarter'] == false &&
          openStarters is List) {
        // No tab was active (empty state) when the session saved.
        setState(() {
          _activeFileIndex = -1;
          _activeIsStarter = false;
        });
      } else {
        final pageName = decoded['page'] as String?;
        for (final lang in EditorLanguage.values) {
          if (lang.name == pageName) {
            _switchPage(lang);
            final cursor =
                (decoded['pageCursor'] as num?)?.toInt() ?? 0;
            final c = _controllerFor(lang);
            c.selection = TextSelection.collapsed(
              offset: cursor.clamp(0, c.text.length).toInt(),
            );
            break;
          }
        }
      }
    } catch (e) {
      debugPrint('Mm Code: could not restore session: $e');
    }
  }

  Future<void> _export() async {
    final state = AppScope.of(context);
    final s = state.s;
    try {
      final baseName =
          (_activeFile?.projectName ?? _projectName ?? 'mm-code')
              .replaceAll(
        RegExp(r'[^\w\- ]'),
        '',
      );
      if (_isPreviewPage || _currentFiles.length > 1) {
        final location = await getSaveLocation(
          acceptedTypeGroups: const [
            XTypeGroup(label: 'ZIP', extensions: ['zip']),
          ],
          suggestedName: '$baseName.zip',
        );
        if (location == null) return;
        await File(location.path)
            .writeAsBytes(buildProjectZip(_currentFiles));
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
    if (_isPreviewPage || _currentFiles.length > 1) {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/mm-code-project.zip');
      await file.writeAsBytes(buildProjectZip(_currentFiles));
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
    // Open the new file as its own tab (web trio siblings reopen
    // from the + menu/explorer). Starter pages are untouched, so
    // no unrelated code is overwritten or shown as the new file.
    final fileName = switch (chosen) {
      EditorLanguage.python => 'main.py',
      EditorLanguage.javascript => 'main.js',
      EditorLanguage.sql => 'query.sql',
      EditorLanguage.html => 'index.html',
      EditorLanguage.css => 'style.css',
      EditorLanguage.webJavascript => 'script.js',
      EditorLanguage.react => 'App.jsx',
      EditorLanguage.vue => 'App.vue',
    };
    _openProjectFile(project.copyWith(id: id), fileName);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(s.saved)));
  }

  /// Editor area: single pane, or split (right on wide screens,
  /// stacked on phones) with a file picker + close in the second
  /// pane's header. Extension toggles (snippets/highlight/theme
  /// fallback) apply to both panes.
  Widget _buildEditorArea(BuildContext context, AppState state) {
    final settings = state.effectiveSettings;
    Widget editorFor(
      CodeEditingController controller,
      EditorLanguage language,
      String keyId, {
      required bool secondary,
    }) {
      return CodeEditor(
        key: ValueKey('editor-$keyId'),
        controller: controller,
        fontSize: settings.fontSize,
        settings: settings,
        onCommand: _onEditorCommand,
        readOnly: false,
        enableSnippets:
            snippetsEnabled(state.disabledExtensions, language),
        enableHighlight:
            languageSupportEnabled(state.disabledExtensions, language),
        syncExternalSelection: !secondary,
        onFocusGained: secondary ? _activateSplitPane : null,
        onChanged: (_) {
          // Editing hides output/preview again; it reappears only
          // when Run/Preview is pressed.
          if (_hasRun && !_running && !_sqlRunning && mounted) {
            setState(_hideOutput);
          }
        },
      );
    }

    final primary = editorFor(
      _controller,
      _page,
      _activeFile?.key ?? 'page-${_page.name}',
      secondary: false,
    );
    final splitId = _splitTabId;
    if (splitId == null) return primary;
    final splitDoc = _tabDocument(splitId);
    if (splitDoc == null) return primary;
    final (splitController, splitLanguage, splitLabel) = splitDoc;
    final s = state.s;
    final scheme = Theme.of(context).colorScheme;
    final secondaryPane = Column(
      children: [
        Container(
          height: 36,
          color: scheme.surfaceContainerHighest,
          padding: const EdgeInsets.only(left: 10, right: 2),
          child: Row(
            children: [
              const Icon(Icons.vertical_split_outlined, size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: DropdownButton<String>(
                  value: _tabIds.contains(splitId) ? splitId : null,
                  isExpanded: true,
                  underline: const SizedBox.shrink(),
                  hint: Text(splitLabel),
                  items: [
                    for (final id in _tabIds)
                      if (_tabDocument(id) != null)
                        DropdownMenuItem<String>(
                          value: id,
                          child: Text(
                            _tabDocument(id)!.$3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 13,
                            ),
                          ),
                        ),
                  ],
                  onChanged: (id) {
                    if (id != null) {
                      setState(() => _splitTabId = id);
                    }
                  },
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, size: 18),
                tooltip: s.tr('Split ပိတ်မယ်', 'Close split'),
                onPressed: () => setState(() => _splitTabId = null),
              ),
            ],
          ),
        ),
        Expanded(
          child: editorFor(
            splitController,
            splitLanguage,
            'split-$splitId',
            secondary: true,
          ),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 700) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: primary),
              VerticalDivider(
                  width: 1, color: scheme.outlineVariant),
              Expanded(child: secondaryPane),
            ],
          );
        }
        return Column(
          children: [
            Expanded(child: primary),
            Divider(height: 1, color: scheme.outlineVariant),
            Expanded(child: secondaryPane),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final busy = _running || _sqlRunning;
    // Keep the result page (if open) in sync with run state.
    if (_resultPageOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _resultPageOpen) _resultTick.value++;
      });
    }
    return Scaffold(
      key: _scaffoldKey,
      // Inner scaffold handles the keyboard inset; HomeShell's outer
      // scaffold has resizeToAvoidBottomInset: false so the inset is
      // not applied twice (which squeezed the editor to nothing).
      resizeToAvoidBottomInset: true,
      endDrawer: _buildExplorer(context),
      appBar: AppBar(
        title: Text(
          _activeFile?.projectName ?? _projectName ?? s.playground,
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.keyboard_command_key),
            tooltip: s.tr(
                'Command Palette (Ctrl+Shift+P)', 'Command Palette'),
            onPressed: () => _openCommandPalette(),
          ),
          IconButton(
            icon: Icon(_splitTabId == null
                ? Icons.vertical_split_outlined
                : Icons.vertical_split),
            tooltip: s.tr('Split editor', 'Split editor'),
            onPressed: _hasActiveTab ? _toggleSplit : null,
          ),
          IconButton(
            icon: const Icon(Icons.account_tree_outlined),
            tooltip: s.tr('Source Control (Git)', 'Source Control'),
            onPressed: _openGitPanel,
          ),
          IconButton(
            icon: const Icon(Icons.terminal),
            tooltip: 'Terminal',
            onPressed: _openTerminal,
          ),
          IconButton(
            icon: const Icon(Icons.note_add_outlined),
            tooltip: s.newProject,
            onPressed: busy ? null : _newFile,
          ),
          IconButton(
            icon: const Icon(Icons.save_outlined),
            tooltip: s.save,
            onPressed: _hasActiveTab ? () => _saveProject() : null,
          ),
          _buildMenu(context),
        ],
      ),
      body: Focus(
        // Screen-level shortcuts (hardware keyboard). The editor's
        // own focus node gets first chance and reports the same
        // actions through onCommand; events it handles never reach
        // here, so nothing runs twice.
        canRequestFocus: false,
        onKeyEvent: _onScreenKey,
        child: Column(
        children: [
          // Hidden runtime hosts (JS + Python run inside these).
          WebViewHost(controller: _jsHost, visible: false),
          WebViewHost(controller: _pyHost, visible: false),
          // VS Code-style file tabs: one page per language. Switching
          // tab switches page — only that language's file, Run and
          // output are shown (Smith, 2026-12-24).
          _buildTabBar(context, busy),
          if (_hasActiveTab) _buildBreadcrumbs(context),
          // No tab open (all closed): empty state with reopen
          // choices instead of a hidden document's editor.
          if (!_hasActiveTab)
            Expanded(child: _buildEmptyTabs(context, busy))
          else ...[
          if (_findVisible) _buildFindBar(context),
          if (_page == EditorLanguage.python)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      s.pythonNote,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: busy ? null : _openPackages,
                    icon: const Icon(Icons.inventory_2_outlined, size: 18),
                    label: Text(s.tr('Packages (pip)', 'Packages (pip)')),
                  ),
                ],
              ),
            ),
          if (_isFrameworkPage)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _page == EditorLanguage.react
                      ? s.tr(
                          'React 18 (bundled) — JSX ရေးပြီး Preview နှိပ်ပါ။ Preview code က internet သုံးလို့ရပါတယ် (API ခေါ်တာ၊ ပုံအဝေးက တင်တာ)။ Vite project ဆိုရင် src/App.jsx ကို ဒီ pipeline နဲ့ပဲ ပြပါတယ် (dev server ဖုန်းမှာ မရပါ)။',
                          'React 18 (bundled) — write JSX, tap Preview. Preview code can use the internet (API calls, remote images). Vite projects preview src/App.jsx here (no dev server on phone).')
                      : s.tr(
                          'Vue 3 (bundled) — createApp သို့မဟုတ် SFC ရေးပြီး Preview နှိပ်ပါ။ Preview code က internet သုံးလို့ရပါတယ် (API ခေါ်တာ၊ ပုံအဝေးက တင်တာ)။',
                          'Vue 3 (bundled) — write createApp or an SFC, tap Preview. Preview code can use the internet (API calls, remote images).'),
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
              child: _buildEditorArea(context, state),
            ),
          ),
          SymbolRow(
            controller: _controller,
            tabSize: state.editorSettings.tabSize,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              children: [
                FilledButton.icon(
                  onPressed: busy ? null : _run,
                  icon: Icon(
                    _isPreviewPage
                        ? Icons.visibility_outlined
                        : Icons.play_arrow,
                  ),
                  label: Text(_isPreviewPage ? s.preview : s.run),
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
          // Mini result status only — the full output/preview lives
          // on the result page (Run opens it; tap here to reopen).
          if (_hasRun)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Row(
                children: [
                  Icon(
                    _running || _sqlRunning
                        ? Icons.hourglass_top_outlined
                        : _waitingInput || _waitingPreviewInput
                            ? Icons.keyboard_outlined
                            : Icons.check_circle_outline,
                    size: 18,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _running || _sqlRunning
                          ? s.tr('Run နေပါတယ်…', 'Running…')
                          : _waitingInput || _waitingPreviewInput
                              ? s.tr('Input စောင့်နေပါတယ်',
                                  'Waiting for input')
                              : s.tr('Result အဆင်သင့်ပါ',
                                  'Result ready'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _openResultPage,
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: Text(s.tr('Result ကြည့်မယ်', 'View result')),
                  ),
                ],
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Text(
                _isPreviewPage
                    ? s.tr('Preview နှိပ်ရင် result page ပွင့်မယ်',
                        'Press Preview to open the result page')
                    : s.tr('Run နှိပ်ရင် result page ပွင့်မယ်',
                        'Press Run to open the result page'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color:
                          Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ),
          _buildStatusBar(context),
          ],
        ],
        ),
      ),
    );
  }

  // ---- Editor commands / shortcuts ----------------------------------
  // CodeEditor reports Ctrl+S/F/H/G, comment, duplicate/delete line
  // and fold through onCommand; the screen owns the behaviour
  // (save/find/go-to-line need screen state). Comment/duplicate/
  // delete are applied here so the phone menu can use them too.

  void _onEditorCommand(EditorCommand command) {
    switch (command) {
      case EditorCommand.commandPalette:
        _openCommandPalette();
        break;
      case EditorCommand.quickOpen:
        _openCommandPalette(filesOnly: true);
        break;
      case EditorCommand.searchFiles:
        _openSearchPanel();
        break;
      case EditorCommand.formatDocument:
        _formatDocument();
        break;
      default:
        break;
    }
    if (!_hasActiveTab) return;
    switch (command) {
      case EditorCommand.save:
        _saveProject();
        break;
      case EditorCommand.find:
        _openFind(replace: false);
        break;
      case EditorCommand.replace:
        _openFind(replace: true);
        break;
      case EditorCommand.goToLine:
        _goToLineDialog();
        break;
      case EditorCommand.comment:
        _toggleComment();
        break;
      case EditorCommand.duplicateLine:
        _duplicateLine();
        break;
      case EditorCommand.deleteLine:
        _deleteLine();
        break;
      case EditorCommand.commandPalette:
      case EditorCommand.quickOpen:
      case EditorCommand.searchFiles:
      case EditorCommand.formatDocument:
        break; // handled above
      case EditorCommand.foldToggle:
        // Handled inside CodeEditor (fold projection, v1.4.0);
        // it never forwards this command.
        break;
    }
  }

  KeyEventResult _onScreenKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance.logicalKeysPressed;
    final mod = keys.contains(LogicalKeyboardKey.controlLeft) ||
        keys.contains(LogicalKeyboardKey.controlRight) ||
        keys.contains(LogicalKeyboardKey.metaLeft) ||
        keys.contains(LogicalKeyboardKey.metaRight);
    final shift = keys.contains(LogicalKeyboardKey.shiftLeft) ||
        keys.contains(LogicalKeyboardKey.shiftRight);
    if (mod && event.logicalKey == LogicalKeyboardKey.keyP) {
      _openCommandPalette(filesOnly: !shift);
      return KeyEventResult.handled;
    }
    if (mod && shift && event.logicalKey == LogicalKeyboardKey.keyF) {
      _openSearchPanel();
      return KeyEventResult.handled;
    }
    if (!_hasActiveTab) return KeyEventResult.ignored;
    if (!mod) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.keyS:
        _saveProject();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyF:
        _openFind(replace: false);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyH:
        _openFind(replace: true);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyG:
        _goToLineDialog();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.slash:
        _toggleComment();
        return KeyEventResult.handled;
      default:
        return KeyEventResult.ignored;
    }
  }

  /// Phone menu: everything a keyboard shortcut does, plus
  /// export/share (moved here so the app bar fits a phone).
  Widget _buildMenu(BuildContext context) {
    final s = AppScope.of(context).s;
    PopupMenuItem<String> item(
      String value,
      IconData icon,
      String label,
    ) {
      return PopupMenuItem<String>(
        value: value,
        child: Row(
          children: [
            Icon(icon, size: 20),
            const SizedBox(width: 12),
            Text(label),
          ],
        ),
      );
    }

    return PopupMenuButton<String>(
      enabled: _hasActiveTab,
      tooltip: s.tr('မီနူး', 'Menu'),
      onSelected: (value) {
        switch (value) {
          case 'explorer':
            _openExplorer();
            break;
          case 'find':
            _openFind(replace: false);
            break;
          case 'replace':
            _openFind(replace: true);
            break;
          case 'goToLine':
            _goToLineDialog();
            break;
          case 'comment':
            _toggleComment();
            break;
          case 'duplicateLine':
            _duplicateLine();
            break;
          case 'deleteLine':
            _deleteLine();
            break;
          case 'palette':
            _openCommandPalette();
            break;
          case 'searchFiles':
            _openSearchPanel();
            break;
          case 'outline':
            _openOutlinePanel();
            break;
          case 'problems':
            _openProblemsPanel();
            break;
          case 'format':
            _formatDocument();
            break;
          case 'split':
            _toggleSplit();
            break;
          case 'gitPanel':
            _openGitPanel();
            break;
          case 'extensions':
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const ExtensionsScreen(),
              ),
            );
            break;
          case 'export':
            _export();
            break;
          case 'share':
            _share();
            break;
        }
      },
      itemBuilder: (ctx) => [
        item('palette', Icons.keyboard_command_key,
            s.tr('Command Palette', 'Command Palette')),
        item('searchFiles', Icons.search,
            s.tr('Search in Files', 'Search in Files')),
        item('outline', Icons.account_tree_outlined,
            s.tr('Outline', 'Outline')),
        item('problems', Icons.error_outline,
            s.tr('Problems (${_problems.length})',
                'Problems (${_problems.length})')),
        item('format', Icons.format_align_left,
            s.tr('Format Document', 'Format Document')),
        item(
            'split',
            Icons.vertical_split_outlined,
            _splitTabId == null
                ? s.tr('Split editor ဖွင့်မယ်', 'Split editor')
                : s.tr('Split ပိတ်မယ်', 'Close split')),
        item('gitPanel', Icons.account_tree_outlined,
            s.tr('Source Control (Git)', 'Source Control')),
        item('extensions', Icons.extension_outlined,
            s.tr('Extensions', 'Extensions')),
        item('explorer', Icons.folder_open_outlined,
            s.tr('File explorer', 'File explorer')),
        item('find', Icons.search, s.tr('ရှာမယ် (Find)', 'Find')),
        item('replace', Icons.find_replace,
            s.tr('ရှာပြီး လဲမယ် (Replace)', 'Replace')),
        item('goToLine', Icons.pin_outlined,
            s.tr('Line နံပါတ်သို့ သွားမယ်', 'Go to line')),
        const PopupMenuItem<String>(
          enabled: false,
          height: 8,
          child: Divider(height: 8),
        ),
        item('comment', Icons.code,
            s.tr('Comment ဖွင့်/ပိတ်', 'Toggle comment')),
        item('duplicateLine', Icons.copy_all_outlined,
            s.tr('Line ပွားမယ်', 'Duplicate line')),
        item('deleteLine', Icons.delete_outline,
            s.tr('Line ဖျက်မယ်', 'Delete line')),
        const PopupMenuItem<String>(
          enabled: false,
          height: 8,
          child: Divider(height: 8),
        ),
        item('export', Icons.file_download_outlined, s.export),
        item('share', Icons.share_outlined, s.share),
      ],
    );
  }

  void _openExplorer() {
    // Refresh the listing each time the drawer is opened; the
    // future is cached so rebuilds (every keystroke) do not
    // re-query the database.
    setState(() {
      _explorerFuture = AppScope.of(context).repo.listProjects();
    });
    _scaffoldKey.currentState?.openEndDrawer();
  }

  // ---- File / folder / asset operations (v1.3.0) -------------------
  // Smith: create new files, reopen folders, add images/fonts.
  // Folders are path prefixes in the project files map; assets are
  // data URIs in the same map (domain/project_assets.dart).

  /// [project] with its current in-memory files (open-tab edits and
  /// the project-mode snapshot included).
  Project _projectWithCurrentFiles(Project project) {
    Map<String, String> files;
    if (_isProjectMode && project.id == _projectId) {
      files = Map<String, String>.from(_projectFilesSnapshot);
    } else {
      files = Map<String, String>.from(project.files);
    }
    for (final open in _openFiles) {
      if (open.projectId == project.id) {
        files.addAll(open.projectFiles);
        files[open.fileName] = open.controller.text;
      }
    }
    return project.copyWith(files: files);
  }

  /// Persist [newFiles] for [project] and sync open tabs/snapshot.
  /// [renames] maps old tab paths to new ones (file/folder rename).
  Future<void> _applyProjectFiles(
    Project project,
    Map<String, String> newFiles, {
    Map<String, String> renames = const {},
  }) async {
    final state = AppScope.of(context);
    await state.repo.saveProject(Project(
      id: project.id,
      name: project.name,
      language: project.language,
      files: newFiles,
      updatedAt: DateTime.now(),
    ));
    if (!mounted) return;
    setState(() {
      if (project.id == _projectId) {
        _projectFilesSnapshot = Map<String, String>.from(newFiles);
      }
      // Rename open tabs first so they survive the removal pass.
      for (final open in _openFiles) {
        if (open.projectId != project.id) continue;
        final renamed = renames[open.fileName];
        if (renamed != null) {
          open.fileName = renamed;
          open.language =
              renamed == 'script.js' &&
                      project.language == CodeLanguage.html
                  ? EditorLanguage.webJavascript
                  : editorLanguageForFile(renamed);
          open.controller.language = open.language;
          if (identical(open, _activeFile)) _page = open.language;
        }
        open.projectFiles = Map<String, String>.from(newFiles);
      }
      // Close tabs whose file was deleted.
      final removedIds = <String>{
        for (final open in _openFiles)
          if (open.projectId == project.id &&
              !newFiles.containsKey(open.fileName))
            fileTabId(open.projectId, open.fileName),
      };
      if (removedIds.isNotEmpty) {
        final tabIds = _tabIds;
        String? nextId = _activeTabId;
        if (nextId != null && removedIds.contains(nextId)) {
          final index = tabIds.indexOf(nextId);
          nextId = null;
          for (int i = index + 1; i < tabIds.length; i++) {
            if (!removedIds.contains(tabIds[i])) {
              nextId = tabIds[i];
              break;
            }
          }
          if (nextId == null) {
            for (int i = index - 1; i >= 0; i--) {
              if (!removedIds.contains(tabIds[i])) {
                nextId = tabIds[i];
                break;
              }
            }
          }
          _hideOutput();
        }
        for (final open in _openFiles.where(
          (f) => removedIds.contains(fileTabId(f.projectId, f.fileName)),
        )) {
          open.controller.removeListener(_onAnyControllerChanged);
          open.controller.dispose();
        }
        _openFiles.removeWhere(
          (f) => removedIds.contains(fileTabId(f.projectId, f.fileName)),
        );
        _applyActiveTabId(nextId);
      }
      _explorerFuture = state.repo.listProjects();
    });
    _scheduleSessionPersist();
  }

  Future<String?> _pathDialog({
    required String title,
    required String initial,
    required String hint,
  }) async {
    final s = AppScope.of(context).s;
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          autocorrect: false,
          decoration: InputDecoration(
            hintText: hint,
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(ctx).pop(controller.text.trim()),
            child: Text(s.ok),
          ),
        ],
      ),
    );
    controller.dispose();
    return (result == null || result.isEmpty) ? null : result;
  }

  void _pathError(String? error) {
    if (error == null) return;
    final s = AppScope.of(context).s;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(error == 'exists'
          ? s.tr('အဲဒီနာမည် ရှိပြီးသားပါ', 'That name already exists')
          : s.tr('နာမည် မမှန်ပါ (ဥပမာ src/util.js)',
              'Invalid name (e.g. src/util.js)')),
    ));
  }

  Future<void> _createFileInProject(
    Project project, {
    String folder = '',
  }) async {
    final s = AppScope.of(context).s;
    final current = _projectWithCurrentFiles(project);
    final path = await _pathDialog(
      title: s.tr('File အသစ်', 'New file'),
      initial: folder.isEmpty ? '' : '$folder/',
      hint: 'src/util.js',
    );
    if (path == null || !mounted) return;
    final error = validateProjectPath(path, current.files);
    if (error != null) {
      _pathError(error);
      return;
    }
    if (isAssetPath(path)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(s.tr(
          'ပုံ/Font ကို "ပုံ/Font ထည့်မယ်" နဲ့ ထည့်ပါ',
          'Use "Add image/font" for image and font files',
        )),
      ));
      return;
    }
    final newFiles = {...current.files, path: ''};
    await _applyProjectFiles(current, newFiles);
    if (!mounted) return;
    _scaffoldKey.currentState?.closeEndDrawer();
    _openProjectFile(current.copyWith(files: newFiles), path);
  }

  Future<void> _createFolderInProject(
    Project project, {
    String folder = '',
  }) async {
    final s = AppScope.of(context).s;
    final current = _projectWithCurrentFiles(project);
    final path = await _pathDialog(
      title: s.tr('Folder အသစ်', 'New folder'),
      initial: folder.isEmpty ? '' : '$folder/',
      hint: 'images',
    );
    if (path == null || !mounted) return;
    final error =
        validateProjectPath(path, current.files, folder: true);
    if (error != null) {
      _pathError(error);
      return;
    }
    _expandedFolders.add('${project.id}:$path');
    await _applyProjectFiles(current, createFolder(current.files, path));
  }

  /// Add an image/font file to the project. Stored as a data URI
  /// in the files map; preview inlines references to it.
  Future<void> _addAssetToProject(
    Project project, {
    String folder = '',
  }) async {
    final s = AppScope.of(context).s;
    final current = _projectWithCurrentFiles(project);
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'Images',
            extensions: ['png', 'jpg', 'jpeg', 'gif', 'webp', 'svg'],
          ),
          XTypeGroup(
            label: 'Fonts',
            extensions: ['ttf', 'otf', 'woff', 'woff2'],
          ),
        ],
      );
      if (file == null || !mounted) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      if (bytes.length > kMaxAssetBytes) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(s.tr(
            'File ကြီးလွန်းပါတယ် (${formatBytes(bytes.length)}) — '
                'အများဆုံး ${formatBytes(kMaxAssetBytes)}',
            'File too large (${formatBytes(bytes.length)}) — '
                'max ${formatBytes(kMaxAssetBytes)} per file',
          )),
        ));
        return;
      }
      if (totalAssetBytes(current.files) + bytes.length >
          kMaxProjectAssetBytes) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(s.tr(
            'Project asset စုစုပေါင်း ${formatBytes(kMaxProjectAssetBytes)} '
                'ထက် မကျော်ရပါ',
            'Project assets are limited to '
                '${formatBytes(kMaxProjectAssetBytes)} in total',
          )),
        ));
        return;
      }
      // Default folder: images/ or fonts/, unless adding inside a
      // specific folder. Dedupe the name instead of overwriting.
      final baseFolder = folder.isNotEmpty
          ? folder
          : (isFontPath(file.name) ? 'fonts' : 'images');
      var path = '$baseFolder/${file.name}';
      var counter = 1;
      while (current.files.containsKey(path)) {
        final dot = file.name.lastIndexOf('.');
        final stem = dot > 0 ? file.name.substring(0, dot) : file.name;
        final ext = dot > 0 ? file.name.substring(dot) : '';
        path = '$baseFolder/$stem-$counter$ext';
        counter++;
      }
      final newFiles = {
        ...current.files,
        path: assetDataUri(path, bytes),
      };
      _expandedFolders.add('${project.id}:$baseFolder');
      await _applyProjectFiles(current, newFiles);
      if (!mounted) return;
      final snippet = isFontPath(path)
          ? "@font-face {\n"
              "  font-family: 'MyFont';\n"
              "  src: url('$path');\n"
              "}\n"
              "body { font-family: 'MyFont', sans-serif; }"
          : '<img src="$path" alt="">';
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(s.tr('ထည့်ပြီးပါပြီ', 'Asset added')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$path · ${formatBytes(bytes.length)}'),
              const SizedBox(height: 12),
              Text(s.tr('HTML/CSS မှာ ဒီလို သုံးပါ:',
                  'Use it in HTML/CSS like this:')),
              const SizedBox(height: 8),
              SelectableText(
                snippet,
                style: const TextStyle(fontFamily: 'monospace'),
              ),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(s.ok),
            ),
          ],
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.importFailed)),
        );
      }
    }
  }

  Future<void> _renameInProject(
      Project project, FileTreeNode node) async {
    final s = AppScope.of(context).s;
    final current = _projectWithCurrentFiles(project);
    final to = await _pathDialog(
      title: s.rename,
      initial: node.path,
      hint: node.path,
    );
    if (to == null || to == node.path || !mounted) return;
    final error = validateProjectPath(
      to,
      current.files,
      folder: node.isFolder,
    );
    if (error != null) {
      _pathError(error);
      return;
    }
    final renamed = renamePath(
      current.files,
      node.path,
      to,
      folder: node.isFolder,
    );
    if (renamed == null) {
      _pathError('exists');
      return;
    }
    final renames = <String, String>{};
    for (final open in _openFiles) {
      if (open.projectId != project.id) continue;
      if (!node.isFolder && open.fileName == node.path) {
        renames[open.fileName] = to;
      } else if (node.isFolder &&
          open.fileName.startsWith('${node.path}/')) {
        renames[open.fileName] =
            '$to/${open.fileName.substring(node.path.length + 1)}';
      }
    }
    await _applyProjectFiles(current, renamed, renames: renames);
  }

  Future<void> _deleteInProject(
      Project project, FileTreeNode node) async {
    final s = AppScope.of(context).s;
    final current = _projectWithCurrentFiles(project);
    final count =
        pathsUnder(current.files, node.path, folder: node.isFolder)
            .where((p) => !isKeepFile(p))
            .length;
    final confirmed = await confirmDialog(
      context,
      s: s,
      message: node.isFolder
          ? s.tr(
              '${node.path} folder နဲ့ အထဲက file $count ခု ဖျက်မလား?',
              'Delete folder ${node.path} and its $count file(s)?',
            )
          : '${node.path}\n${s.deleteConfirm}',
      confirmLabel: s.delete,
    );
    if (!confirmed || !mounted) return;
    await _applyProjectFiles(
      current,
      deletePath(current.files, node.path, folder: node.isFolder),
    );
  }

  void _previewAsset(Project project, FileTreeNode node) {
    final s = AppScope.of(context).s;
    final current = _projectWithCurrentFiles(project);
    final value = current.files[node.path] ?? '';
    final bytes = assetBytes(value);
    final isSvg = fileExtensionOf(node.path) == 'svg';
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(node.path),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isImagePath(node.path) && bytes != null && !isSvg)
              ConstrainedBox(
                constraints:
                    const BoxConstraints(maxHeight: 280, maxWidth: 320),
                child: Image.memory(
                  Uint8List.fromList(bytes),
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Icon(
                    Icons.broken_image_outlined,
                    size: 64,
                  ),
                ),
              )
            else
              Icon(
                isFontPath(node.path)
                    ? Icons.font_download_outlined
                    : Icons.image_outlined,
                size: 64,
              ),
            const SizedBox(height: 12),
            Text(
              '${formatBytes(bytes?.length ?? 0)} · '
              '${mimeTypeFor(node.path)}',
            ),
            const SizedBox(height: 8),
            SelectableText(
              isFontPath(node.path)
                  ? "src: url('${node.path}');"
                  : '<img src="${node.path}" alt="">',
              style: const TextStyle(fontFamily: 'monospace'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _deleteInProject(project, node);
            },
            child: Text(s.delete),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.ok),
          ),
        ],
      ),
    );
  }

  PopupMenuItem<String> _nodeMenuItem(
    String value,
    IconData icon,
    String label,
  ) {
    return PopupMenuItem<String>(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 12),
          Text(label),
        ],
      ),
    );
  }

  /// Tree tiles for one project's files/folders/assets.
  List<Widget> _buildTreeNodes(
    BuildContext context,
    Project project,
    List<FileTreeNode> nodes,
    int depth,
  ) {
    final s = AppScope.of(context).s;
    final scheme = Theme.of(context).colorScheme;
    final current = _projectWithCurrentFiles(project);
    final tiles = <Widget>[];
    for (final node in nodes) {
      final indent = 16.0 + depth * 18.0;
      if (node.isFolder) {
        final key = '${project.id}:${node.path}';
        final expanded = _expandedFolders.contains(key);
        tiles.add(ListTile(
          dense: true,
          contentPadding: EdgeInsets.only(left: indent, right: 4),
          leading: Icon(
            expanded ? Icons.folder_open_outlined : Icons.folder_outlined,
            size: 20,
            color: scheme.primary,
          ),
          title: Text(node.name),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                expanded ? Icons.expand_less : Icons.expand_more,
                size: 20,
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, size: 20),
                onSelected: (value) {
                  switch (value) {
                    case 'newFile':
                      _createFileInProject(project, folder: node.path);
                      break;
                    case 'newFolder':
                      _createFolderInProject(project,
                          folder: node.path);
                      break;
                    case 'addAsset':
                      _addAssetToProject(project, folder: node.path);
                      break;
                    case 'rename':
                      _renameInProject(project, node);
                      break;
                    case 'delete':
                      _deleteInProject(project, node);
                      break;
                  }
                },
                itemBuilder: (ctx) => [
                  _nodeMenuItem('newFile', Icons.note_add_outlined,
                      s.tr('File အသစ်', 'New file')),
                  _nodeMenuItem('newFolder',
                      Icons.create_new_folder_outlined,
                      s.tr('Folder အသစ်', 'New folder')),
                  _nodeMenuItem('addAsset', Icons.image_outlined,
                      s.tr('ပုံ/Font ထည့်မယ်', 'Add image/font')),
                  _nodeMenuItem(
                      'rename', Icons.drive_file_rename_outline, s.rename),
                  _nodeMenuItem(
                      'delete', Icons.delete_outline, s.delete),
                ],
              ),
            ],
          ),
          onTap: () => setState(() {
            if (expanded) {
              _expandedFolders.remove(key);
            } else {
              _expandedFolders.add(key);
            }
          }),
        ));
        if (expanded) {
          tiles.addAll(
              _buildTreeNodes(context, project, node.children, depth + 1));
        }
      } else {
        final isAsset = isAssetPath(node.path);
        final size = isAsset
            ? assetByteSize(current.files[node.path] ?? '')
            : null;
        tiles.add(ListTile(
          dense: true,
          contentPadding: EdgeInsets.only(left: indent, right: 4),
          leading: Icon(
            isFontPath(node.path)
                ? Icons.font_download_outlined
                : isImagePath(node.path)
                    ? Icons.image_outlined
                    : Icons.description_outlined,
            size: 20,
          ),
          title: Text(
            node.name,
            style: const TextStyle(fontFamily: 'monospace'),
          ),
          subtitle: size == null ? null : Text(formatBytes(size)),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_openFiles.any((f) =>
                  f.projectId == project.id && f.fileName == node.path))
                const Icon(Icons.tab, size: 18),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, size: 20),
                onSelected: (value) {
                  switch (value) {
                    case 'rename':
                      _renameInProject(project, node);
                      break;
                    case 'delete':
                      _deleteInProject(project, node);
                      break;
                  }
                },
                itemBuilder: (ctx) => [
                  _nodeMenuItem(
                      'rename', Icons.drive_file_rename_outline, s.rename),
                  _nodeMenuItem(
                      'delete', Icons.delete_outline, s.delete),
                ],
              ),
            ],
          ),
          onTap: () {
            if (isAsset) {
              _previewAsset(project, node);
            } else {
              Navigator.of(context).pop();
              _openProjectFile(
                _projectWithCurrentFiles(project),
                node.path,
              );
            }
          },
        ));
      }
    }
    return tiles;
  }

  /// New file / folder / asset action row for a project.
  Widget _projectActions(BuildContext context, Project project) {
    final s = AppScope.of(context).s;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ActionChip(
            avatar: const Icon(Icons.note_add_outlined, size: 18),
            label: Text(s.tr('File အသစ်', 'New file')),
            onPressed: () => _createFileInProject(project),
          ),
          ActionChip(
            avatar:
                const Icon(Icons.create_new_folder_outlined, size: 18),
            label: Text(s.tr('Folder အသစ်', 'New folder')),
            onPressed: () => _createFolderInProject(project),
          ),
          ActionChip(
            avatar: const Icon(Icons.image_outlined, size: 18),
            label: Text(s.tr('ပုံ/Font ထည့်မယ်', 'Add image/font')),
            onPressed: () => _addAssetToProject(project),
          ),
        ],
      ),
    );
  }

  /// File explorer drawer. Project mode lists ONLY the opened
  /// project's files (tap to reopen/switch). Playground mode lists
  /// the starter pages (closed ones reopen here) plus saved
  /// projects grouped by file.
  Widget _buildExplorer(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    if (_isProjectMode) {
      final project = _reopenProject;
      return Drawer(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                leading: const Icon(Icons.folder_open_outlined),
                title: Text(
                  project?.name ?? s.tr('File explorer', 'File explorer'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                subtitle: Text(s.tr(
                  'ဒီ project ရဲ့ file တွေပဲ ပြထားပါတယ်',
                  'Only this project\'s files',
                )),
              ),
              const Divider(height: 1),
              if (project != null) _projectActions(context, project),
              Expanded(
                child: ListView(
                  children: [
                    if (project != null)
                      ..._buildTreeNodes(
                        context,
                        project,
                        buildFileTree(
                            _projectWithCurrentFiles(project)
                                .files
                                .keys),
                        0,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Drawer(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              leading: const Icon(Icons.folder_open_outlined),
              title: Text(
                s.tr('File explorer', 'File explorer'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              subtitle: Text(s.tr(
                'File ကို နှိပ်ရင် tab အဖြစ် ပွင့်မယ်',
                'Tap a file to open it as a tab',
              )),
            ),
            const Divider(height: 1),
            Expanded(
              child: FutureBuilder<List<Project>>(
                future: _explorerFuture ??= state.repo.listProjects(),
                builder: (ctx, snapshot) {
                  if (snapshot.connectionState ==
                      ConnectionState.waiting) {
                    return const Center(
                      child: CircularProgressIndicator(),
                    );
                  }
                  final projects = snapshot.data ?? const <Project>[];
                  return ListView(
                    children: [
                      // Starter pages: closed tabs reopen here.
                      ExpansionTile(
                        leading:
                            const Icon(Icons.rocket_launch_outlined),
                        title: Text(s.tr(
                            'Starter file များ', 'Starter files')),
                        initiallyExpanded: true,
                        children: [
                          for (final lang in EditorLanguage.values)
                            ListTile(
                              dense: true,
                              leading: const Icon(
                                Icons.description_outlined,
                                size: 20,
                              ),
                              title: Text(
                                lang.fileName,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                ),
                              ),
                              subtitle: Text(lang.label),
                              trailing:
                                  _openStarterPages.contains(lang)
                                      ? const Icon(Icons.tab, size: 18)
                                      : null,
                              onTap: () {
                                Navigator.of(ctx).pop();
                                _switchPage(lang);
                              },
                            ),
                        ],
                      ),
                      if (projects.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(s.emptyProjects),
                        ),
                      for (final project in projects)
                        ExpansionTile(
                          leading: const Icon(Icons.folder_outlined),
                          title: Text(project.name),
                          subtitle: Text(project.language.label),
                          initiallyExpanded:
                              project.id == _activeFile?.projectId,
                          children: [
                            _projectActions(ctx, project),
                            ..._buildTreeNodes(
                              ctx,
                              project,
                              buildFileTree(
                                  _projectWithCurrentFiles(project)
                                      .files
                                      .keys),
                              0,
                            ),
                          ],
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---- Find & replace ------------------------------------------------

  List<FindMatch> _matches() {
    return findAll(
      _controller.text,
      _findController.text,
      caseSensitive: _caseSensitive,
    );
  }

  void _openFind({required bool replace}) {
    final sel = _controller.selection;
    if (sel.isValid && !sel.isCollapsed) {
      final selected =
          _controller.text.substring(sel.start, sel.end);
      if (!selected.contains('\n')) {
        _findController.text = selected;
      }
    }
    setState(() {
      _findVisible = true;
      _replaceVisible = replace;
      _matchIndex = -1;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _findFocus.requestFocus();
      _findController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _findController.text.length,
      );
      if (_findController.text.isNotEmpty) _findStep(1);
    });
  }

  void _closeFind() {
    setState(() {
      _findVisible = false;
      _replaceVisible = false;
      _matchIndex = -1;
    });
  }

  /// Move to the next (+1) / previous (-1) match, wrapping around.
  /// The current match is highlighted through the editor selection.
  void _findStep(int direction) {
    final matches = _matches();
    if (matches.isEmpty) {
      setState(() => _matchIndex = -1);
      return;
    }
    final cursor = _controller.selection.isValid
        ? _controller.selection.start
        : 0;
    // nextMatchIndex is strictly-after; when nothing is selected
    // yet, step from just before the cursor so a match starting
    // exactly at the cursor is the first hit.
    final index = direction > 0
        ? nextMatchIndex(
            matches, _matchIndex >= 0 ? cursor : cursor - 1)
        : prevMatchIndex(matches, cursor);
    setState(() => _matchIndex = index);
    final match = matches[index];
    _controller.selection = TextSelection(
      baseOffset: match.start,
      extentOffset: match.end,
    );
  }

  void _replaceOne() {
    final query = _findController.text;
    if (query.isEmpty) return;
    final sel = _controller.selection;
    final text = _controller.text;
    final selected = (sel.isValid && !sel.isCollapsed)
        ? text.substring(sel.start, sel.end)
        : '';
    final isMatch = _caseSensitive
        ? selected == query
        : selected.toLowerCase() == query.toLowerCase();
    if (!isMatch) {
      _findStep(1);
      return;
    }
    final result = replaceOne(
      text,
      FindMatch(sel.start, sel.end),
      _replaceController.text,
    );
    _controller.markProgrammaticEdit();
    _controller.value = TextEditingValue(
      text: result.text,
      selection: TextSelection.collapsed(offset: result.cursor),
    );
    setState(() => _matchIndex = -1);
    _findStep(1);
  }

  void _replaceAll() {
    final query = _findController.text;
    if (query.isEmpty) return;
    final result = replaceAllMatches(
      _controller.text,
      query,
      _replaceController.text,
      caseSensitive: _caseSensitive,
    );
    if (result.count == 0) return;
    _controller.markProgrammaticEdit();
    _controller.value = TextEditingValue(
      text: result.text,
      selection: const TextSelection.collapsed(offset: 0),
    );
    setState(() => _matchIndex = -1);
    final s = AppScope.of(context).s;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(s.tr(
        '${result.count} ခု လဲပြီးပါပြီ',
        'Replaced ${result.count} occurrence(s)',
      )),
    ));
  }

  Widget _buildFindBar(BuildContext context) {
    final s = AppScope.of(context).s;
    final scheme = Theme.of(context).colorScheme;
    final matches = _matches();
    final countLabel = _findController.text.isEmpty
        ? ''
        : matches.isEmpty
            ? s.tr('မတွေ့ပါ', 'No results')
            : '${_matchIndex >= 0 ? _matchIndex + 1 : 0}/${matches.length}';
    return Material(
      color: scheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _findController,
                    focusNode: _findFocus,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: s.tr('ရှာရန်', 'Find'),
                      border: const OutlineInputBorder(),
                      suffixText: countLabel,
                    ),
                    onChanged: (_) =>
                        setState(() => _matchIndex = -1),
                    onSubmitted: (_) => _findStep(1),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                      minWidth: 36, minHeight: 36),
                  icon: const Icon(Icons.keyboard_arrow_up),
                  tooltip: s.previous,
                  onPressed: () => _findStep(-1),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                      minWidth: 36, minHeight: 36),
                  icon: const Icon(Icons.keyboard_arrow_down),
                  tooltip: s.next,
                  onPressed: () => _findStep(1),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                      minWidth: 36, minHeight: 36),
                  icon: Text(
                    'Aa',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: _caseSensitive
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                  tooltip: s.tr(
                    'အကြီး/အသေး ခွဲမယ် (case sensitive)',
                    'Match case',
                  ),
                  onPressed: () => setState(() {
                    _caseSensitive = !_caseSensitive;
                    _matchIndex = -1;
                  }),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                      minWidth: 36, minHeight: 36),
                  icon: Icon(_replaceVisible
                      ? Icons.expand_less
                      : Icons.find_replace),
                  tooltip: s.tr('Replace', 'Replace'),
                  onPressed: () => setState(
                      () => _replaceVisible = !_replaceVisible),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                      minWidth: 36, minHeight: 36),
                  icon: const Icon(Icons.close),
                  tooltip: s.cancel,
                  onPressed: _closeFind,
                ),
              ],
            ),
            if (_replaceVisible) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _replaceController,
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: s.tr('လဲရန်', 'Replace with'),
                        border: const OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _replaceOne(),
                    ),
                  ),
                  TextButton(
                    onPressed: _replaceOne,
                    child: Text(s.tr('လဲမယ်', 'Replace')),
                  ),
                  TextButton(
                    onPressed: _replaceAll,
                    child: Text(s.tr('အကုန်လဲမယ်', 'Replace all')),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ---- Go to line / line operations -----------------------------------

  Future<void> _goToLineDialog() async {
    final s = AppScope.of(context).s;
    final text = _controller.text;
    final totalLines = '\n'.allMatches(text).length + 1;
    final controller = TextEditingController();
    final line = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.tr('Line နံပါတ်သို့ သွားမယ်', 'Go to line')),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: '1 – $totalLines',
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (v) =>
              Navigator.of(ctx).pop(int.tryParse(v.trim())),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx)
                .pop(int.tryParse(controller.text.trim())),
            child: Text(s.tr('သွားမယ်', 'Go')),
          ),
        ],
      ),
    );
    controller.dispose();
    if (line == null || !mounted) return;
    final target = line.clamp(1, totalLines).toInt();
    final start = offsetOfLine(_controller.text, target);
    final nextStart = offsetOfLine(_controller.text, target + 1);
    final end = nextStart > start ? nextStart - 1 : start;
    _controller.selection = TextSelection(
      baseOffset: start,
      extentOffset: end,
    );
  }

  void _applyOp(
    ({String text, int selStart, int selEnd}) result,
  ) {
    _controller.markProgrammaticEdit();
    _controller.value = TextEditingValue(
      text: result.text,
      selection: TextSelection(
        baseOffset: result.selStart,
        extentOffset: result.selEnd,
      ),
    );
  }

  ({int start, int end}) get _selectionRange {
    final sel = _controller.selection;
    if (!sel.isValid) return (start: 0, end: 0);
    return (start: sel.start, end: sel.end);
  }

  void _toggleComment() {
    final sel = _selectionRange;
    _applyOp(toggleComment(
      _controller.text,
      sel.start,
      sel.end,
      _page,
    ));
  }

  void _duplicateLine() {
    final sel = _selectionRange;
    _applyOp(duplicateLine(_controller.text, sel.start, sel.end));
  }

  void _deleteLine() {
    final sel = _selectionRange;
    _applyOp(deleteLine(_controller.text, sel.start, sel.end));
  }

  // ---- Result page body / status bar -----------------------------------

  String get _outputText {
    if (_page == EditorLanguage.sql && _sqlResult != null) {
      final result = _sqlResult!;
      if (result.error != null && result.error!.isNotEmpty) {
        return result.error!;
      }
      if (result.isSelect) {
        final rows = [
          result.columns.join('\t'),
          for (final row in result.rows)
            row.map((c) => c?.toString() ?? 'NULL').join('\t'),
        ];
        return rows.join('\n');
      }
      return result.message;
    }
    return _lines.map((l) => l.text).join('\n');
  }

  /// Body of the full-screen result page: preview (web/framework)
  /// on top, console/SQL result below, pinned input bar at the
  /// bottom while prompt()/input() waits. Rebuilt via _resultTick.
  Widget _buildResultBody(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final showPreview = _isPreviewPage && _showPreview;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showPreview)
          Expanded(
            flex: 3,
            child: _isFrameworkPage
                ? (_frameworkDocument == null
                    ? const Center(child: CircularProgressIndicator())
                    : FrameworkPreview(
                        key: ValueKey(_previewVersion),
                        document: _frameworkDocument!,
                        onConsole: (level, message) {
                          if (!mounted) return;
                          if (level.toLowerCase().contains('error')) {
                            _lastStderr += '$message\n';
                          }
                          _addLines(
                            message,
                            error:
                                level.toLowerCase().contains('error'),
                          );
                        },
                        onAlert: (message) {
                          if (!mounted) return;
                          _addLines('alert: $message', info: true);
                        },
                        onNeedInput: _onPreviewNeedInput,
                      ))
                : HtmlPreview(
                    key: ValueKey(_previewVersion),
                    html: inlineAssetReferences(
                        _webFiles['index.html'] ?? '', _webFiles),
                    css: inlineAssetReferences(
                        _webFiles['style.css'] ?? '', _webFiles),
                    js: inlineAssetReferences(
                        _webFiles['script.js'] ?? '', _webFiles),
                    dialogInputs: _previewInputs,
                    npmBundles: npmVendorBundles(_currentFiles),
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
        if (showPreview) const Divider(height: 1),
        Expanded(
          flex: 2,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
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
        if (_waitingInput || _waitingPreviewInput)
          _buildInputBar(context),
      ],
    );
  }

  Widget _buildStatusBar(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final scheme = Theme.of(context).colorScheme;
    final file = _activeFile;
    final cursor = _controller.selection.isValid
        ? _controller.selection.start
        : 0;
    final pos = lineColAt(_controller.text, cursor);
    final dirty = _activeDirty;
    final style = TextStyle(
      fontSize: 12,
      color: scheme.onSurfaceVariant,
    );
    Widget item(String text) => Padding(
          padding: const EdgeInsets.only(right: 14),
          child: Text(text, style: style),
        );
    return Container(
      color: scheme.surfaceContainerHighest,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            Icon(
              dirty ? Icons.circle : Icons.check_circle_outline,
              size: 11,
              color: dirty ? scheme.error : scheme.primary,
            ),
            const SizedBox(width: 5),
            item(dirty
                ? s.tr('မသိမ်းရသေး', 'Unsaved')
                : s.tr('သိမ်းပြီး', 'Saved')),
            item(file != null
                ? '${file.projectName} / ${file.fileName}'
                : _page.fileName),
            if (_githubLinkCache != null)
              InkWell(
                onTap: _openGitPanel,
                child: Padding(
                  padding: const EdgeInsets.only(right: 14),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.call_split,
                          size: 12, color: scheme.primary),
                      const SizedBox(width: 3),
                      Text(_githubLinkCache!.branch, style: style),
                    ],
                  ),
                ),
              ),
            item(_page.label),
            item('Ln ${pos.line}, Col ${pos.column}'),
            item('UTF-8'),
            InkWell(
              onTap: _openProblemsPanel,
              child: Padding(
                padding: const EdgeInsets.only(right: 14),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _problems.isEmpty
                          ? Icons.check_circle_outline
                          : Icons.error_outline,
                      size: 13,
                      color: _problems.isEmpty
                          ? scheme.primary
                          : scheme.error,
                    ),
                    const SizedBox(width: 4),
                    Text('${_problems.length}',
                        style: style),
                  ],
                ),
              ),
            ),
            if (state.editorSettings.autoSave)
              item(s.tr('Auto-save ဖွင့်ထား', 'Auto-save on')),
          ],
        ),
      ),
    );
  }

  /// VS Code-style file tab bar: main.py | main.js | index.html |
  /// style.css | script.js | query.sql | + (new file).
  Widget _buildTabBar(BuildContext context, bool busy) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;

    Widget tab({
      required bool active,
      required bool dirty,
      required String fileName,
      required String label,
      required VoidCallback? onTap,
      VoidCallback? onClose,
    }) {
      return InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          decoration: BoxDecoration(
            color: active
                ? (dark ? const Color(0xFF1A1B26) : Colors.white)
                : Colors.transparent,
            border: Border(
              top: BorderSide(
                color: active ? scheme.primary : Colors.transparent,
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
                color:
                    active ? scheme.primary : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Text(
                fileName,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 13,
                  fontWeight:
                      active ? FontWeight.w700 : FontWeight.w400,
                  color: active
                      ? scheme.onSurface
                      : scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (dirty) ...[
                const SizedBox(width: 6),
                Icon(Icons.circle, size: 8, color: scheme.error),
              ],
              if (onClose != null)
                InkWell(
                  onTap: busy ? null : onClose,
                  borderRadius: BorderRadius.circular(10),
                  child: const Padding(
                    padding: EdgeInsets.all(3),
                    child: Icon(Icons.close, size: 15),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return Container(
      color: dark ? const Color(0xFF16161E) : const Color(0xFFF3F4F6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            // Starter language pages — playground mode only, and
            // only the ones not closed (v1.3.0). Project mode
            // shows none: only the project's own files.
            for (final lang in visibleStarterPages(
              projectMode: _isProjectMode,
              openStarterPages: _openStarterPages,
            ))
              tab(
                active: _activeIsStarter && lang == _page,
                dirty: _controllerFor(lang).text !=
                    (_savedStarterText[lang] ?? ''),
                fileName: lang.fileName,
                label: lang.label,
                onTap: busy ? null : () => _switchPage(lang),
                onClose: () => _closeStarter(lang),
              ),
            // Opened project files.
            for (var i = 0; i < _openFiles.length; i++)
              tab(
                active: i == _activeFileIndex,
                dirty: _openFiles[i].dirty,
                fileName: _openFiles[i].fileName,
                label: _openFiles[i].projectName,
                onTap: busy ? null : () => _activateFile(i),
                onClose: () => _closeFile(i),
              ),
            _buildAddTabButton(context, busy),
          ],
        ),
      ),
    );
  }

  /// Project whose closed files the + menu / empty state can
  /// reopen: the active file's project, else the opened project.
  Project? get _reopenProject {
    final f = _activeFile;
    if (f != null) {
      return Project(
        id: f.projectId,
        name: f.projectName,
        language: f.projectLanguage,
        files: f.projectFiles,
        updatedAt: DateTime.now(),
      );
    }
    final project = widget.project;
    if (project != null && project.id != null) {
      return Project(
        id: project.id,
        name: project.name,
        language: project.language,
        files: _projectFilesSnapshot,
        updatedAt: project.updatedAt,
      );
    }
    return null;
  }

  /// Files of [_reopenProject] that are not open as tabs.
  List<String> get _closedProjectFiles {
    final project = _reopenProject;
    if (project == null) return const [];
    return [
      for (final name in projectTabFileNames(project.files))
        if (!_openFiles.any(
          (f) => f.projectId == project.id && f.fileName == name,
        ))
          name,
    ];
  }

  /// + button: new file, reopen a closed starter tab (playground
  /// mode), or reopen a closed project file.
  Widget _buildAddTabButton(BuildContext context, bool busy) {
    final s = AppScope.of(context).s;
    final closedStarters = _isProjectMode
        ? const <EditorLanguage>[]
        : [
            for (final lang in EditorLanguage.values)
              if (!_openStarterPages.contains(lang)) lang,
          ];
    final closedFiles = _closedProjectFiles;
    return PopupMenuButton<String>(
      enabled: !busy,
      icon: const Icon(Icons.add),
      tooltip: s.tr('Tab ဖွင့်မယ် / File အသစ်', 'Open tab / new file'),
      onSelected: (value) {
        if (value == 'new') {
          _newFile();
        } else if (value.startsWith('starter:')) {
          final name = value.substring('starter:'.length);
          for (final lang in EditorLanguage.values) {
            if (lang.name == name) _switchPage(lang);
          }
        } else if (value.startsWith('file:')) {
          final project = _reopenProject;
          if (project != null) {
            _openProjectFile(
                project, value.substring('file:'.length));
          }
        }
      },
      itemBuilder: (ctx) => [
        PopupMenuItem<String>(
          value: 'new',
          child: Row(
            children: [
              const Icon(Icons.note_add_outlined, size: 20),
              const SizedBox(width: 12),
              Text(s.tr('File အသစ်', 'New file')),
            ],
          ),
        ),
        if (closedStarters.isNotEmpty || closedFiles.isNotEmpty)
          const PopupMenuItem<String>(
            enabled: false,
            height: 8,
            child: Divider(height: 8),
          ),
        for (final lang in closedStarters)
          PopupMenuItem<String>(
            value: 'starter:${lang.name}',
            child: Row(
              children: [
                const Icon(Icons.description_outlined, size: 20),
                const SizedBox(width: 12),
                Text('${lang.fileName} · ${lang.label}'),
              ],
            ),
          ),
        for (final name in closedFiles)
          PopupMenuItem<String>(
            value: 'file:$name',
            child: Row(
              children: [
                const Icon(Icons.description_outlined, size: 20),
                const SizedBox(width: 12),
                Text(name),
              ],
            ),
          ),
      ],
    );
  }

  /// Empty state when every tab is closed: reopen choices, new
  /// file, or the explorer.
  Widget _buildEmptyTabs(BuildContext context, bool busy) {
    final s = AppScope.of(context).s;
    final scheme = Theme.of(context).colorScheme;
    final closedStarters = _isProjectMode
        ? const <EditorLanguage>[]
        : [
            for (final lang in EditorLanguage.values)
              if (!_openStarterPages.contains(lang)) lang,
          ];
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.tab_unselected_outlined,
              size: 56,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text(
              s.tr('Tab အားလုံး ပိတ်ထားပါတယ်',
                  'All tabs are closed'),
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              s.tr('File တစ်ခု ပြန်ဖွင့်ပါ သို့မဟုတ် အသစ် ဖန်တီးပါ',
                  'Reopen a file or create a new one'),
              style: TextStyle(color: scheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                for (final lang in closedStarters)
                  ActionChip(
                    avatar: const Icon(
                        Icons.description_outlined, size: 18),
                    label: Text(lang.fileName),
                    onPressed:
                        busy ? null : () => _switchPage(lang),
                  ),
                for (final name in _closedProjectFiles)
                  ActionChip(
                    avatar: const Icon(
                        Icons.description_outlined, size: 18),
                    label: Text(name),
                    onPressed: busy
                        ? null
                        : () {
                            final project = _reopenProject;
                            if (project != null) {
                              _openProjectFile(project, name);
                            }
                          },
                  ),
              ],
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: busy ? null : _newFile,
                  icon: const Icon(Icons.note_add_outlined),
                  label: Text(s.tr('File အသစ်', 'New file')),
                ),
                OutlinedButton.icon(
                  onPressed: _openExplorer,
                  icon: const Icon(Icons.folder_open_outlined),
                  label: Text(s.tr('File explorer', 'File explorer')),
                ),
              ],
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
