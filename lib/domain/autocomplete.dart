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
/// `.`/`>`/`!`/`:`/`-`/`@`/`#`/`$`/`*` so `console.lo`, `ul>li`,
/// `!`, `html:5`, `font-size`, `@media`, `#id`, `.class` and
/// `li*3` are single tokens. Returns (start, token); token may be
/// empty.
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
        c == ':' ||
        c == '-' ||
        c == '@' ||
        c == '#' ||
        c == r'$' ||
        c == '*';
    if (!ok) break;
    start--;
  }
  // A leading '>' is punctuation, not part of the token. A leading
  // '.' is kept: it is part of CSS class selectors (`.class`), and
  // applying a completion must replace it too.
  while (start < end && text[start] == '>') {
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
  _snip('except', 'except Exception as e:', 22),
  _snip('with', 'with open("") as f:', 11),
  _snip('lambda', 'lambda x: x', 9),
  // v1.1.0 expansion.
  _snip('main', 'if __name__ == "__main__":\n    ', 31, 'main guard'),
  _snip('__init__', 'def __init__(self):\n    ', 24, 'constructor'),
  _snip('fstring', 'f""', 2, 'f-string'),
  _snip('forin', 'for item in items:', 4, 'for each item'),
  _snip('listcomp', '[x for x in items]', 12, 'list comprehension'),
  _snip('dictcomp', '{k: v for k, v in items}', 18, 'dict comprehension'),
  _snip('tryfinally', 'try:\n    \nfinally:\n    ', 9),
  _snip('open', 'open("")', 6, 'open a file'),
  _snip('math', 'import math', 11),
  _snip('random', 'import random', 13),
  _fn('zip'),
  _fn('abs'),
  _fn('round'),
  _fn('type'),
  _fn('isinstance'),
  _fn('set'),
  _fn('tuple'),
  _fn('bool'),
  _fn('split', 'text.split()'),
  _fn('join', '",".join(items)'),
  _fn('strip'),
  _fn('upper'),
  _fn('lower'),
  _fn('replace'),
  _fn('startswith'),
  _fn('endswith'),
  _fn('find'),
  _fn('count'),
  _fn('index'),
  _fn('sort'),
  _fn('reverse'),
  _fn('pop'),
  _fn('remove'),
  _fn('extend'),
  _fn('insert'),
  _fn('keys', 'dict.keys()'),
  _fn('values', 'dict.values()'),
  _fn('items', 'dict.items()'),
  _fn('get', 'dict.get(key)'),
  _fn('read'),
  _fn('write'),
  _fn('close'),
  _kw('assert'),
  _kw('yield'),
  _kw('async'),
  _kw('await'),
  _kw('del'),
  _kw('raise'),
  _kw('global'),
  _kw('finally'),
  _kw('is'),
  _kw('as'),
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
  // v1.1.0 expansion.
  _snip('console.warn', 'console.warn()', 13),
  _snip('console.table', 'console.table()', 14),
  _snip('document.querySelectorAll', 'document.querySelectorAll("")', 27),
  _snip('document.createElement', 'document.createElement("")', 24),
  _snip('localStorage.getItem', 'localStorage.getItem("")', 22),
  _snip('localStorage.setItem', 'localStorage.setItem("", )', 22),
  _snip('Math.max', 'Math.max()', 9),
  _snip('Math.min', 'Math.min()', 9),
  _snip('Math.round', 'Math.round()', 11),
  _snip('JSON.parse', 'JSON.parse()', 11),
  _snip('JSON.stringify', 'JSON.stringify()', 15),
  _snip('setTimeout', 'setTimeout(function () {\n  \n}, 1000)', 27),
  _snip('setInterval', 'setInterval(function () {\n  \n}, 1000)', 28),
  _snip('forof', 'for (const item of items) {\n  \n}', 11, 'for each item'),
  _snip('forEach', 'forEach(function (item) {\n  \n})', 28),
  _snip('class', 'class Name {\n  \n}', 6),
  _snip('constructor', 'constructor() {\n    \n  }', 20),
  _snip('try', 'try {\n  \n} catch (e) {\n  \n}', 8),
  _snip('switch', 'switch () {\n  case :\n    break;\n  default:\n}', 8),
  _snip('fetch',
      'fetch("")\n  .then(response => response.json())\n'
          '  .then(data => {\n    \n  });',
      7),
  _snip('template', '``', 1, 'template literal'),
  _snip('arrow', '() => {\n  \n}', 1, 'arrow function'),
  _snip('onclick', 'onclick = function () {\n  \n}', 26),
  _snip('Date', 'new Date()', 10),
  _fn('push'),
  _fn('pop'),
  _fn('map'),
  _fn('filter'),
  _fn('includes'),
  _fn('indexOf'),
  _fn('join'),
  _fn('split'),
  _fn('slice'),
  _fn('trim'),
  _fn('toUpperCase'),
  _fn('toLowerCase'),
  _fn('replace'),
  _fn('startsWith'),
  _fn('endsWith'),
  _fn('charAt'),
  _kw('length'),
  _kw('innerHTML'),
  _kw('textContent'),
  _kw('value'),
  _kw('this'),
  _kw('extends'),
  _kw('async'),
  _kw('await'),
  _kw('finally'),
  _kw('throw'),
  _kw('case'),
  _kw('break'),
  _kw('continue'),
  _kw('default'),
  _kw('of'),
  _kw('instanceof'),
  _kw('delete'),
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
  _snip('link', '<link rel="stylesheet" href="style.css">', 40),
  _tag('script', 'src=""'),
  _tag('style'),
  _tag('title'),
  _tag('body'),
  _tag('head'),
  _tag('html', 'lang="my"'),
  _snip('meta', '<meta charset="utf-8">', 22),
  // v1.1.0 expansion: more tags, Emmet combos and attributes.
  _tag('aside'),
  _tag('figure'),
  _tag('figcaption'),
  _tag('blockquote'),
  _tag('pre'),
  _tag('code'),
  _tag('small'),
  _tag('mark'),
  _tag('details'),
  _tag('summary'),
  _tag('dialog'),
  _tag('canvas'),
  _tag('fieldset'),
  _tag('legend'),
  _tag('datalist'),
  _tag('output'),
  _tag('address'),
  _tag('time'),
  _tag('abbr'),
  _tag('cite'),
  _tag('q'),
  _tag('dl'),
  _tag('dt'),
  _tag('dd'),
  _tag('caption'),
  _tag('thead'),
  _tag('tbody'),
  _tag('tfoot'),
  _tag('sub'),
  _tag('sup'),
  _tag('i'),
  _tag('b'),
  _tag('u'),
  _tag('s'),
  _tag('progress'),
  _tag('meter'),
  _snip('div>h1', '<div>\n  <h1></h1>\n</div>', 13),
  _snip('div>p', '<div>\n  <p></p>\n</div>', 11),
  _snip('nav>ul>li', '<nav>\n  <ul>\n    <li></li>\n  </ul>\n</nav>', 22),
  _snip('header>nav', '<header>\n  <nav></nav>\n</header>', 16),
  _snip('form>label', '<form>\n  <label></label>\n</form>', 17),
  _snip('li*3', '<li></li>\n<li></li>\n<li></li>', 4),
  _snip('ul>li*3', '<ul>\n  <li></li>\n  <li></li>\n  <li></li>\n</ul>', 11),
  _snip('div.container', '<div class="container">\n  \n</div>', 26),
  _snip('div#app', '<div id="app">\n  \n</div>', 17),
  _snip('a:link', '<a href="https://"></a>', 17),
  _snip('input:email', '<input type="email">', 19),
  _snip('input:password', '<input type="password">', 22),
  _snip('input:checkbox', '<input type="checkbox">', 22),
  _snip('input:submit', '<input type="submit" value="">', 29),
  _snip('button:submit', '<button type="submit"></button>', 22),
  _snip('link:css', '<link rel="stylesheet" href="style.css">', 40),
  _snip('script:src', '<script src=""></script>', 13),
  _snip('meta:vp',
      '<meta name="viewport" '
          'content="width=device-width, initial-scale=1">',
      67),
  _snip('form:post', '<form method="post">\n  \n</form>', 23),
  _snip('video', '<video controls>\n  \n</video>', 19),
  _snip('audio', '<audio controls>\n  \n</audio>', 19),
  _snip('iframe', '<iframe src=""></iframe>', 13),
  _snip('source', '<source src="">', 13),
  _snip('comment', '<!--  -->', 5, 'HTML comment'),
  _snip('class', 'class=""', 7, 'attribute'),
  _snip('id', 'id=""', 4, 'attribute'),
  _snip('href', 'href=""', 6, 'attribute'),
  _snip('src', 'src=""', 5, 'attribute'),
  _snip('alt', 'alt=""', 5, 'attribute'),
  _snip('placeholder', 'placeholder=""', 13, 'attribute'),
  _snip('target', 'target="_blank"', 15, 'attribute'),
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
  _snip('justify-content', 'justify-content: center;', 24),
  _snip('align-items', 'align-items: center;', 20),
  _snip('gap', 'gap: px;', 5),
  // v1.1.0 expansion: more selectors and properties. Property
  // snippets land the cursor at the value, before any preset.
  _snip('div', 'div {\n  \n}', 8, 'selector'),
  _snip('span', 'span {\n  \n}', 9, 'selector'),
  _snip('a', 'a {\n  \n}', 6, 'selector'),
  _snip('ul', 'ul {\n  \n}', 7, 'selector'),
  _snip('li', 'li {\n  \n}', 7, 'selector'),
  _snip('img', 'img {\n  \n}', 8, 'selector'),
  _snip('input', 'input {\n  \n}', 10, 'selector'),
  _snip('header', 'header {\n  \n}', 11, 'selector'),
  _snip('footer', 'footer {\n  \n}', 11, 'selector'),
  _snip('nav', 'nav {\n  \n}', 8, 'selector'),
  _snip('section', 'section {\n  \n}', 12, 'selector'),
  _snip('*', '* {\n  \n}', 6, 'all elements'),
  _snip(':hover', ':hover {\n  \n}', 11, 'hover state'),
  _snip('a:hover', 'a:hover {\n  \n}', 12, 'link hover'),
  _snip('.container', '.container {\n  \n}', 15, 'class selector'),
  _snip('.btn', '.btn {\n  \n}', 9, 'class selector'),
  _snip('.card', '.card {\n  \n}', 10, 'class selector'),
  _snip(':root', ':root {\n  --main: ;\n}', 18, 'CSS variables'),
  _snip('@keyframes', '@keyframes name {\n  from { }\n  to { }\n}', 11),
  _snip('@import', '@import url("");', 13),
  _snip('@font-face',
      '@font-face {\n  font-family: ;\n  src: url("");\n}', 28),
  _snip('center',
      'display: flex;\n  justify-content: center;\n'
          '  align-items: center;',
      64, 'flex centre'),
  _snip('grid', 'display: grid;', 13),
  _snip('position', 'position: relative;', 10),
  _snip('top', 'top: ;', 5),
  _snip('right', 'right: ;', 7),
  _snip('bottom', 'bottom: ;', 8),
  _snip('left', 'left: ;', 6),
  _snip('z-index', 'z-index: ;', 9),
  _snip('opacity', 'opacity: ;', 9),
  _snip('overflow', 'overflow: hidden;', 10),
  _snip('cursor', 'cursor: pointer;', 8),
  _snip('box-sizing', 'box-sizing: border-box;', 12),
  _snip('max-width', 'max-width: px;', 11),
  _snip('min-width', 'min-width: px;', 11),
  _snip('min-height', 'min-height: px;', 12),
  _snip('max-height', 'max-height: px;', 12),
  _snip('line-height', 'line-height: 1.5;', 13),
  _snip('letter-spacing', 'letter-spacing: px;', 16),
  _snip('text-decoration', 'text-decoration: none;', 17),
  _snip('list-style', 'list-style: none;', 12),
  _snip('object-fit', 'object-fit: cover;', 12),
  _snip('transform', 'transform: ;', 11),
  _snip('transition', 'transition: all 0.3s;', 12),
  _snip('animation', 'animation: ;', 11),
  _snip('box-shadow', 'box-shadow: ;', 12),
  _snip('outline', 'outline: none;', 9),
  _snip('visibility', 'visibility: hidden;', 12),
  _snip('white-space', 'white-space: nowrap;', 13),
  _snip('vertical-align', 'vertical-align: middle;', 16),
  _snip('float', 'float: left;', 7),
  _snip('clear', 'clear: both;', 7),
  _snip('grid-template-columns',
      'grid-template-columns: repeat(3, 1fr);', 23),
  _snip('grid-template-rows', 'grid-template-rows: ;', 20),
  _snip('flex-wrap', 'flex-wrap: wrap;', 11),
  _snip('flex', 'flex: 1;', 6),
  _snip('order', 'order: ;', 7),
  _snip('align-self', 'align-self: center;', 12),
  _snip('justify-items', 'justify-items: center;', 15),
  _snip('place-items', 'place-items: center;', 13),
  _snip('background-image', 'background-image: url("");', 23),
  _snip('background-size', 'background-size: cover;', 17),
  _snip('background-position', 'background-position: center;', 21),
  _snip('background-repeat', 'background-repeat: no-repeat;', 19),
  _snip('font-style', 'font-style: italic;', 12),
  _snip('text-transform', 'text-transform: uppercase;', 16),
  _snip('border-color', 'border-color: ;', 14),
  _snip('border-style', 'border-style: solid;', 14),
  _snip('border-width', 'border-width: px;', 14),
  _snip('margin-top', 'margin-top: px;', 12),
  _snip('margin-bottom', 'margin-bottom: px;', 15),
  _snip('margin-left', 'margin-left: px;', 13),
  _snip('margin-right', 'margin-right: px;', 14),
  _snip('padding-top', 'padding-top: px;', 13),
  _snip('padding-bottom', 'padding-bottom: px;', 16),
  _snip('padding-left', 'padding-left: px;', 14),
  _snip('padding-right', 'padding-right: px;', 15),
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
  // v1.1.0 expansion.
  _snip('CASE', 'CASE WHEN  THEN  ELSE  END', 10),
  _snip('CAST', 'CAST( AS )', 5),
  _snip('EXISTS', 'EXISTS ()', 8),
  _snip('ALTER TABLE', 'ALTER TABLE name ADD COLUMN ', 12),
  _snip('DROP TABLE', 'DROP TABLE ', 11),
  _snip('CREATE INDEX', 'CREATE INDEX idx ON table (column);', 13),
  _snip('CREATE VIEW', 'CREATE VIEW name AS SELECT ', 12),
  _snip('REPLACE INTO', 'REPLACE INTO  VALUES ()', 13),
  _fn('COALESCE'),
  _fn('NULLIF'),
  _fn('ROUND'),
  _fn('LENGTH'),
  _fn('UPPER'),
  _fn('LOWER'),
  _fn('TRIM'),
  _fn('SUBSTR'),
  _fn('REPLACE'),
  _kw('UNION'),
  _kw('UNION ALL'),
  _kw('EXCEPT'),
  _kw('INTERSECT'),
  _kw('HAVING'),
  _kw('OFFSET'),
  _kw('VALUES'),
  _kw('SET'),
  _kw('INTO'),
  _kw('BEGIN'),
  _kw('COMMIT'),
  _kw('ROLLBACK'),
  _kw('PRIMARY KEY'),
  _kw('FOREIGN KEY'),
  _kw('REFERENCES'),
  _kw('UNIQUE'),
  _kw('CHECK'),
  _kw('DEFAULT'),
  _kw('AUTOINCREMENT'),
  _kw('NOT NULL'),
  _kw('IS NULL'),
  _kw('IS NOT NULL'),
  _kw('INTEGER'),
  _kw('TEXT'),
  _kw('REAL'),
  _kw('BLOB'),
  _kw('VARCHAR'),
  _kw('BOOLEAN'),
  _kw('CURRENT_DATE'),
  _kw('CURRENT_TIMESTAMP'),
];

/// Label segments for search ranking: split on `.`/`-`/`>`/`:`/`@`/
/// `#`/`_`/`*` and camelCase humps, lower-cased. `console.log` ->
/// [console, log], `background-color` -> [background, color],
/// `getElementById` -> [get, element, by, id].
List<String> _labelSegments(String label) {
  final List<String> segments = <String>[];
  for (final String part in label.split(RegExp(r'[.>:@#_*-]'))) {
    if (part.isEmpty) continue;
    final StringBuffer current = StringBuffer();
    for (int i = 0; i < part.length; i++) {
      final String ch = part[i];
      final bool upper = ch.toUpperCase() == ch && ch.toLowerCase() != ch;
      if (upper && current.isNotEmpty) {
        segments.add(current.toString().toLowerCase());
        current.clear();
      }
      current.write(ch);
    }
    if (current.isNotEmpty) segments.add(current.toString().toLowerCase());
  }
  return segments;
}

/// True when every character of [needle] appears in [haystack] in
/// order (`clg` matches `console.log`).
bool _isSubsequence(String needle, String haystack) {
  int at = 0;
  for (int i = 0; i < haystack.length && at < needle.length; i++) {
    if (haystack[i] == needle[at]) at++;
  }
  return at == needle.length;
}

/// Suggestions for [language] given full [text] and [cursor] offset.
/// Empty when there is no partial token (nothing typed yet) so the
/// bar stays out of the way until the learner starts a word.
/// Strictly per-language: an HTML file only ever gets HTML
/// suggestions, a CSS file only CSS, Python only Python, etc.
/// (Previously style.css was tagged HTML and a brace heuristic
/// guessed CSS-vs-HTML, leaking suggestions across languages.)
///

/// React pool: framework snippets first, then the JS pool (strictly
/// React-only extras — hooks/JSX never leak into plain JS page).
final List<CompletionItem> _react = <CompletionItem>[
  _snip('useState', 'const [value, setValue] = useState()', 35, 'React state'),
  _snip('useEffect', 'useEffect(() => {\n  \n}, [])', 16, 'React effect'),
  _snip('useRef', 'const ref = useRef(null)', 12, 'React ref'),
  _snip('useMemo', 'const value = useMemo(() => , [])', 27, 'React memo'),
  _snip('component',
      'function Name() {\n  return (\n    <div>\n      \n    </div>\n  );\n}',
      9, 'React component'),
  _snip('App',
      'function App() {\n  return (\n    <div>\n      <h1>မင်္ဂလာပါ</h1>\n    </div>\n  );\n}',
      42, 'React App component'),
  _snip('onClick', 'onClick={() => }', 15, 'React click handler'),
  _snip('onChange', 'onChange={(e) => }', 17, 'React change handler'),
  _snip('className', 'className=""', 11, 'React class'),
  _snip('map', '.map((item) => (\n  <li key={item.id}>{item.name}</li>\n))', 5,
      'list render with key'),
  _snip('props', 'function Name({ title }) {\n  return <h2>{title}</h2>;\n}', 9,
      'props destructuring'),
  ..._javascript,
];

/// Vue pool: framework snippets first, then the JS pool.
final List<CompletionItem> _vue = <CompletionItem>[
  _snip('createApp',
      "createApp({\n  data() {\n    return { message: 'မင်္ဂလာပါ' };\n  },\n  template: `<h1>{{ message }}</h1>`\n}).mount('#root');",
      44, 'Vue app'),
  _snip('ref', 'const count = ref(0)', 6, 'Vue ref'),
  _snip('reactive', 'const state = reactive({ count: 0 })', 6, 'Vue reactive'),
  _snip('computed', 'const doubled = computed(() => count.value * 2)', 6,
      'Vue computed'),
  _snip('v-for', 'v-for="item in items" :key="item.id"', 7, 'Vue list'),
  _snip('v-if', 'v-if=""', 6, 'Vue conditional'),
  _snip('v-else', 'v-else', 6, 'Vue else'),
  _snip('v-model', 'v-model=""', 9, 'Vue two-way binding'),
  _snip('v-on:click', '@click=""', 8, 'Vue click handler'),
  _snip('methods', 'methods: {\n  \n}', 13, 'Vue methods'),
  _snip('data', 'data() {\n  return {\n    \n  };\n}', 24, 'Vue data'),
  ..._javascript,
];

/// Snippet search, best tier first (pool order kept inside a tier,
/// at most 12 shown):
/// 0. label starts with the token (`con` -> `console.log`);
/// 1. a label segment starts with it (`log` -> `console.log`,
///    `color` -> `background-color`, `element` ->
///    `document.getElementById`);
/// 2. label contains it anywhere;
/// 3. the detail hint contains it (`loop` -> `for`/`while`);
/// 4. fuzzy subsequence, tokens of 3+ characters (`clg` ->
///    `console.log`).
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
    case EditorLanguage.react:
      pool = _react;
    case EditorLanguage.vue:
      pool = _vue;
  }
  final String lower = token.toLowerCase();
  final List<(int, int, CompletionItem)> ranked =
      <(int, int, CompletionItem)>[];
  for (int i = 0; i < pool.length; i++) {
    final CompletionItem item = pool[i];
    final String label = item.label.toLowerCase();
    // Already fully typed plain keyword: nothing to gain. Snippets
    // (print -> print(), ! -> skeleton) are still offered.
    if (label == lower && item.insertText == item.label) continue;
    final int tier;
    if (label.startsWith(lower)) {
      tier = 0;
    } else if (_labelSegments(item.label)
        .any((String seg) => seg.startsWith(lower))) {
      tier = 1;
    } else if (label.contains(lower)) {
      tier = 2;
    } else if (item.detail.toLowerCase().contains(lower)) {
      tier = 3;
    } else if (lower.length >= 3 && _isSubsequence(lower, label)) {
      tier = 4;
    } else {
      continue;
    }
    ranked.add((tier, i, item));
  }
  ranked.sort(((int, int, CompletionItem) a, (int, int, CompletionItem) b) {
    final int byTier = a.$1.compareTo(b.$1);
    return byTier != 0 ? byTier : a.$2.compareTo(b.$2);
  });
  return ranked
      .take(12)
      .map(((int, int, CompletionItem) e) => e.$3)
      .toList();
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
