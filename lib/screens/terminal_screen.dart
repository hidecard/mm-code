/// VS Code-style terminal panel/page (Smith, 2026-12-25).
///
/// HONESTY: not a real shell — a fixed command set mapped to app
/// features (see domain/terminal.dart). The header says so, `help`
/// lists exactly what works, unknown commands explain in Burmese.
/// pip/npm/git commands do real work (micropip, CDN download,
/// GitHub API) and show real errors; internet needs are stated.
library;

import 'dart:convert';
import 'dart:io' show GZipCodec;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../data/github_service.dart';
import '../data/npm_service.dart';
import '../domain/npm_packages.dart';
import '../domain/pip_packages.dart';
import '../domain/terminal.dart';
import '../domain/vite_create.dart';
import '../models/models.dart';
import '../runtime/vite_preview.dart';
import 'github_screen.dart';
import 'playground_screen.dart';

/// What the terminal needs from the playground that hosts it.
abstract class TerminalHost {
  Map<String, String> get files;
  String get projectName;
  int? get projectId;

  /// Merge [updates] into the project files and persist.
  Future<void> writeFiles(
    Map<String, String> updates, {
    List<String> deletes = const [],
  });

  /// Replace all project files (git pull) and persist.
  Future<void> replaceFiles(Map<String, String> files);

  Future<List<String>> pipInstall(String spec);
  Future<List<String>> pipList();

  /// Run a Python/JS file, returning output lines. For preview
  /// files (html/jsx/vue) returns a note and opens the preview.
  Future<List<String>> runFile(String path);

  GithubLink? get githubLink;
  Future<void> setGithubLink(GithubLink? link);

  /// Close the terminal and open the Preview result page for
  /// this project (terminal `npm run dev`).
  void openPreview();
}

class _Line {
  final String text;
  final bool isCommand;
  final bool isError;
  const _Line(this.text, {this.isCommand = false, this.isError = false});
}

class TerminalScreen extends StatefulWidget {
  final TerminalHost host;
  const TerminalScreen({super.key, required this.host});

  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends State<TerminalScreen> {
  final List<_Line> _lines = [
    const _Line(
      'Mm Code Terminal — real shell မဟုတ်ပါ။ '
      '"help" ရိုက်ပြီး ရတဲ့ command တွေ ကြည့်ပါ။',
    ),
    const _Line(
      'pip / npm / git က internet လိုပါတယ်။ '
      '(pip, npm and git need internet.)',
    ),
  ];
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<String> _history = [];
  String _cwd = '';
  bool _busy = false;
  String? _pendingCommitMessage;

  /// While non-null, _print captures into this list instead of
  /// the screen (output redirect `> file`).
  List<String>? _capture;

  /// ArrowUp/Down history browsing position (-1 = not browsing).
  int _historyIndex = -1;

  /// Project created by `npm create vite` in this terminal
  /// session. While set, file/npm commands operate on it (so
  /// `cd mm` -> `npm install` -> `npm run dev` works after
  /// scaffolding) instead of the host editor's project.
  Project? _context;

  TerminalHost get host => widget.host;

  Map<String, String> get _files => _context?.files ?? host.files;
  String get _name => _context?.name ?? host.projectName;

  Future<void> _writeFiles(
    Map<String, String> updates, {
    List<String> deletes = const [],
  }) async {
    final ctx = _context;
    if (ctx == null) {
      await host.writeFiles(updates, deletes: deletes);
      return;
    }
    final files = Map<String, String>.from(ctx.files)..addAll(updates);
    for (final d in deletes) {
      files.remove(d);
    }
    final updated = ctx.copyWith(files: files, updatedAt: DateTime.now());
    await AppScope.of(context).repo.saveProject(updated);
    _context = updated;
  }

  Future<void> _replaceFiles(Map<String, String> files) async {
    final ctx = _context;
    if (ctx == null) {
      await host.replaceFiles(files);
      return;
    }
    final updated = ctx.copyWith(files: files, updatedAt: DateTime.now());
    await AppScope.of(context).repo.saveProject(updated);
    _context = updated;
  }

  /// Reload the context project after returning from its editor
  /// (the user may have edited files there).
  Future<void> _refreshContext() async {
    final id = _context?.id;
    if (id == null || !mounted) return;
    final projects = await AppScope.of(context).repo.listProjects();
    for (final project in projects) {
      if (project.id == id) {
        _context = project;
        return;
      }
    }
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _print(String text, {bool error = false}) {
    final capture = _capture;
    if (capture != null && !error) {
      capture.addAll(text.split('\n'));
      return;
    }
    if (!mounted) return;
    setState(() {
      for (final part in text.split('\n')) {
        _lines.add(_Line(part, isError: error));
      }
      if (_lines.length > 2000) {
        _lines.removeRange(0, _lines.length - 2000);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _submit(String raw) async {
    final line = raw.trim();
    _input.clear();
    if (line.isEmpty || _busy) return;
    _history.add(line);
    setState(() {
      _lines.add(_Line('\$ $line', isCommand: true));
      _busy = true;
    });
    _historyIndex = -1;
    try {
      for (final part in splitCommandChain(line)) {
        await _executeWithRedirect(part);
      }
    } catch (e) {
      _print('$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _execute(String line) async {
    final command = parseTerminalCommand(line);
    if (command == null) return;
    // --version for every tool (Smith screenshot: git/node
    // --version errored). Honest in-app runtime labels.
    if (isVersionArg(command.args)) {
      final version = toolVersionText(command.name);
      if (version != null) {
        _print(version);
        return;
      }
    }
    final files = _files;
    switch (command.name) {
      case 'help':
        _print(terminalHelpText());
      case 'clear':
        setState(_lines.clear);
      case 'echo':
        _print(command.rest);
      case 'pwd':
        _print('/$_name${_cwd.isEmpty ? '' : '/$_cwd'}');
      case 'ls':
        final dir = command.args.isEmpty
            ? _cwd
            : resolveTerminalPath(_cwd, command.args.first);
        final listing = terminalLs(files, dir);
        if (listing == null) {
          _print('ls: folder မတွေ့ပါ: ${command.args.first}', error: true);
        } else {
          _print(listing.join('\n'));
        }
      case 'cd':
        if (command.args.isEmpty ||
            command.args.first == '.' ||
            command.args.first == _name) {
          // cd <project-name> = project root (after
          // `npm create vite mm`, "cd mm" lands here).
          _cwd = '';
          break;
        }
        final dir = resolveTerminalPath(_cwd, command.args.first);
        if (terminalIsDir(files, dir)) {
          _cwd = dir;
        } else {
          _print('cd: folder မတွေ့ပါ: ${command.args.first}', error: true);
        }
      case 'cat':
        if (command.args.isEmpty) {
          _print('cat <file> လို့ ရိုက်ပါ', error: true);
          break;
        }
        final path = resolveTerminalPath(_cwd, command.args.first);
        final content = terminalCat(files, path);
        if (content == null) {
          _print('cat: file မတွေ့ပါ: $path', error: true);
        } else {
          _print(content);
        }
      case 'mkdir':
      case 'touch':
      case 'rm':
      case 'mv':
      case 'cp':
      case 'tree':
      case 'head':
      case 'tail':
      case 'grep':
      case 'wc':
      case 'date':
      case 'whoami':
      case 'history':
      case 'env':
        await _shell(command);
      case 'vite':
        if (command.args.isNotEmpty &&
            (command.args.first == 'dev' ||
                command.args.first == 'preview')) {
          await _npmDev();
        } else if (command.args.isNotEmpty &&
            command.args.first == 'build') {
          await _npmBuild();
        } else {
          _print(
            'vite --version / vite dev / vite build '
            '(in-app preview/build)',
            error: true,
          );
        }
      case 'pip':
        await _pip(command);
      case 'npm':
        await _npm(command);
      case 'yarn':
      case 'pnpm':
      case 'bun':
        await _manager(command);
      case 'npx':
        await _createVite('npx', command.args);
      case 'git':
        await _git(command);
      case 'python':
      case 'python3':
        await _runNamed(command, '.py', 'main.py');
      case 'node':
        await _runNamed(command, '.js', 'main.js');
      case 'run':
        if (_context != null) {
          await _openContextEditor(autoPreview: true);
          break;
        }
        final lines = await host.runFile('');
        lines.forEach(_print);
      default:
        _print(unknownCommandText(command.name), error: true);
    }
  }


  /// One command, honouring a trailing `> file` / `>> file`
  /// redirect for output-producing commands (echo/cat/ls/tree/
  /// grep/head/tail/wc/help/version/date/whoami/history/pwd).
  Future<void> _executeWithRedirect(String line) async {
    final redirect = parseRedirect(line);
    if (redirect.target == null) {
      await _execute(line);
      return;
    }
    final command = parseTerminalCommand(redirect.command);
    const redirectable = {
      'echo', 'cat', 'ls', 'tree', 'grep', 'head', 'tail', 'wc',
      'help', 'date', 'whoami', 'history', 'pwd', 'env',
      'git', 'node', 'npm', 'python', 'python3', 'pip', 'vite',
    };
    if (command == null || !redirectable.contains(command.name)) {
      _print(
        '> redirect ကို echo/cat/ls/grep စတဲ့ output command '
        'တွေမှာပဲ ရပါတယ်',
        error: true,
      );
      return;
    }
    final capture = <String>[];
    _capture = capture;
    try {
      await _execute(redirect.command);
    } finally {
      _capture = null;
    }
    final target = resolveTerminalPath(_cwd, redirect.target!);
    final output = capture.join('\n');
    final content = redirect.append && _files.containsKey(target)
        ? '${_files[target]}\n$output\n'
        : '$output\n';
    await _writeFiles({target: content});
    _print('✓ $target ထဲ ရေးပြီးပါပြီ (${capture.length} lines)');
  }

  /// mkdir/touch/rm/mv/cp/tree/head/tail/grep/wc/date/whoami/
  /// history/env — file commands over the project files map.
  Future<void> _shell(TerminalCommand command) async {
    final files = _files;
    String argPath(int i) =>
        resolveTerminalPath(_cwd, command.args[i]);
    switch (command.name) {
      case 'date':
        _print(DateTime.now().toString().split('.').first);
      case 'whoami':
        _print('learner (Mm Code)');
      case 'env':
        _print('HOME=/$_name');
        _print('PWD=/$_name${_cwd.isEmpty ? '' : '/$_cwd'}');
        _print('SHELL=mm-code-terminal (not a real shell)');
        _print('PYTHON=3.14.2 (Pyodide)');
      case 'history':
        for (var i = 0; i < _history.length; i++) {
          _print('${i + 1}  ${_history[i]}');
        }
      case 'tree':
        final dir = command.args.isEmpty ? _cwd : argPath(0);
        if (!terminalIsDir(files, dir)) {
          _print('tree: folder မတွေ့ပါ: ${command.args.first}',
              error: true);
          return;
        }
        terminalTree(files, dir).forEach(_print);
      case 'mkdir':
        if (command.args.isEmpty) {
          _print('mkdir <folder>', error: true);
          return;
        }
        final dir = argPath(command.args.first == '-p' ? 1 : 0);
        if (terminalIsDir(files, dir) && dir.isNotEmpty) {
          _print('mkdir: $dir ရှိပြီးသားပါ', error: true);
          return;
        }
        await _writeFiles({'$dir/.keep': ''});
        _print('✓ folder ဆောက်ပြီးပါပြီ: $dir');
      case 'touch':
        if (command.args.isEmpty) {
          _print('touch <file>', error: true);
          return;
        }
        for (var i = 0; i < command.args.length; i++) {
          final path = argPath(i);
          if (files.containsKey(path)) {
            _print('$path ရှိပြီးသား (မပြောင်းပါ)');
          } else {
            await _writeFiles({path: ''});
            _print('✓ file ဆောက်ပြီးပါပြီ: $path');
          }
        }
      case 'rm':
        final recursive =
            command.args.contains('-r') || command.args.contains('-rf');
        final targets =
            command.args.where((a) => !a.startsWith('-')).toList();
        if (targets.isEmpty) {
          _print('rm <file> / rm -r <folder>', error: true);
          return;
        }
        for (final target in targets) {
          final path = resolveTerminalPath(_cwd, target);
          if (files.containsKey(path)) {
            await _writeFiles({}, deletes: [path]);
            _print('✓ ဖျက်ပြီးပါပြီ: $path');
          } else if (terminalIsDir(files, path) && path.isNotEmpty) {
            if (!recursive) {
              _print('rm: $path က folder ပါ — rm -r $target သုံးပါ',
                  error: true);
              continue;
            }
            final deletes = files.keys
                .where((f) => f.startsWith('$path/'))
                .toList();
            await _writeFiles({}, deletes: deletes);
            _print('✓ folder ဖျက်ပြီးပါပြီ: $path (${deletes.length} files)');
          } else {
            _print('rm: မတွေ့ပါ: $path', error: true);
          }
        }
      case 'mv':
      case 'cp':
        if (command.args.length < 2) {
          _print('${command.name} <from> <to>', error: true);
          return;
        }
        final from = argPath(0);
        var to = argPath(1);
        if (terminalIsDir(files, to) && to.isNotEmpty) {
          to = '$to/${from.split('/').last}';
        }
        if (files.containsKey(from)) {
          await _writeFiles(
            {to: files[from]!},
            deletes: command.name == 'mv' ? [from] : const [],
          );
          _print('✓ $from → $to');
        } else if (terminalIsDir(files, from) && from.isNotEmpty) {
          final updates = <String, String>{};
          final deletes = <String>[];
          for (final entry in files.entries) {
            if (entry.key.startsWith('$from/')) {
              updates['$to/${entry.key.substring(from.length + 1)}'] =
                  entry.value;
              deletes.add(entry.key);
            }
          }
          await _writeFiles(
            updates,
            deletes: command.name == 'mv' ? deletes : const [],
          );
          _print('✓ $from/ → $to/ (${updates.length} files)');
        } else {
          _print('${command.name}: မတွေ့ပါ: $from', error: true);
        }
      case 'head':
      case 'tail':
        var count = 10;
        final rest = <String>[];
        for (var i = 0; i < command.args.length; i++) {
          final a = command.args[i];
          if (a == '-n' && i + 1 < command.args.length) {
            count = int.tryParse(command.args[++i]) ?? count;
          } else if (a.startsWith('-') && int.tryParse(a.substring(1)) != null) {
            count = int.parse(a.substring(1));
          } else {
            rest.add(a);
          }
        }
        if (rest.isEmpty) {
          _print('${command.name} [-n N] <file>', error: true);
          return;
        }
        final path = resolveTerminalPath(_cwd, rest.first);
        final content = files[path];
        if (content == null) {
          _print('${command.name}: file မတွေ့ပါ: $path', error: true);
          return;
        }
        final lines = content.split('\n');
        final slice = command.name == 'head'
            ? lines.take(count)
            : lines.skip((lines.length - count).clamp(0, lines.length));
        slice.forEach(_print);
      case 'grep':
        var caseSensitive = true;
        final rest = <String>[];
        for (final a in command.args) {
          if (a == '-i') {
            caseSensitive = false;
          } else {
            rest.add(a);
          }
        }
        if (rest.isEmpty) {
          _print('grep [-i] <text> [file...]', error: true);
          return;
        }
        final paths = [
          for (final p in rest.skip(1)) resolveTerminalPath(_cwd, p),
        ];
        final hits = terminalGrep(
          files,
          rest.first,
          caseSensitive: caseSensitive,
          paths: paths,
        );
        if (hits.isEmpty) {
          _print('(မတွေ့ပါ)');
        } else {
          hits.forEach(_print);
        }
      case 'wc':
        final targets =
            command.args.where((a) => !a.startsWith('-')).toList();
        if (targets.isEmpty) {
          _print('wc <file>', error: true);
          return;
        }
        for (final target in targets) {
          final path = resolveTerminalPath(_cwd, target);
          final content = files[path];
          if (content == null) {
            _print('wc: file မတွေ့ပါ: $path', error: true);
            continue;
          }
          final wc = terminalWc(content);
          _print('${wc.lines} ${wc.words} ${wc.chars} $path');
        }
    }
  }

  Future<void> _runNamed(
    TerminalCommand command,
    String ext,
    String fallback,
  ) async {
    final path = command.args.isEmpty
        ? fallback
        : resolveTerminalPath(_cwd, command.args.first);
    if (!_files.containsKey(path)) {
      _print('file မတွေ့ပါ: $path', error: true);
      return;
    }
    if (_context != null) {
      await _openContextEditor(autoPreview: true);
      return;
    }
    _print('▶ $path run နေပါတယ်…');
    final lines = await host.runFile(path);
    lines.forEach(_print);
  }

  Future<void> _pip(TerminalCommand command) async {
    if (command.args.isEmpty) {
      _print('pip install <pkg> / pip list', error: true);
      return;
    }
    switch (command.args.first) {
      case 'install':
        if (command.args.length < 2) {
          _print('pip install <package>', error: true);
          return;
        }
        final spec = normalizePackageSpec(command.args[1]);
        if (spec == null) {
          _print('package နာမည် မမှန်ပါ: ${command.args[1]}', error: true);
          return;
        }
        _print('pip install $spec — internet နဲ့ download လုပ်နေပါတယ်…');
        (await host.pipInstall(spec)).forEach(_print);
      case 'list':
        (await host.pipList()).forEach(_print);
      default:
        _print(
          'pip ${command.args.first} ကို မပံ့ပိုးပါ — '
          'install/list ပဲ ရပါတယ်',
          error: true,
        );
    }
  }

  Future<void> _npm(TerminalCommand command) async {
    if (command.args.isEmpty) {
      _print(
        'npm create vite@latest <name> / npm install [<pkg>] / '
        'npm run dev|build / npm list / npm uninstall <pkg>',
        error: true,
      );
      return;
    }
    switch (command.args.first) {
      case 'create':
      case 'init':
        await _createVite('npm', command.args);
      case 'run':
        await _npmRun(command.args.skip(1).toList());
      case 'install':
      case 'i':
      case 'add':
        if (command.args.length < 2) {
          await _npmInstallAll();
          return;
        }
        for (final arg in command.args.skip(1)) {
          final spec = parseNpmSpec(arg);
          if (spec == null) {
            _print('package နာမည် မမှန်ပါ: $arg', error: true);
            continue;
          }
          try {
            final outcome = await NpmService().install(
              spec,
              projectFiles: _files,
              projectName: _name,
            );
            await _writeFiles(outcome.filesToWrite);
            outcome.log.forEach(_print);
          } catch (e) {
            final explained = explainNpmError('$e');
            _print('$e', error: true);
            if (explained.isNotEmpty) _print(explained, error: true);
          }
        }
      case 'list':
      case 'ls':
        final installed = installedNpmPackages(_files);
        if (installed.isEmpty) {
          _print('(npm package မရှိသေးပါ — npm install <pkg>)');
        } else {
          installed.forEach((name, version) => _print('$name@$version'));
        }
      case 'uninstall':
      case 'remove':
      case 'rm':
        if (command.args.length < 2) {
          _print('npm uninstall <package>', error: true);
          return;
        }
        final name = command.args[1].toLowerCase();
        if (!_files.containsKey(vendorPathFor(name))) {
          _print('$name install မထားပါ', error: true);
          return;
        }
        await _writeFiles(
          {'package.json': removeFromPackageJson(_files['package.json'], name)},
          deletes: [vendorPathFor(name)],
        );
        _print('✓ $name ဖြုတ်ပြီးပါပြီ');
      default:
        _print(
          'npm ${command.args.first} ကို မပံ့ပိုးပါ — '
          'create vite/install/list/uninstall/run dev|build '
          'ပဲ ရပါတယ် (Node မရှိပါ)',
          error: true,
        );
    }
  }

  /// yarn / pnpm / bun: create vite + install + dev/build map to
  /// the same in-app actions as npm.
  Future<void> _manager(TerminalCommand command) async {
    if (command.args.isEmpty) {
      _print(
        '${command.name} create vite <name> / '
        '${command.name} install / ${command.name} dev|build',
        error: true,
      );
      return;
    }
    switch (command.args.first) {
      case 'create':
        await _createVite(command.name, command.args);
      case 'install':
        await _npmInstallAll();
      case 'dev':
      case 'build':
      case 'preview':
        await _npmRun([command.args.first]);
      case 'run':
        await _npmRun(command.args.skip(1).toList());
      default:
        _print(
          '${command.name} ${command.args.first} ကို မပံ့ပိုးပါ — '
          'create vite/install/dev/build ပဲ ရပါတယ်',
          error: true,
        );
    }
  }

  /// `npm create vite@latest mm [-- --template react]` — scaffold
  /// a new project in-app (no Node), save it, open it in the
  /// editor, and keep this terminal pointed at it so the real
  /// create-vite follow-up flow (cd mm / npm install /
  /// npm run dev) works here.
  Future<void> _createVite(String manager, List<String> args) async {
    final (request, error) = parseCreateVite(manager, args);
    if (request == null) {
      _print(error!, error: true);
      return;
    }
    if (request.name == '.') {
      final name = RegExp(r'^[a-z0-9][a-z0-9._-]*$').hasMatch(_name)
          ? _name
          : 'mm-app';
      final scaffold = viteScaffoldFiles(name, request.template);
      _print(
        'Scaffolding project in ./ '
        '(template: ${request.template.id})...',
      );
      await _writeFiles(scaffold);
      _print(
        '✓ ${scaffold.length} file ရေးပြီးပါပြီ '
        '(ရှိပြီးသား file နာမည်တူရင် အစားထိုးပါတယ်)',
      );
      _print('Done. Now run:');
      _print('  npm install');
      _print('  npm run dev');
      return;
    }
    final state = AppScope.of(context);
    final existing = await state.repo.listProjects();
    if (existing.any((p) => p.name == request.name)) {
      _print(
        '"${request.name}" project ရှိပြီးသားပါ — '
        'နာမည်အသစ် ရွေးပါ (ဥပမာ: ${request.name}-2)',
        error: true,
      );
      return;
    }
    _print(
      'Scaffolding project in /${request.name} '
      '(template: ${request.template.id})...',
    );
    final scaffold = viteScaffoldFiles(request.name, request.template);
    final project = Project(
      name: request.name,
      language: languageFromId(request.template.languageId),
      files: scaffold,
      updatedAt: DateTime.now(),
    );
    final id = await state.repo.saveProject(project);
    _context = project.copyWith(id: id);
    _cwd = '';
    for (final path in scaffold.keys) {
      _print('  $path');
    }
    _print('Done. Now run:');
    _print('  cd ${request.name}');
    _print('  npm install');
    _print('  npm run dev');
    _print(
      '(Node မရှိလို့ in-app scaffold ပါ — file တွေက real '
      'Vite project ဖြစ်ပြီး computer မှာ npm install && '
      'npm run dev ရပါတယ်။ Editor ဖွင့်ပေးနေပါတယ်…)',
    );
    await _openContextEditor();
  }

  Future<void> _openContextEditor({bool autoPreview = false}) async {
    final project = _context;
    if (project == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            PlaygroundScreen(project: project, autoPreview: autoPreview),
      ),
    );
    await _refreshContext();
    if (mounted) setState(() {});
  }

  /// `npm install` with no package: install everything in
  /// package.json that is not already bundled offline
  /// (react/react-dom/vue) or dev-tool-only (vite/typescript/
  /// @vitejs/*/@types/* — computer only, honest skip note).
  Future<void> _npmInstallAll() async {
    final (deps, devDeps) = packageJsonDependencies(_files['package.json']);
    if (_files['package.json'] == null) {
      _print(
        'package.json မရှိပါ — npm create vite@latest <name> '
        'အရင် လုပ်ပါ၊ ဒါမှမဟုတ် npm install <pkg>',
        error: true,
      );
      return;
    }
    final all = {...deps, ...devDeps};
    if (all.isEmpty) {
      _print('package.json မှာ dependency မရှိပါ');
      return;
    }
    _print(
      'npm install — package.json က ${all.length} ခု '
      'စစ်နေပါတယ် (internet လိုပါတယ်)…',
    );
    var added = 0;
    var skipped = 0;
    for (final entry in all.entries) {
      final name = entry.key;
      if (kBundledNpmPackages.contains(name)) {
        _print(
          '  $name@${entry.value} — app ထဲ bundled offline '
          'ပါပြီးသား၊ download မလိုပါ',
        );
        skipped++;
        continue;
      }
      if (isDevOnlyNpmPackage(name)) {
        _print(
          '  $name@${entry.value} — dev tool (Node/computer '
          'အတွက်)၊ ဖုန်းမှာ ကျော်ပါတယ်',
        );
        skipped++;
        continue;
      }
      if (_files.containsKey(vendorPathFor(name))) {
        _print('  $name — install ထားပြီးသား');
        skipped++;
        continue;
      }
      final spec = parseNpmSpec('$name@${entry.value}');
      if (spec == null) {
        _print(
          '  $name@${entry.value} — version ပုံစံ မပံ့ပိုးပါ',
          error: true,
        );
        continue;
      }
      try {
        final outcome = await NpmService().install(
          spec,
          projectFiles: _files,
          projectName: _name,
        );
        await _writeFiles(outcome.filesToWrite);
        outcome.log.forEach(_print);
        added++;
      } catch (e) {
        _print('$e', error: true);
        final explained = explainNpmError('$e');
        if (explained.isNotEmpty) _print(explained, error: true);
      }
    }
    _print(
      '✓ npm install ပြီးပါပြီ — download $added ခု၊ '
      'ကျော် $skipped ခု (bundled/dev-only/ရှိပြီးသား)',
    );
  }

  /// `npm run dev|build|preview` (+ `npm run` listing).
  Future<void> _npmRun(List<String> args) async {
    if (args.isEmpty) {
      final scripts = packageJsonScripts(_files['package.json']);
      if (scripts.isEmpty) {
        _print('package.json မှာ script မရှိပါ', error: true);
        return;
      }
      _print('Scripts available:');
      scripts.forEach((name, cmd) => _print('  $name: $cmd'));
      return;
    }
    switch (args.first) {
      case 'dev':
      case 'preview':
        await _npmDev();
      case 'build':
        await _npmBuild();
      default:
        _print(
          'npm run ${args.first} ကို မပံ့ပိုးပါ — '
          'dev/build/preview ပဲ ရပါတယ်',
          error: true,
        );
    }
  }

  Future<void> _npmDev() async {
    final kind = viteEntryKind(_files);
    if (kind == null) {
      _print(
        'Vite entry မတွေ့ပါ (src/App.jsx, src/App.vue, '
        'src/main.js) — npm create vite@latest <name> အရင် '
        'လုပ်ပါ',
        error: true,
      );
      return;
    }
    _print('');
    _print('  VITE ready (in-app preview)');
    _print('');
    _print('  ➜  Local:   Preview page ဖွင့်နေပါတယ်');
    _print(
      '  ➜  entry:   $kind '
      '(${_files.keys.where((f) => f.startsWith('src/App.') || f.startsWith('src/main.')).join(', ')})',
    );
    _print(
      '  (real dev server မဟုတ်ပါ — Node မရှိလို့ bundled '
      'pipeline နဲ့ ပြတာပါ။ Computer မှာ npm run dev က '
      'localhost server အစစ် ဖွင့်ပါတယ်။)',
    );
    if (_context != null) {
      await _openContextEditor(autoPreview: true);
    } else {
      host.openPreview();
    }
  }

  Future<void> _npmBuild() async {
    final kind = viteEntryKind(_files);
    if (kind == null) {
      _print(
        'Vite entry မတွေ့ပါ (src/App.jsx, src/App.vue, '
        'src/main.js) — build လုပ်စရာ မရှိပါ',
        error: true,
      );
      return;
    }
    final stopwatch = Stopwatch()..start();
    _print(
      'vite building for production... '
      '(in-app build — Node မဟုတ်ပါ)',
    );
    final document = await buildViteDocument(_files);
    if (document == null) {
      _print('build မရပါ — entry မတွေ့ပါ', error: true);
      return;
    }
    final dist =
        '<!-- Mm Code in-app build (npm run build): '
        'single-file bundle, framework + app JS/CSS inlined. '
        'Real Vite build needs Node on a computer. -->\n$document';
    await _writeFiles({'dist/index.html': dist});
    stopwatch.stop();
    final bytes = utf8.encode(dist).length;
    final gzipBytes = GZipCodec().encode(utf8.encode(dist)).length;
    final modules = _files.keys
        .where((f) => f.startsWith('src/') || f.startsWith('vendor/'))
        .length;
    _print('✓ $modules modules transformed.');
    _print(
      'dist/index.html  ${formatBuildSize(bytes)} '
      '│ gzip: ${formatBuildSize(gzipBytes)}',
    );
    _print(
      '✓ built in ${stopwatch.elapsedMilliseconds}ms '
      '— dist/index.html ကို project ထဲ သိမ်းပြီးပါပြီ '
      '(browser မှာ တိုက်ရိုက် ဖွင့်လို့ရပါတယ်)',
    );
  }

  Future<GithubService?> _github() async {
    final token = await GithubTokenStore().read();
    if (token == null) {
      _print(
        'GitHub token မရှိသေးပါ။ Settings → GitHub မှာ '
        'Personal Access Token ထည့်ပါ။',
        error: true,
      );
      if (mounted) {
        await Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const GithubScreen()));
      }
      return null;
    }
    return GithubService(token: token);
  }

  Future<void> _git(TerminalCommand command) async {
    if (command.args.isEmpty) {
      _print(
        'git status / commit / push / pull / clone <owner/repo>',
        error: true,
      );
      return;
    }
    final sub = command.args.first;
    if (sub == 'commit') {
      final mIndex = command.args.indexOf('-m');
      final message = mIndex >= 0 && mIndex + 1 < command.args.length
          ? command.args[mIndex + 1]
          : '';
      if (message.isEmpty) {
        _print('git commit -m "message"', error: true);
        return;
      }
      _pendingCommitMessage = message;
      _print(
        'commit message မှတ်ပြီးပါပြီ — "git push" နှိပ်ရင် '
        'GitHub ကို ဒီ message နဲ့ တင်ပါမယ်။',
      );
      return;
    }
    if (sub == 'clone') {
      if (command.args.length < 2) {
        _print('git clone <owner/repo>', error: true);
        return;
      }
      final link = GithubLink.parse(command.args[1]);
      if (link == null) {
        _print('owner/repo ပုံစံ မှားနေတယ်: ${command.args[1]}', error: true);
        return;
      }
      final github = await _github();
      if (github == null || !mounted) return;
      final branch = await github.defaultBranch(link.owner, link.repo);
      final fullLink = GithubLink(
        owner: link.owner,
        repo: link.repo,
        branch: branch,
      );
      _print('clone ${fullLink.fullName} ($branch) — download လုပ်နေပါတယ်…');
      final (files, skipped) = await github.cloneFiles(fullLink);
      if (!mounted) return;
      final state = AppScope.of(context);
      final project = Project(
        name: link.repo,
        language: _languageForFiles(files),
        files: files,
        updatedAt: DateTime.now(),
      );
      final id = await state.repo.saveProject(project);
      await state.repo.setSetting(
        'githubLink:$id',
        '{"owner":"${link.owner}","repo":"${link.repo}",'
            '"branch":"$branch"}',
      );
      _print(
        '✓ ${files.length} file ရပါပြီ'
        '${skipped.isEmpty ? '' : '၊ ကျော်ခဲ့တာ ${skipped.length} ခု'}',
      );
      for (final s in skipped) {
        _print('  ကျော်: $s');
      }
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PlaygroundScreen(project: project.copyWith(id: id)),
        ),
      );
      return;
    }

    if (_context != null) {
      _print(
        'git က host project အတွက်ပဲ ချိတ်ထားပါတယ် — '
        'created project "$_name" ကို editor ကနေ ဖွင့်ပြီး '
        'အဲဒီ terminal ကနေ git သုံးပါ။',
        error: true,
      );
      return;
    }
    final link = host.githubLink;
    if (link == null) {
      _print(
        'ဒီ project က GitHub repo နဲ့ မချိတ်ရသေးပါ။ '
        '"git clone <owner/repo>" လုပ်ပါ၊ ဒါမှမဟုတ် project ကို '
        'save လုပ်ပြီး Settings → GitHub ကနေ clone လုပ်ပါ။',
        error: true,
      );
      return;
    }
    final github = await _github();
    if (github == null) return;
    switch (sub) {
      case 'status':
        _print('git status — ${link.fullName} (${link.branch})');
        final status = await github.status(link, _files);
        status.describeLines().forEach(_print);
      case 'push':
        final message =
            _pendingCommitMessage ??
            'Update from Mm Code ${DateTime.now().toIso8601String()}';
        _print('git push — ${link.fullName} ကို တင်နေပါတယ်…');
        final sha = await github.push(link, _files, message: message);
        _pendingCommitMessage = null;
        _print('✓ push ပြီးပါပြီ: ${sha.substring(0, 7)} "$message"');
        final skipped = GithubService.pushSkipped(_files);
        if (skipped.isNotEmpty) {
          _print('ကျော်ခဲ့တဲ့ binary/ကြီးတဲ့ file: ${skipped.join(', ')}');
        }
      case 'pull':
        _print('git pull — ${link.fullName} ကနေ ယူနေပါတယ်…');
        final (files, skipped) = await github.cloneFiles(link);
        await _replaceFiles(files);
        _print(
          '✓ pull ပြီးပါပြီ: ${files.length} file'
          '${skipped.isEmpty ? '' : '၊ ကျော် ${skipped.length}'}',
        );
      default:
        _print(
          'git $sub ကို မပံ့ပိုးပါ — status/commit/push/pull/clone '
          'ပဲ ရပါတယ်',
          error: true,
        );
    }
  }

  CodeLanguage _languageForFiles(Map<String, String> files) {
    if (files.keys.any((f) => f.endsWith('.jsx') || f == 'package.json')) {
      return CodeLanguage.javascript;
    }
    if (files.keys.any((f) => f.endsWith('.py'))) {
      return CodeLanguage.python;
    }
    if (files.keys.any((f) => f.endsWith('.html'))) {
      return CodeLanguage.html;
    }
    if (files.keys.any((f) => f.endsWith('.sql'))) return CodeLanguage.sql;
    return CodeLanguage.javascript;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text('Terminal · $_name'),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_sweep_outlined),
            tooltip: 'clear',
            onPressed: () => setState(_lines.clear),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            color: scheme.surfaceContainerHighest,
            child: Text(
              'Real shell မဟုတ်ပါ — help ရိုက်ပါ။ pip/npm/git က internet လိုပါတယ်။',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          Expanded(
            child: Container(
              color: const Color(0xFF0D1117),
              child: ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.all(12),
                itemCount: _lines.length,
                itemBuilder: (context, index) {
                  final line = _lines[index];
                  return SelectableText(
                    line.text.isEmpty ? ' ' : line.text,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                      height: 1.35,
                      color: line.isError
                          ? const Color(0xFFFF7B72)
                          : line.isCommand
                          ? const Color(0xFF7EE787)
                          : const Color(0xFFE6EDF3),
                    ),
                  );
                },
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Row(
                children: [
                  Text(
                    '$_name${_cwd.isEmpty ? '' : '/$_cwd'} \$ ',
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Expanded(
                    child: Focus(
                      onKeyEvent: (node, event) {
                        if (event is! KeyDownEvent) {
                          return KeyEventResult.ignored;
                        }
                        if (event.logicalKey ==
                                LogicalKeyboardKey.arrowUp &&
                            _history.isNotEmpty) {
                          _historyIndex = _historyIndex < 0
                              ? _history.length - 1
                              : (_historyIndex - 1)
                                  .clamp(0, _history.length - 1);
                          _input.text = _history[_historyIndex];
                          _input.selection = TextSelection.collapsed(
                              offset: _input.text.length);
                          return KeyEventResult.handled;
                        }
                        if (event.logicalKey ==
                            LogicalKeyboardKey.arrowDown) {
                          if (_historyIndex >= 0) {
                            _historyIndex++;
                            _input.text =
                                _historyIndex >= _history.length
                                    ? ''
                                    : _history[_historyIndex];
                            if (_historyIndex >= _history.length) {
                              _historyIndex = -1;
                            }
                            _input.selection = TextSelection.collapsed(
                                offset: _input.text.length);
                          }
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: TextField(
                      controller: _input,
                      autofocus: true,
                      enabled: !_busy,
                      style: const TextStyle(fontFamily: 'monospace'),
                      decoration: const InputDecoration(
                        hintText: 'help / ls / npm install dayjs / git status',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      textInputAction: TextInputAction.send,
                      onSubmitted: _submit,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: _busy
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send),
                    onPressed: _busy ? null : () => _submit(_input.text),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
