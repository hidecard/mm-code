/// VS Code-style terminal panel/page (Smith, 2026-12-25).
///
/// HONESTY: not a real shell — a fixed command set mapped to app
/// features (see domain/terminal.dart). The header says so, `help`
/// lists exactly what works, unknown commands explain in Burmese.
/// pip/npm/git commands do real work (micropip, CDN download,
/// GitHub API) and show real errors; internet needs are stated.
library;

import 'package:flutter/material.dart';

import '../app.dart';
import '../data/github_service.dart';
import '../data/npm_service.dart';
import '../domain/npm_packages.dart';
import '../domain/pip_packages.dart';
import '../domain/terminal.dart';
import '../models/models.dart';
import 'github_screen.dart';
import 'playground_screen.dart';

/// What the terminal needs from the playground that hosts it.
abstract class TerminalHost {
  Map<String, String> get files;
  String get projectName;
  int? get projectId;

  /// Merge [updates] into the project files and persist.
  Future<void> writeFiles(Map<String, String> updates,
      {List<String> deletes = const []});

  /// Replace all project files (git pull) and persist.
  Future<void> replaceFiles(Map<String, String> files);

  Future<List<String>> pipInstall(String spec);
  Future<List<String>> pipList();

  /// Run a Python/JS file, returning output lines. For preview
  /// files (html/jsx/vue) returns a note and opens the preview.
  Future<List<String>> runFile(String path);

  GithubLink? get githubLink;
  Future<void> setGithubLink(GithubLink? link);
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
    const _Line('Mm Code Terminal — real shell မဟုတ်ပါ။ '
        '"help" ရိုက်ပြီး ရတဲ့ command တွေ ကြည့်ပါ။'),
    const _Line('pip / npm / git က internet လိုပါတယ်။ '
        '(pip, npm and git need internet.)'),
  ];
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<String> _history = [];
  String _cwd = '';
  bool _busy = false;
  String? _pendingCommitMessage;

  TerminalHost get host => widget.host;

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _print(String text, {bool error = false}) {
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
    try {
      await _execute(line);
    } catch (e) {
      _print('$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _execute(String line) async {
    final command = parseTerminalCommand(line);
    if (command == null) return;
    final files = host.files;
    switch (command.name) {
      case 'help':
        _print(terminalHelpText());
      case 'clear':
        setState(_lines.clear);
      case 'echo':
        _print(command.rest);
      case 'pwd':
        _print('/${host.projectName}${_cwd.isEmpty ? '' : '/$_cwd'}');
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
        if (command.args.isEmpty) {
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
      case 'pip':
        await _pip(command);
      case 'npm':
        await _npm(command);
      case 'git':
        await _git(command);
      case 'python':
      case 'python3':
        await _runNamed(command, '.py', 'main.py');
      case 'node':
        await _runNamed(command, '.js', 'main.js');
      case 'run':
        final lines = await host.runFile('');
        lines.forEach(_print);
      default:
        _print(unknownCommandText(command.name), error: true);
    }
  }

  Future<void> _runNamed(
      TerminalCommand command, String ext, String fallback) async {
    final path = command.args.isEmpty
        ? fallback
        : resolveTerminalPath(_cwd, command.args.first);
    if (!host.files.containsKey(path)) {
      _print('file မတွေ့ပါ: $path', error: true);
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
        _print('pip ${command.args.first} ကို မပံ့ပိုးပါ — '
            'install/list ပဲ ရပါတယ်', error: true);
    }
  }

  Future<void> _npm(TerminalCommand command) async {
    if (command.args.isEmpty) {
      _print('npm install <pkg> / npm list / npm uninstall <pkg>',
          error: true);
      return;
    }
    switch (command.args.first) {
      case 'install':
      case 'i':
      case 'add':
        if (command.args.length < 2) {
          _print('npm install <package>', error: true);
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
              projectFiles: host.files,
              projectName: host.projectName,
            );
            await host.writeFiles(outcome.filesToWrite);
            outcome.log.forEach(_print);
          } catch (e) {
            final explained = explainNpmError('$e');
            _print('$e', error: true);
            if (explained.isNotEmpty) _print(explained, error: true);
          }
        }
      case 'list':
      case 'ls':
        final installed = installedNpmPackages(host.files);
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
        if (!host.files.containsKey(vendorPathFor(name))) {
          _print('$name install မထားပါ', error: true);
          return;
        }
        await host.writeFiles(
          {
            'package.json':
                removeFromPackageJson(host.files['package.json'], name),
          },
          deletes: [vendorPathFor(name)],
        );
        _print('✓ $name ဖြုတ်ပြီးပါပြီ');
      default:
        _print('npm ${command.args.first} ကို မပံ့ပိုးပါ — '
            'install/list/uninstall ပဲ ရပါတယ် (Node မရှိပါ)',
            error: true);
    }
  }

  Future<GithubService?> _github() async {
    final token = await GithubTokenStore().read();
    if (token == null) {
      _print('GitHub token မရှိသေးပါ။ Settings → GitHub မှာ '
          'Personal Access Token ထည့်ပါ။', error: true);
      if (mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const GithubScreen()),
        );
      }
      return null;
    }
    return GithubService(token: token);
  }

  Future<void> _git(TerminalCommand command) async {
    if (command.args.isEmpty) {
      _print('git status / commit / push / pull / clone <owner/repo>',
          error: true);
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
      _print('commit message မှတ်ပြီးပါပြီ — "git push" နှိပ်ရင် '
          'GitHub ကို ဒီ message နဲ့ တင်ပါမယ်။');
      return;
    }
    if (sub == 'clone') {
      if (command.args.length < 2) {
        _print('git clone <owner/repo>', error: true);
        return;
      }
      final link = GithubLink.parse(command.args[1]);
      if (link == null) {
        _print('owner/repo ပုံစံ မှားနေတယ်: ${command.args[1]}',
            error: true);
        return;
      }
      final github = await _github();
      if (github == null || !mounted) return;
      final branch = await github.defaultBranch(link.owner, link.repo);
      final fullLink =
          GithubLink(owner: link.owner, repo: link.repo, branch: branch);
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
      _print('✓ ${files.length} file ရပါပြီ'
          '${skipped.isEmpty ? '' : '၊ ကျော်ခဲ့တာ ${skipped.length} ခု'}');
      for (final s in skipped) { _print('  ကျော်: $s'); }
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PlaygroundScreen(
            project: project.copyWith(id: id),
          ),
        ),
      );
      return;
    }

    final link = host.githubLink;
    if (link == null) {
      _print('ဒီ project က GitHub repo နဲ့ မချိတ်ရသေးပါ။ '
          '"git clone <owner/repo>" လုပ်ပါ၊ ဒါမှမဟုတ် project ကို '
          'save လုပ်ပြီး Settings → GitHub ကနေ clone လုပ်ပါ။',
          error: true);
      return;
    }
    final github = await _github();
    if (github == null) return;
    switch (sub) {
      case 'status':
        _print('git status — ${link.fullName} (${link.branch})');
        final status = await github.status(link, host.files);
        status.describeLines().forEach(_print);
      case 'push':
        final message = _pendingCommitMessage ??
            'Update from Mm Code ${DateTime.now().toIso8601String()}';
        _print('git push — ${link.fullName} ကို တင်နေပါတယ်…');
        final sha = await github.push(link, host.files, message: message);
        _pendingCommitMessage = null;
        _print('✓ push ပြီးပါပြီ: ${sha.substring(0, 7)} "$message"');
        final skipped = GithubService.pushSkipped(host.files);
        if (skipped.isNotEmpty) {
          _print('ကျော်ခဲ့တဲ့ binary/ကြီးတဲ့ file: ${skipped.join(', ')}');
        }
      case 'pull':
        _print('git pull — ${link.fullName} ကနေ ယူနေပါတယ်…');
        final (files, skipped) = await github.cloneFiles(link);
        await host.replaceFiles(files);
        _print('✓ pull ပြီးပါပြီ: ${files.length} file'
            '${skipped.isEmpty ? '' : '၊ ကျော် ${skipped.length}'}');
      default:
        _print('git $sub ကို မပံ့ပိုးပါ — status/commit/push/pull/clone '
            'ပဲ ရပါတယ်', error: true);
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
        title: Text('Terminal · ${host.projectName}'),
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
                    '${_cwd.isEmpty ? '~' : _cwd} \$ ',
                    style: const TextStyle(
                        fontFamily: 'monospace', fontWeight: FontWeight.bold),
                  ),
                  Expanded(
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
