/// Terminal command parsing + pure file commands (Smith,
/// 2026-12-25: "terminal ကနေ ... vs code လိုပါဆို").
///
/// HONESTY: this is NOT a real shell. There is no bash, no Node,
/// no process execution on the phone. It is a VS Code-style
/// terminal panel supporting a fixed command set mapped to app
/// features (project files, pip/micropip, npm download, GitHub
/// API, run current file). The UI labels it as such and `help`
/// lists exactly what works; unknown commands get a Burmese
/// explanation instead of fake shell output.
library;

/// One parsed command line.
class TerminalCommand {
  final String name;
  final List<String> args;

  /// Raw text after the command name (for echo / commit -m).
  final String rest;
  const TerminalCommand(this.name, this.args, this.rest);
}

/// Split a command line respecting single/double quotes.
List<String> splitTerminalArgs(String line) {
  final args = <String>[];
  final current = StringBuffer();
  String? quote;
  var hasToken = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (quote != null) {
      if (ch == quote) {
        quote = null;
      } else {
        current.write(ch);
      }
      hasToken = true;
    } else if (ch == '"' || ch == "'") {
      quote = ch;
      hasToken = true;
    } else if (ch == ' ' || ch == '\t') {
      if (hasToken || current.isNotEmpty) {
        args.add(current.toString());
        current.clear();
        hasToken = false;
      }
    } else {
      current.write(ch);
      hasToken = true;
    }
  }
  if (hasToken || current.isNotEmpty) args.add(current.toString());
  return args;
}

TerminalCommand? parseTerminalCommand(String line) {
  final trimmed = line.trim();
  if (trimmed.isEmpty) return null;
  final parts = splitTerminalArgs(trimmed);
  if (parts.isEmpty) return null;
  final name = parts.first.toLowerCase();
  final rest = trimmed.substring(parts.first.length).trim();
  return TerminalCommand(name, parts.skip(1).toList(), rest);
}

/// Commands the terminal really supports (help text + tests keep
/// this honest — every name here must be wired in the UI layer).
const List<String> kTerminalCommands = [
  'help',
  'ls',
  'cd',
  'pwd',
  'cat',
  'echo',
  'clear',
  'mkdir',
  'touch',
  'rm',
  'mv',
  'cp',
  'tree',
  'head',
  'tail',
  'grep',
  'wc',
  'date',
  'whoami',
  'history',
  'env',
  'pip',
  'npm',
  'npx',
  'yarn',
  'pnpm',
  'bun',
  'git',
  'python',
  'python3',
  'node',
  'vite',
  'run',
];

/// Split a command line on `&&` outside quotes
/// (`cd mm && npm install`).
List<String> splitCommandChain(String line) {
  final parts = <String>[];
  final current = StringBuffer();
  String? quote;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (quote != null) {
      current.write(ch);
      if (ch == quote) quote = null;
    } else if (ch == '"' || ch == "'") {
      quote = ch;
      current.write(ch);
    } else if (ch == '&' && i + 1 < line.length && line[i + 1] == '&') {
      parts.add(current.toString().trim());
      current.clear();
      i++; // skip second &
    } else {
      current.write(ch);
    }
  }
  parts.add(current.toString().trim());
  return parts.where((p) => p.isNotEmpty).toList();
}

/// Parse a trailing `> file` / `>> file` redirect outside quotes.
/// Returns (command, target, append); target null = no redirect.
({String command, String? target, bool append}) parseRedirect(
    String line) {
  String? quote;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (quote != null) {
      if (ch == quote) quote = null;
      continue;
    }
    if (ch == '"' || ch == "'") {
      quote = ch;
      continue;
    }
    if (ch == '>') {
      final append = i + 1 < line.length && line[i + 1] == '>';
      final rest = line.substring(i + (append ? 2 : 1)).trim();
      final target = splitTerminalArgs(rest).firstOrNull;
      if (target == null || target.isEmpty) {
        return (command: line, target: null, append: false);
      }
      return (
        command: line.substring(0, i).trim(),
        target: target,
        append: append,
      );
    }
  }
  return (command: line, target: null, append: false);
}

/// Is this a `--version`/`-v`/`-V`/`version` invocation?
bool isVersionArg(List<String> args) =>
    args.isNotEmpty &&
    const {'--version', '-v', '-V', 'version'}.contains(args.first);

/// Honest version line for a tool (Smith screenshot 2026-12-25:
/// `git --version` / `node --version` errored). There is no git
/// or Node binary on the phone — say what actually runs instead
/// of faking a version number.
String? toolVersionText(String name) {
  switch (name) {
    case 'git':
      return 'git (Mm Code GitHub API client — git binary မရှိပါ၊ '
          'status/commit/push/pull/clone က API နဲ့ အစစ် အလုပ်လုပ်ပါတယ်)';
    case 'node':
      return 'node (in-app JavaScript runtime — WebView JS engine၊ '
          'Node binary မရှိပါ။ node <file.js> run လို့ရပါတယ်)';
    case 'npm':
      return 'npm (Mm Code in-app package manager — create vite / '
          'install / run dev|build)';
    case 'yarn':
    case 'pnpm':
    case 'bun':
      return '$name (Mm Code in-app — npm command တွေဆီ map လုပ်ထားပါတယ်)';
    case 'npx':
      return 'npx (Mm Code in-app — create-vite ပဲ ပံ့ပိုးပါတယ်)';
    case 'python':
    case 'python3':
      return 'Python 3.14.2 (Pyodide 314.0.8, in-app WebAssembly)';
    case 'pip':
      return 'pip (micropip, Pyodide 314.0.8 — internet နဲ့ '
          'package download လုပ်ပါတယ်)';
    case 'vite':
      return 'vite (Mm Code in-app preview/build — dev server '
          'မရှိပါ၊ npm run dev က Preview page ဖွင့်ပါတယ်)';
    default:
      return null;
  }
}

/// `tree` output: indented folder/file listing under [dir].
List<String> terminalTree(Map<String, String> files, String dir) {
  final out = <String>[dir.isEmpty ? '.' : dir];
  void walk(String current, String prefix) {
    final children = terminalListDir(files, current);
    for (var i = 0; i < children.length; i++) {
      final child = children[i];
      final last = i == children.length - 1;
      out.add('$prefix${last ? '└── ' : '├── '}$child');
      if (child.endsWith('/')) {
        final name = child.substring(0, child.length - 1);
        walk(
          current.isEmpty ? name : '$current/$name',
          '$prefix${last ? '    ' : '│   '}',
        );
      }
    }
  }

  walk(dir, '');
  final fileCount =
      files.keys.where((p) => dir.isEmpty || p.startsWith('$dir/')).length;
  out.add('');
  out.add('$fileCount files');
  return out;
}

/// `grep [-i] pattern [path...]` hits as `path:line: text`.
List<String> terminalGrep(
  Map<String, String> files,
  String pattern, {
  bool caseSensitive = true,
  List<String> paths = const [],
}) {
  if (pattern.isEmpty) return const [];
  final needle = caseSensitive ? pattern : pattern.toLowerCase();
  final targets = paths.isEmpty ? (files.keys.toList()..sort()) : paths;
  final out = <String>[];
  for (final path in targets) {
    final content = files[path];
    if (content == null || content.startsWith('data:')) continue;
    final lines = content.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final hay = caseSensitive ? lines[i] : lines[i].toLowerCase();
      if (hay.contains(needle)) {
        out.add('$path:${i + 1}: ${lines[i].trim()}');
        if (out.length >= 200) {
          out.add('... (200 ကျော်လို့ ရပ်ထားပါတယ်)');
          return out;
        }
      }
    }
  }
  return out;
}

/// `wc` counts: lines, words, chars.
({int lines, int words, int chars}) terminalWc(String content) {
  final lines = content.isEmpty
      ? 0
      : '\n'.allMatches(content).length +
          (content.endsWith('\n') ? 0 : 1);
  final words = content.trim().isEmpty
      ? 0
      : content.trim().split(RegExp(r'\s+')).length;
  return (lines: lines, words: words, chars: content.length);
}

String terminalHelpText() => '''
Mm Code Terminal — real shell မဟုတ်ပါ၊ app feature တွေကို command နဲ့ သုံးတဲ့ panel ပါ။
(Not a real shell: a fixed command set mapped to app features.)

  help                      ဒီစာရင်း ပြမယ်
  ls [folder]               file/folder စာရင်း
  cd <folder> / cd ..       folder ပြောင်း
  pwd                       လက်ရှိ folder
  cat <file>                file အကြောင်းအရာ ပြမယ်
  echo <text>               စာသား ပြန်ပြမယ်
  clear                     terminal ရှင်းမယ်
  mkdir <folder>            folder အသစ် ဆောက်မယ်
  touch <file>              file အသစ် (ဗလာ) ဆောက်မယ်
  rm <file> / rm -r <folder>  file/folder ဖျက်မယ်
  mv <from> <to>            ရွှေ့/နာမည်ပြောင်း
  cp <from> <to>            ကူးမယ်
  tree [folder]             folder သစ်ပင်ပုံ ပြမယ်
  head/tail [-n N] <file>   အစ/အဆုံး N line ပြမယ်
  grep [-i] <text> [file]   project ထဲ ရှာမယ်
  wc <file>                 line/word/char ရေမယ်
  date / whoami / history   ရက်စွဲ / user / command မှတ်တမ်း
  env                       environment အချက်အလက် ပြမယ်
  git/node/npm/python/pip/vite --version
                            version ပြမယ် (in-app runtime အမှန်)
  cmd1 && cmd2              command ဆက်တိုက် run မယ်
  echo text > file.txt      output ကို file ထဲ ရေးမယ် (>> = ထပ်ဖြည့်)
  pip install <pkg>         Python package install (internet လို)
  pip list                  install ထားတဲ့ pip package တွေ
  npm create vite@latest <name> [-- --template react|vue|vanilla|react-ts|vue-ts]
                            Vite project အသစ် ဆောက်ပြီး editor ဖွင့်မယ်
                            (yarn/pnpm/bun create vite, npx create-vite လည်း ရတယ်)
  npm install               package.json ထဲက dependency တွေ download
                            (react/vue က bundled, vite က computer အတွက်)
  npm install <pkg>         npm package download (internet လို)
  npm list                  install ထားတဲ့ npm package တွေ
  npm uninstall <pkg>       npm package ဖြုတ်မယ်
  npm run dev               in-app Preview ဖွင့်မယ် (dev server မဟုတ်ပါ)
  npm run build             dist/index.html single-file bundle ထုတ်မယ်
  git status                GitHub repo နဲ့ ကွာခြားချက်
  git commit -m "message"   commit message မှတ်မယ်
  git push                  GitHub ကို တင်မယ် (API commit)
  git pull                  GitHub ကနေ ပြန်ယူမယ်
  git clone <owner/repo>    repo ကို project အဖြစ် ယူမယ်
  python/python3 [file.py]  Python file run မယ်
  node [file.js]            JavaScript file run မယ်
  run                       လက်ရှိ file ကို run/preview မယ်
''';

String unknownCommandText(String name) =>
    '"$name" command ကို မပံ့ပိုးပါ။ ဒီ terminal က real shell မဟုတ်ဘဲ '
    'app feature တွေအတွက်ပဲ ဖြစ်ပါတယ် — "help" ရိုက်ပြီး ရတဲ့ '
    'command တွေ ကြည့်ပါ။ (Unsupported command — type "help".)';

/// Normalize a terminal path against [cwd] ('' = project root).
/// Returns '' for root, or a slash path without leading/trailing
/// slash. `..` above root stays at root.
String resolveTerminalPath(String cwd, String arg) {
  final parts = <String>[];
  if (!arg.startsWith('/')) {
    parts.addAll(cwd.split('/').where((p) => p.isNotEmpty));
  }
  for (final part in arg.split('/')) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      if (parts.isNotEmpty) parts.removeLast();
    } else {
      parts.add(part);
    }
  }
  return parts.join('/');
}

/// Immediate children (folders first, then files) of [dir] in a
/// project files map. Folder names end with '/'.
List<String> terminalListDir(Map<String, String> files, String dir) {
  final prefix = dir.isEmpty ? '' : '$dir/';
  final folders = <String>{};
  final names = <String>[];
  for (final path in files.keys) {
    if (!path.startsWith(prefix)) continue;
    final rest = path.substring(prefix.length);
    if (rest.isEmpty) continue;
    final slash = rest.indexOf('/');
    if (slash >= 0) {
      folders.add('${rest.substring(0, slash)}/');
    } else {
      names.add(rest);
    }
  }
  final sortedFolders = folders.toList()..sort();
  names.sort();
  return [...sortedFolders, ...names];
}

bool terminalIsDir(Map<String, String> files, String dir) {
  if (dir.isEmpty) return true;
  final prefix = '$dir/';
  return files.keys.any((p) => p.startsWith(prefix));
}

/// `ls` output lines for [dir]; empty list when the folder does
/// not exist (caller prints the error).
List<String>? terminalLs(Map<String, String> files, String dir) {
  if (!terminalIsDir(files, dir)) return null;
  final children = terminalListDir(files, dir);
  if (children.isEmpty) return ['(ဘာမှ မရှိပါ / empty)'];
  return children;
}

/// `cat` output: file content, truncated honestly at [maxChars].
String? terminalCat(
  Map<String, String> files,
  String path, {
  int maxChars = 8000,
}) {
  final content = files[path];
  if (content == null) return null;
  if (content.startsWith('data:')) {
    return '(binary asset — ${content.length} chars data URI, '
        'terminal မှာ မပြပါ)';
  }
  if (content.length <= maxChars) return content;
  return '${content.substring(0, maxChars)}\n'
      '... (${content.length - maxChars} chars ကျန်သေးတယ်၊ '
      'editor မှာ ဖွင့်ကြည့်ပါ)';
}
