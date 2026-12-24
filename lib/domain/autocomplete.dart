import 'package:flutter/services.dart';

import '../models/models.dart';

/// VS Code-style autocomplete + Emmet snippets (pure logic, no widgets).
///
/// The editor asks [suggestionsFor] on every keystroke with the text
/// before the cursor; tapping a suggestion applies it with
/// [applyCompletion], which replaces the current partial token and
/// lands the cursor at the snippet's first placeholder (simplified
/// tab stop). Typing `>` to close an HTML opening tag is handled by
/// [autoCloseHtmlTag].

class CompletionItem {
  /// Chip label, e.g. `h1`, `console.log`, `print`.
  final String label;

  /// Text inserted in place of the partial token.
  final String insertText;

  /// Cursor offset inside [insertText] after insertion.
  final int cursorOffset;

  /// Short hint shown next to the label, e.g. `<h1></h1>`.
  final String detail;

  const CompletionItem(this.label, this.insertText, this.cursorOffset,
      [this.detail = '']);
}

/// The partial token ending at [cursor]: letters/digits/`_` plus
/// `.`/`>`/`!`/`:` so `console.lo`, `ul>li`, `!` and `html:5` are
/// single tokens. Returns (start, token); token may be empty.
(int, String) currentToken(String text, int cursor) {
  final int end = cursor.clamp(0, text.length);
  int start = end;
  while (start > 0) {
    final String c = text[start - 1];
    final int u = c.codeUnitAt(0);
    final bool ok = (u >= 0x41 && u <= 0x5A) ||
        (u >= 0x61 && u <= 0x7A) ||
        (u >= 0x30 && u <= 0x39) ||
        c == '_' ||
        c == '.' ||
        c == '>' ||
        c == '!' ||
        c == ':';
    if (!ok) break;
    start--;
  }
  // A leading '.' or '>' is punctuation, not part of the token.
  while (start < end && (text[start] == '.' || text[start] == '>')) {
    start++;
  }
  return (start, text.substring(start, end));
}

CompletionItem _fn(String label, [String detail = '']) =>
    CompletionItem(label, '$label()', label.length + 1, detail);

CompletionItem _kw(String label, [String detail = '']) =>
    CompletionItem(label, label, label.length, detail);

CompletionItem _snip(String label, String insert, int cursor,
        [String detail = '']) =>
    CompletionItem(label, insert, cursor, detail);

final List<CompletionItem> _python = <CompletionItem>[
  _fn('print'),
  _snip('input', 'input("")', 7),
  _snip('for', 'for i in range():', 15, 'for loop'),
  _snip('if', 'if :', 3, 'if block'),
  _snip('elif', 'elif :', 5),
  _snip('else', 'else:', 5),
  _snip('while', 'while :', 6, 'while loop'),
  _snip('def', 'def name():', 4, 'function'),
  _snip('class', 'class Name:', 6),
  _kw('return'),
  _kw('import'),
  _snip('from', 'from  import ', 5),
  _fn('len'),
  _fn('range'),
  _fn('int'),
  _fn('float'),
  _fn('str'),
  _fn('list'),
  _fn('dict'),
  _fn('sum'),
  _fn('max'),
  _fn('min'),
  _fn('sorted'),
  _fn('enumerate'),
  _fn('append', 'list.append(x)'),
  _kw('True'),
  _kw('False'),
  _kw('None'),
  _kw('and'),
  _kw('or'),
  _kw('not'),
  _kw('in'),
  _kw('break'),
  _kw('continue'),
  _kw('pass'),
  _snip('try', 'try:', 4),
  _snip('except', 'except Exception as e:', 23),
  _snip('with', 'with open("") as f:', 11),
  _snip('lambda', 'lambda x: x', 9),
];

final List<CompletionItem> _javascript = <CompletionItem>[
  _snip('console.log', 'console.log()', 12),
  _snip('console.error', 'console.error()', 14),
  _snip('const', 'const name = ', 6),
  _snip('let', 'let name = ', 4),
  _snip('var', 'var name = ', 4),
  _snip('function', 'function name() {\n  \n}', 9),
  _snip('if', 'if () {\n  \n}', 4),
  _snip('else', 'else {\n  \n}', 8),
  _snip('for', 'for (let i = 0; i < ; i++) {\n  \n}', 19, 'for loop'),
  _snip('while', 'while () {\n  \n}', 7),
  _kw('return'),
  _snip('prompt', 'prompt("")', 8),
  _snip('alert', 'alert("")', 7),
  _fn('parseInt'),
  _fn('parseFloat'),
  _fn('Number'),
  _fn('String'),
  _snip('document.getElementById', 'document.getElementById("")', 25),
  _snip('document.querySelector', 'document.querySelector("")', 24),
  _snip('addEventListener', 'addEventListener("click", function () {\n  \n})', 42),
  _snip('Math.random', 'Math.random()', 12),
  _snip('Math.floor', 'Math.floor()', 11),
  _kw('true'),
  _kw('false'),
  _kw('null'),
  _kw('undefined'),
  _kw('typeof'),
  _kw('new'),
  _snip('=>', '() => {\n  \n}', 1, 'arrow function'),
];

/// Emmet-style HTML abbreviations: `h1` -> `<h1>|</h1>`.
CompletionItem _tag(String name, [String attrs = '']) {
  final String open = attrs.isEmpty ? '<$name>' : '<$name $attrs>';
  return CompletionItem(
      name, '$open</$name>', open.length, '<$name></$name>');
}

final List<CompletionItem> _html = <CompletionItem>[
  _snip(
      '!',
      '<!DOCTYPE html>\n<html lang="my">\n<head>\n  <meta charset="utf-8">\n'
          '  <title></title>\n</head>\n<body>\n  \n</body>\n</html>',
      75,
      'HTML5 skeleton'),
  _snip(
      'html:5',
      '<!DOCTYPE html>\n<html lang="my">\n<head>\n  <meta charset="utf-8">\n'
          '  <title></title>\n</head>\n<body>\n  \n</body>\n</html>',
      75,
      'HTML5 skeleton'),
  _tag('h1'),
  _tag('h2'),
  _tag('h3'),
  _tag('h4'),
  _tag('h5'),
  _tag('h6'),
  _tag('p'),
  _tag('div'),
  _tag('span'),
  _tag('a', 'href=""'),
  _snip('img', '<img src="" alt="">', 10, '<img>'),
  _snip('ul>li', '<ul>\n  <li></li>\n</ul>', 11),
  _snip('ol>li', '<ol>\n  <li></li>\n</ol>', 11),
  _tag('ul'),
  _tag('ol'),
  _tag('li'),
  _snip('table>tr>td',
      '<table>\n  <tr>\n    <td></td>\n  </tr>\n</table>', 23),
  _tag('table'),
  _tag('tr'),
  _tag('td'),
  _tag('th'),
  _tag('form'),
  _snip('form>input', '<form>\n  <input type="text">\n</form>', 28),
  _snip('input', '<input type="text">', 19, '<input>'),
  _tag('button'),
  _tag('label'),
  _snip('select>option', '<select>\n  <option></option>\n</select>', 19),
  _tag('select'),
  _tag('option'),
  _tag('textarea'),
  _tag('header'),
  _tag('footer'),
  _tag('main'),
  _tag('section'),
  _tag('article'),
  _tag('nav'),
  _tag('strong'),
  _tag('em'),
  _snip('br', '<br>', 4),
  _snip('hr', '<hr>', 4),
  _snip('link', '<link rel="stylesheet" href="style.css">', 41),
  _tag('script', 'src=""'),
  _tag('style'),
  _tag('title'),
  _tag('body'),
  _tag('head'),
  _tag('html', 'lang="my"'),
  _snip('meta', '<meta charset="utf-8">', 22),
];

final List<CompletionItem> _css = <CompletionItem>[
  _snip('body', 'body {\n  \n}', 9, 'selector'),
  _snip('h1', 'h1 {\n  \n}', 7, 'selector'),
  _snip('p', 'p {\n  \n}', 6, 'selector'),
  _snip('button', 'button {\n  \n}', 11, 'selector'),
  _snip('.class', '.class {\n  \n}', 11, 'class selector'),
  _snip('#id', '#id {\n  \n}', 8, 'id selector'),
  _snip('@media', '@media (max-width: 600px) {\n  \n}', 29),
  _snip('color', 'color: ;', 7),
  _snip('background', 'background: ;', 12),
  _snip('background-color', 'background-color: ;', 18),
  _snip('font-size', 'font-size: px;', 11),
  _snip('font-family', 'font-family: sans-serif;', 13),
  _snip('font-weight', 'font-weight: bold;', 18),
  _snip('text-align', 'text-align: center;', 19),
  _snip('margin', 'margin: px;', 8),
  _snip('padding', 'padding: px;', 9),
  _snip('border', 'border: 1px solid ;', 18),
  _snip('border-radius', 'border-radius: px;', 15),
  _snip('width', 'width: px;', 7),
  _snip('height', 'height: px;', 8),
  _snip('display', 'display: flex;', 13),
  _snip('flex-direction', 'flex-direction: column;', 23),
  _snip('justify-content', 'justify-content: center;', 25),
  _snip('align-items', 'align-items: center;', 20),
  _snip('gap', 'gap: px;', 5),
];

final List<CompletionItem> _sql = <CompletionItem>[
  _snip('SELECT', 'SELECT * FROM ', 14),
  _kw('FROM'),
  _snip('WHERE', 'WHERE ', 6),
  _snip('INSERT', 'INSERT INTO  VALUES ()', 12),
  _snip('UPDATE', 'UPDATE  SET ', 7),
  _snip('DELETE', 'DELETE FROM ', 12),
  _snip('ORDER BY', 'ORDER BY ', 9),
  _kw('GROUP BY'),
  _snip('LIMIT', 'LIMIT 10', 8),
  _snip('JOIN', 'JOIN  ON ', 5),
  _kw('LEFT JOIN'),
  _kw('INNER JOIN'),
  _snip('CREATE TABLE', 'CREATE TABLE name (\n  id INTEGER PRIMARY KEY\n);', 13),
  _fn('COUNT'),
  _fn('SUM'),
  _fn('AVG'),
  _fn('MAX'),
  _fn('MIN'),
  _kw('DISTINCT'),
  _kw('AS'),
  _kw('AND'),
  _kw('OR'),
  _kw('NOT'),
  _kw('NULL'),
  _kw('LIKE'),
  _kw('BETWEEN'),
  _kw('IN'),
  _kw('DESC'),
  _kw('ASC'),
];

/// Suggestions for [language] given full [text] and [cursor] offset.
/// Empty when there is no partial token (nothing typed yet) so the
/// bar stays out of the way until the learner starts a word.
/// Strictly per-language: an HTML file only ever gets HTML
/// suggestions, a CSS file only CSS, Python only Python, etc.
/// (Previously style.css was tagged HTML and a brace heuristic
/// guessed CSS-vs-HTML, leaking suggestions across languages.)
List<CompletionItem> suggestionsFor(
    EditorLanguage language, String text, int cursor) {
  final (_, String token) = currentToken(text, cursor);
  if (token.isEmpty) return const <CompletionItem>[];
  final List<CompletionItem> pool;
  switch (language) {
    case EditorLanguage.python:
      pool = _python;
    case EditorLanguage.javascript:
    case EditorLanguage.webJavascript:
      pool = _javascript;
    case EditorLanguage.sql:
      pool = _sql;
    case EditorLanguage.html:
      pool = _html;
    case EditorLanguage.css:
      pool = _css;
  }
  final String lower = token.toLowerCase();
  final List<CompletionItem> starts = <CompletionItem>[];
  final List<CompletionItem> contains = <CompletionItem>[];
  for (final CompletionItem item in pool) {
    final String label = item.label.toLowerCase();
    // Already fully typed plain keyword: nothing to gain. Snippets
    // (print -> print(), ! -> skeleton) are still offered.
    if (label == lower && item.insertText == item.label) continue;
    if (label.startsWith(lower)) {
      starts.add(item);
    } else if (label.contains(lower)) {
      contains.add(item);
    }
  }
  return <CompletionItem>[...starts, ...contains].take(12).toList();
}

/// Applies [item]: replaces the partial token before the cursor with
/// the snippet and places the cursor at its placeholder.
TextEditingValue applyCompletion(TextEditingValue value, CompletionItem item) {
  final TextSelection sel = value.selection;
  final int cursor = sel.isValid ? sel.start : value.text.length;
  final (int start, _) = currentToken(value.text, cursor);
  final String newText = value.text.substring(0, start) +
      item.insertText +
      value.text.substring(cursor);
  return TextEditingValue(
    text: newText,
    selection: TextSelection.collapsed(offset: start + item.cursorOffset),
    composing: TextRange.empty,
  );
}

const Set<String> _voidTags = <String>{
  'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link',
  'meta', 'param', 'source', 'track', 'wbr',
};

/// After the user types `>` closing an opening tag `<h1>` (cursor
/// right after the `>`), returns the value with `</h1>` inserted and
/// the cursor between the tags. Null when not applicable: void tags
/// (`<br>`), self-closing (`<x/>`), closing tags (`</h1>`), comments
/// / doctype (`<!--`, `<!DOCTYPE`), or a closing tag already follows.
TextEditingValue? autoCloseHtmlTag(TextEditingValue value) {
  final TextSelection sel = value.selection;
  if (!sel.isValid || !sel.isCollapsed) return null;
  final int cursor = sel.start;
  final String text = value.text;
  if (cursor < 3 || text[cursor - 1] != '>') return null;
  final String before = text.substring(0, cursor - 1);
  final int lt = before.lastIndexOf('<');
  if (lt < 0) return null;
  final String inside = before.substring(lt + 1);
  if (inside.contains('>') || inside.contains('<')) return null;
  if (inside.startsWith('/') || inside.startsWith('!') ||
      inside.startsWith('?')) {
    return null;
  }
  if (inside.trimRight().endsWith('/')) return null; // self-closing
  final RegExpMatch? m =
      RegExp(r'^([A-Za-z][A-Za-z0-9-]*)').firstMatch(inside);
  if (m == null) return null;
  final String tag = m.group(1)!;
  if (_voidTags.contains(tag.toLowerCase())) return null;
  final String closing = '</$tag>';
  if (text.substring(cursor).startsWith(closing)) return null;
  return TextEditingValue(
    text: text.substring(0, cursor) + closing + text.substring(cursor),
    selection: TextSelection.collapsed(offset: cursor),
    composing: TextRange.empty,
  );
}
