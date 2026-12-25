/// VS Code-style features (Smith, 2026-12-25: "Vs code လို
/// ဖြစ်ချင်တာပါ feature တေက အကုန်ပါ") — pure-Dart logic for
/// the Command Palette, workspace Search, Outline/breadcrumbs,
/// Problems panel and Format Document.
///
/// HONESTY: there is no language server in the app. Outline is
/// regex-based symbol extraction and Problems is a basic syntax
/// check (bracket/quote balance, JSON parse, HTML tag pairing,
/// Python block colon) — the UI labels it "basic check", never
/// full diagnostics.
library;

import 'dart:convert';

// ---------------------------------------------------------------------------
// Fuzzy matching (Command Palette / Quick Open)
// ---------------------------------------------------------------------------

/// Score [query] against [target] as a case-insensitive
/// subsequence match. Null = no match. Higher is better:
/// exact/prefix matches and word-boundary/consecutive hits win,
/// gaps and long targets lose a little.
int? fuzzyScore(String query, String target) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return 0;
  final t = target.toLowerCase();
  if (t == q) return 10000;
  var score = 0;
  if (t.startsWith(q)) score += 500;
  var ti = 0;
  var prevMatch = -2;
  for (var qi = 0; qi < q.length; qi++) {
    final ch = q[qi];
    var found = -1;
    for (var i = ti; i < t.length; i++) {
      if (t[i] == ch) {
        found = i;
        break;
      }
    }
    if (found < 0) return null;
    score += 10;
    if (found == prevMatch + 1) score += 15; // consecutive
    if (found == 0 ||
        ' /_-.>:'.contains(t[found - 1]) ||
        (target[found].toUpperCase() == target[found] &&
            target[found].toLowerCase() != target[found])) {
      score += 20; // word boundary / camelCase hump
    }
    score -= (found - ti).clamp(0, 10); // gap penalty, capped
    prevMatch = found;
    ti = found + 1;
  }
  score -= (t.length - q.length).clamp(0, 40);
  return score;
}

/// One Command Palette / Quick Open entry.
class PaletteItem {
  final String id;
  final String title;
  final String subtitle;
  final String keywords;
  const PaletteItem({
    required this.id,
    required this.title,
    this.subtitle = '',
    this.keywords = '',
  });
}

/// Rank [items] for [query] (title weighted over keywords).
/// Empty query keeps the given order.
List<PaletteItem> rankPaletteItems(List<PaletteItem> items, String query) {
  if (query.trim().isEmpty) return List.of(items);
  final scored = <(int, int, PaletteItem)>[];
  for (var i = 0; i < items.length; i++) {
    final item = items[i];
    final titleScore = fuzzyScore(query, item.title);
    final keywordScore = item.keywords.isEmpty
        ? null
        : fuzzyScore(query, item.keywords);
    final subtitleScore = item.subtitle.isEmpty
        ? null
        : fuzzyScore(query, item.subtitle);
    int? best;
    if (titleScore != null) best = titleScore + 100;
    if (keywordScore != null && (best == null || keywordScore > best)) {
      best = keywordScore;
    }
    if (subtitleScore != null &&
        (best == null || subtitleScore - 50 > best)) {
      best = subtitleScore - 50;
    }
    if (best != null) scored.add((best, i, item));
  }
  scored.sort((a, b) {
    final byScore = b.$1.compareTo(a.$1);
    return byScore != 0 ? byScore : a.$2.compareTo(b.$2);
  });
  return [for (final s in scored) s.$3];
}

// ---------------------------------------------------------------------------
// Workspace search
// ---------------------------------------------------------------------------

class SearchHit {
  final String path;
  final int line; // 1-based
  final int column; // 1-based
  final String preview;
  const SearchHit({
    required this.path,
    required this.line,
    required this.column,
    required this.preview,
  });
}

/// Search [query] across project [files] (VS Code Search panel).
/// Binary assets (data URIs) and .keep placeholders are skipped.
/// Results are capped at [limit] with the total in [SearchResult].
class SearchResult {
  final List<SearchHit> hits;
  final int total;
  const SearchResult(this.hits, this.total);
}

SearchResult searchProjectFiles(
  Map<String, String> files,
  String query, {
  bool caseSensitive = false,
  int limit = 300,
}) {
  final q = query.trim();
  if (q.isEmpty) return const SearchResult([], 0);
  final needle = caseSensitive ? q : q.toLowerCase();
  final hits = <SearchHit>[];
  var total = 0;
  final paths = files.keys.toList()..sort();
  for (final path in paths) {
    final content = files[path]!;
    if (content.startsWith('data:') || path.endsWith('/.keep')) continue;
    final lines = content.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final hay = caseSensitive ? lines[i] : lines[i].toLowerCase();
      var from = 0;
      while (true) {
        final at = hay.indexOf(needle, from);
        if (at < 0) break;
        total++;
        if (hits.length < limit) {
          hits.add(SearchHit(
            path: path,
            line: i + 1,
            column: at + 1,
            preview: lines[i].trim(),
          ));
        }
        from = at + needle.length;
      }
    }
  }
  return SearchResult(hits, total);
}

// ---------------------------------------------------------------------------
// Outline / breadcrumbs
// ---------------------------------------------------------------------------

class OutlineSymbol {
  final String name;
  final String kind; // function/class/component/method/selector/heading/…
  final int line; // 1-based
  final String detail;
  const OutlineSymbol({
    required this.name,
    required this.kind,
    required this.line,
    this.detail = '',
  });
}

String _extOf(String path) {
  final name = path.split('/').last;
  final dot = name.lastIndexOf('.');
  return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
}

/// Regex-based outline for [path]/[text] (no language server —
/// labelled as such in the UI).
List<OutlineSymbol> outlineSymbols(String path, String text) {
  final ext = _extOf(path);
  final lines = text.split('\n');
  final out = <OutlineSymbol>[];
  void add(String name, String kind, int line, [String detail = '']) {
    if (name.trim().isEmpty) return;
    out.add(OutlineSymbol(
      name: name.trim(),
      kind: kind,
      line: line,
      detail: detail,
    ));
  }

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final trimmed = line.trim();
    final lineNo = i + 1;
    switch (ext) {
      case 'py':
        var m = RegExp(r'^(async\s+)?def\s+([A-Za-z_]\w*)\s*\(([^)]*)\)')
            .firstMatch(trimmed);
        if (m != null) {
          final indent = line.length - line.trimLeft().length;
          add(m.group(2)!, indent > 0 ? 'method' : 'function', lineNo,
              '(${m.group(3)})');
          break;
        }
        m = RegExp(r'^class\s+([A-Za-z_]\w*)').firstMatch(trimmed);
        if (m != null) add(m.group(1)!, 'class', lineNo);
      case 'js':
      case 'jsx':
      case 'ts':
      case 'tsx':
      case 'mjs':
      case 'vue':
        var m = RegExp(
                r'^(?:export\s+(?:default\s+)?)?(?:async\s+)?function\s*\*?\s*([A-Za-z_$][\w$]*)')
            .firstMatch(trimmed);
        if (m != null) {
          final name = m.group(1)!;
          add(name,
              name[0].toUpperCase() == name[0] ? 'component' : 'function',
              lineNo);
          break;
        }
        m = RegExp(r'^(?:export\s+(?:default\s+)?)?class\s+([A-Za-z_$][\w$]*)')
            .firstMatch(trimmed);
        if (m != null) {
          add(m.group(1)!, 'class', lineNo);
          break;
        }
        m = RegExp(
                r'^(?:export\s+)?(?:const|let|var)\s+([A-Za-z_$][\w$]*)\s*(?::[^=]+)?=\s*(?:async\s*)?(?:\([^)]*\)|[A-Za-z_$][\w$]*)\s*=>')
            .firstMatch(trimmed);
        if (m != null) {
          final name = m.group(1)!;
          add(name,
              name[0].toUpperCase() == name[0] ? 'component' : 'function',
              lineNo);
          break;
        }
        // Object/class methods: `  name(args) {` (Vue methods too).
        m = RegExp(r'^(?:async\s+)?([A-Za-z_$][\w$]*)\s*\([^)]*\)\s*\{')
            .firstMatch(trimmed);
        if (m != null &&
            !const {'if', 'for', 'while', 'switch', 'catch', 'return'}
                .contains(m.group(1)) &&
            line.startsWith(RegExp(r'\s'))) {
          add(m.group(1)!, 'method', lineNo);
        }
      case 'css':
        if (trimmed.endsWith('{') && !trimmed.startsWith('@')) {
          add(trimmed.substring(0, trimmed.length - 1), 'selector', lineNo);
        } else if (trimmed.startsWith('@media') ||
            trimmed.startsWith('@keyframes')) {
          add(trimmed.replaceAll('{', ''), 'at-rule', lineNo);
        }
      case 'html':
      case 'htm':
        final m = RegExp(r'<(h[1-6]|title|header|main|section|footer|nav)\b[^>]*>([^<]*)',
                caseSensitive: false)
            .firstMatch(line);
        if (m != null) {
          final label = m.group(2)!.trim();
          add(label.isEmpty ? '<${m.group(1)}>' : label, 'heading', lineNo,
              m.group(1)!);
        }
      case 'sql':
        final m = RegExp(
                r'CREATE\s+(?:TABLE|VIEW|INDEX)\s+(?:IF\s+NOT\s+EXISTS\s+)?([A-Za-z_][\w.]*)',
                caseSensitive: false)
            .firstMatch(line);
        if (m != null) add(m.group(1)!, 'table', lineNo);
      case 'json':
        // Top-level keys only (indent of exactly one level).
        final m = RegExp(r'^(\s{2}|\t)"([^"]+)"\s*:').firstMatch(line);
        if (m != null) add(m.group(2)!, 'key', lineNo);
      case 'md':
        final m = RegExp(r'^(#{1,6})\s+(.+)$').firstMatch(trimmed);
        if (m != null) add(m.group(2)!, 'heading', lineNo, m.group(1)!);
      default:
        break;
    }
  }
  return out;
}

/// Breadcrumb segments for [path] (+ current symbol name).
List<String> breadcrumbsFor(String path, {String? symbol}) {
  final parts = path.split('/').where((p) => p.isNotEmpty).toList();
  if (symbol != null && symbol.isNotEmpty) parts.add(symbol);
  return parts;
}

/// Symbol containing [line] (last symbol at or before it).
OutlineSymbol? symbolAtLine(List<OutlineSymbol> symbols, int line) {
  OutlineSymbol? current;
  for (final s in symbols) {
    if (s.line <= line) {
      current = s;
    } else {
      break;
    }
  }
  return current;
}

// ---------------------------------------------------------------------------
// Problems (basic syntax check — NOT a language server)
// ---------------------------------------------------------------------------

class CodeProblem {
  final String path;
  final int line; // 1-based
  final int column; // 1-based
  final String message;
  final bool isError;
  const CodeProblem({
    required this.path,
    required this.line,
    required this.column,
    required this.message,
    this.isError = true,
  });
}

/// Mask strings/comments with spaces (newlines kept) so bracket
/// scans ignore their contents. Rough by design (regex literals,
/// f-string expressions can fool it) — same trade-off as the
/// editor's bracket matching.
String _mask(String text, String ext) {
  final out = text.split('');
  void blank(int from, int to) {
    for (var i = from; i < to && i < text.length; i++) {
      if (out[i] != '\n') out[i] = ' ';
    }
  }

  final slashLine = const {'js', 'jsx', 'ts', 'tsx', 'mjs', 'vue', 'css'}
      .contains(ext);
  final hashLine = ext == 'py';
  final dashLine = ext == 'sql';
  final blockComment = slashLine || ext == 'sql';
  final htmlComment = ext == 'html' || ext == 'vue';
  var i = 0;
  while (i < text.length) {
    final ch = text[i];
    final next = i + 1 < text.length ? text[i + 1] : '';
    if ((slashLine && ch == '/' && next == '/') ||
        (hashLine && ch == '#') ||
        (dashLine && ch == '-' && next == '-')) {
      var j = i;
      while (j < text.length && text[j] != '\n') {
        j++;
      }
      blank(i, j);
      i = j;
      continue;
    }
    if (blockComment && ch == '/' && next == '*') {
      final close = text.indexOf('*/', i + 2);
      final j = close < 0 ? text.length : close + 2;
      blank(i, j);
      i = j;
      continue;
    }
    if (htmlComment && text.startsWith('<!--', i)) {
      final close = text.indexOf('-->', i + 4);
      final j = close < 0 ? text.length : close + 3;
      blank(i, j);
      i = j;
      continue;
    }
    if (ext == 'py' &&
        (text.startsWith("'''", i) || text.startsWith('"""', i))) {
      final marker = text.substring(i, i + 3);
      final close = text.indexOf(marker, i + 3);
      final j = close < 0 ? text.length : close + 3;
      blank(i, j);
      i = j;
      continue;
    }
    if (ch == '"' || ch == "'" || (ch == '`' && slashLine)) {
      var j = i + 1;
      var closed = false;
      while (j < text.length) {
        final c = text[j];
        if (c == '\\' && ext != 'sql' && ext != 'html') {
          j += 2;
          continue;
        }
        if (c == ch) {
          if (ext == 'sql' && j + 1 < text.length && text[j + 1] == ch) {
            j += 2;
            continue;
          }
          closed = true;
          j++;
          break;
        }
        if (c == '\n' && ch != '`') break;
        j++;
      }
      // Unterminated string: leave the opening quote visible so
      // checkFile can report it; mask the rest of the span.
      if (closed) {
        blank(i, j);
      } else {
        blank(i + 1, j);
        out[i] = '\u0001'; // marker: unterminated quote here
      }
      i = j;
      continue;
    }
    i++;
  }
  return out.join();
}

({int line, int column}) _lineCol(String text, int offset) {
  var line = 1;
  var start = 0;
  final at = offset.clamp(0, text.length);
  for (var i = 0; i < at; i++) {
    if (text[i] == '\n') {
      line++;
      start = i + 1;
    }
  }
  return (line: line, column: at - start + 1);
}

/// Basic syntax problems in one file.
List<CodeProblem> checkFile(String path, String text) {
  final ext = _extOf(path);
  if (text.startsWith('data:') || path.endsWith('/.keep')) return const [];
  final problems = <CodeProblem>[];
  void report(int offset, String message, {bool isError = true}) {
    final pos = _lineCol(text, offset);
    problems.add(CodeProblem(
      path: path,
      line: pos.line,
      column: pos.column,
      message: message,
      isError: isError,
    ));
  }

  if (ext == 'json') {
    if (text.trim().isEmpty) return const [];
    try {
      jsonDecode(text);
    } on FormatException catch (e) {
      report(e.offset ?? 0, 'JSON မမှန်ပါ: ${e.message}');
    }
    return problems;
  }

  const checkable = {
    'py', 'js', 'jsx', 'ts', 'tsx', 'mjs', 'vue', 'css', 'html', 'sql',
  };
  if (!checkable.contains(ext)) return const [];

  final masked = _mask(text, ext);

  // Unterminated strings (marker left by _mask).
  for (var i = 0; i < masked.length; i++) {
    if (masked[i] == '\u0001') {
      report(i, 'String quote မပိတ်ရသေးပါ (unterminated string)');
    }
  }

  // Bracket balance (JSX angle brackets are not checked — too
  // many false positives with comparisons/generics).
  const openToClose = {'(': ')', '[': ']', '{': '}'};
  const closeToOpen = {')': '(', ']': '[', '}': '{'};
  final stack = <(String, int)>[];
  for (var i = 0; i < masked.length; i++) {
    final ch = masked[i];
    if (openToClose.containsKey(ch)) {
      stack.add((ch, i));
    } else if (closeToOpen.containsKey(ch)) {
      if (stack.isEmpty) {
        report(i, '"$ch" အပိတ်က အဖွင့်မရှိဘဲ ပိုနေပါတယ်');
      } else if (stack.last.$1 != closeToOpen[ch]) {
        report(i,
            '"$ch" က "${stack.last.$1}" နဲ့ မကိုက်ပါ (mismatched bracket)');
        stack.removeLast();
      } else {
        stack.removeLast();
      }
    }
  }
  for (final (ch, at) in stack) {
    report(at, '"$ch" မပိတ်ရသေးပါ — "${openToClose[ch]}" လိုပါတယ်');
  }

  if (ext == 'py') {
    // Block opener without colon: `def f()` / `if x` at line end.
    final lines = text.split('\n');
    var offset = 0;
    for (final line in lines) {
      final trimmed = line.trim();
      if (RegExp(r'^(async\s+)?(def|class)\s+\w+\s*(\([^)]*\))?$')
              .hasMatch(trimmed) ||
          RegExp(r'^(if|elif|for|while|with)\s+.+[^:]$')
                  .hasMatch(trimmed) &&
              !trimmed.contains('=') &&
              !trimmed.endsWith('\\') &&
              !trimmed.endsWith(',')) {
        // Only flag the clear-cut def/class case + if/for/while
        // without any colon on the line.
        if (!trimmed.contains(':')) {
          report(offset + line.indexOf(trimmed),
              'Block အဆုံးမှာ ":" လိုပါတယ် (missing colon)');
        }
      }
      offset += line.length + 1;
    }
  }

  if (ext == 'html' || ext == 'vue') {
    const voidTags = {
      'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input',
      'link', 'meta', 'param', 'source', 'track', 'wbr',
    };
    final tagPattern = RegExp(r'<(/?)([A-Za-z][A-Za-z0-9-]*)[^>]*?(/?)>');
    final tagStack = <(String, int)>[];
    for (final m in tagPattern.allMatches(masked)) {
      final closing = m.group(1) == '/';
      final tag = m.group(2)!.toLowerCase();
      final selfClosing = m.group(3) == '/';
      if (!closing) {
        if (!selfClosing && !voidTags.contains(tag)) {
          tagStack.add((tag, m.start));
        }
        continue;
      }
      var found = -1;
      for (var i = tagStack.length - 1; i >= 0; i--) {
        if (tagStack[i].$1 == tag) {
          found = i;
          break;
        }
      }
      if (found < 0) {
        report(m.start, '</$tag> အပိတ်က အဖွင့်မရှိပါ');
      } else {
        // Inner tags left unclosed before this closer.
        for (var i = tagStack.length - 1; i > found; i--) {
          report(tagStack[i].$2, '<${tagStack[i].$1}> မပိတ်ရသေးပါ',
              isError: false);
        }
        tagStack.removeRange(found, tagStack.length);
      }
    }
    for (final (tag, at) in tagStack) {
      if (tag == 'html' || tag == 'body') continue; // often implied
      report(at, '<$tag> မပိတ်ရသေးပါ', isError: false);
    }
  }

  problems.sort((a, b) {
    final byLine = a.line.compareTo(b.line);
    return byLine != 0 ? byLine : a.column.compareTo(b.column);
  });
  return problems;
}

/// Problems across all project files, sorted by path then line.
List<CodeProblem> checkProjectProblems(Map<String, String> files) {
  final paths = files.keys.toList()..sort();
  return [
    for (final path in paths) ...checkFile(path, files[path]!),
  ];
}

// ---------------------------------------------------------------------------
// Format document (conservative, in-app — no prettier/black)
// ---------------------------------------------------------------------------

/// Format [text] for [path]. Conservative on purpose: JSON is
/// pretty-printed for real; brace languages are re-indented by
/// brace depth (line contents preserved); everything gets
/// trailing-space trim, max one blank line, final newline.
/// Strings containing braces can mis-indent following lines —
/// the UI says "basic format", and undo restores.
String formatCode(String path, String text, {int tabSize = 2}) {
  final ext = _extOf(path);
  if (ext == 'json' && text.trim().isNotEmpty) {
    try {
      final decoded = jsonDecode(text);
      return '${const JsonEncoder.withIndent('  ').convert(decoded)}\n';
    } on FormatException {
      // Fall through to generic cleanup; Problems shows the error.
    }
  }
  final indentUnit = ' ' * tabSize.clamp(1, 8);
  final braceLang = const {'js', 'jsx', 'ts', 'tsx', 'mjs', 'css', 'vue'}
      .contains(ext);
  final out = <String>[];
  var depth = 0;
  var blankRun = 0;
  for (final raw in text.split('\n')) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      blankRun++;
      if (blankRun <= 1 && out.isNotEmpty) out.add('');
      continue;
    }
    blankRun = 0;
    if (!braceLang) {
      out.add(raw.trimRight());
      continue;
    }
    var lineDepth = depth;
    if (trimmed.startsWith('}') ||
        trimmed.startsWith(']') ||
        trimmed.startsWith(')')) {
      lineDepth = (depth - 1).clamp(0, 99);
    }
    out.add('${indentUnit * lineDepth}$trimmed');
    // Net brace delta, ignoring braces in strings/comments.
    final masked = _mask(trimmed, ext == 'vue' ? 'js' : ext);
    for (var i = 0; i < masked.length; i++) {
      final ch = masked[i];
      if (ch == '{' || ch == '[' || ch == '(') depth++;
      if (ch == '}' || ch == ']' || ch == ')') depth--;
    }
    if (depth < 0) depth = 0;
  }
  while (out.isNotEmpty && out.last.isEmpty) {
    out.removeLast();
  }
  return '${out.join('\n')}\n';
}
