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
  'pip',
  'npm',
  'npx',
  'yarn',
  'pnpm',
  'git',
  'python',
  'node',
  'run',
];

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
  pip install <pkg>         Python package install (internet လို)
  pip list                  install ထားတဲ့ pip package တွေ
  npm create vite@latest <name> [-- --template react|vue|vanilla|react-ts|vue-ts]
                            Vite project အသစ် ဆောက်ပြီး editor ဖွင့်မယ်
                            (yarn/pnpm create vite, npx create-vite လည်း ရတယ်)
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
  python [file.py]          Python file run မယ်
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
