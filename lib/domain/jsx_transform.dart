/// Pure-Dart JSX -> React.createElement transform for a teaching
/// subset of JSX, plus a Vue single-file-component (SFC) lite
/// transform. No Flutter imports: unit-testable anywhere.
///
/// JSX subset supported:
///  * elements (`<div>...</div>`), self-closing (`<br />`),
///    fragments (`<>...</>`)
///  * capitalized components (`<App />`) and member components
///    (`<Foo.Bar />`); lowercase / hyphenated names become host tags
///  * attributes: string (`className="box"`), expression
///    (`count={n + 1}`), boolean shorthand (`disabled`), spread
///    (`{...props}`), `data-*` / `aria-*` names
///  * children: text (JSX whitespace collapsing + basic HTML entity
///    decoding), expression containers (`{name}`, including nested
///    JSX inside `.map(...)` callbacks), nested elements, and
///    `{/* comment */}` containers (dropped)
///
/// JSX is only recognised where an expression can start: after one
/// of `= ( , [ { ? : => && || ! ;`, after `return` (and similar
/// keywords), or at the start of the input. Comparisons (`a < b`,
/// `x<y`), generics-like code (`foo<string>(x)`), and `<` inside
/// strings, comments, template literals and regex literals are left
/// untouched. Template-literal interpolations (`${...}`) ARE
/// transformed, since they contain real expressions.
///
/// Known limits (teaching subset, not Babel): no TypeScript syntax,
/// no namespaced tags (`<svg:rect>`), a bare `}` or an unmatched
/// quote inside JSX text that sits inside an expression container
/// can confuse brace matching, and `<script setup>` Vue SFCs are
/// not compiled (see [transformVueSfc]).
library;

import 'dart:convert';

/// Transforms every JSX element in [code] to `React.createElement`
/// calls, leaving all other JavaScript byte-for-byte unchanged.
///
/// Throws [FormatException] (with the 1-based line in the message)
/// on malformed JSX: unclosed element, mismatched closing tag,
/// unterminated attribute string or expression container.
String transformJsx(String code) => _Transformer(code).run();

/// Whether [code] contains JSX (or malformed JSX-like syntax, which
/// [transformJsx] would reject). Comparisons and `<` inside strings
/// or comments do not count.
bool containsJsx(String code) {
  try {
    return transformJsx(code) != code;
  } on FormatException {
    return true;
  }
}

// ---------------------------------------------------------------------------
// Vue SFC-lite
// ---------------------------------------------------------------------------

/// Transforms a Vue single-file component into plain JavaScript that
/// mounts on `#root`, extracting any `<style>` block as CSS.
///
/// Supported shape:
///
/// ```vue
/// <template><p>{{ msg }}</p></template>
/// <script>
/// export default { data() { return { msg: 'hi' }; } };
/// </script>
/// <style>p { color: red; }</style>
/// ```
///
/// becomes `const __mmApp = {...}; __mmApp.template = "...";`
/// `Vue.createApp(__mmApp).mount('#root');` with the style returned
/// separately in `css`. The template is embedded as a JSON string
/// (equivalent to a template literal, but backticks and `${...}` in
/// the markup cannot break out of it). Nested `<template>` tags
/// (e.g. `v-if` blocks) are depth-counted. `scoped` styles are
/// treated as plain CSS.
///
/// Variations: template-only SFCs mount `createApp({template})`;
/// a `<script>` without `export default` is unwrapped as-is (and
/// combined with the template when it defines `App` or never calls
/// `createApp`). Code with no SFC tags at all is returned unchanged
/// with empty CSS, so plain `createApp(...)` JavaScript passes
/// through. `<script setup>` is NOT compiled: its content is passed
/// through unwrapped and will usually need rewriting by hand.
({String js, String css}) transformVueSfc(String code) {
  final style = _extractBlocks(code, 'style');
  final template = _extractTemplate(style.rest);
  final script = _extractBlocks(template.rest, 'script');

  final css = style.blocks.map((b) => b.trim()).join('\n');
  final templateHtml = template.block?.trim();
  final scriptJs = script.blocks.isEmpty ? null : script.blocks.first.trim();

  if (templateHtml == null && scriptJs == null) {
    // No SFC tags: plain JavaScript (or plain template-less code).
    // A lone <style> block is still extracted above.
    return (js: style.blocks.isEmpty ? code : script.rest.trim(), css: css);
  }

  final buffer = StringBuffer();
  if (scriptJs != null && scriptJs.isNotEmpty) {
    final exportDefault = RegExp(r'\bexport\s+default\b');
    if (exportDefault.hasMatch(scriptJs)) {
      buffer.writeln(scriptJs.replaceFirst(exportDefault, 'const __mmApp ='));
      if (templateHtml != null) {
        buffer.writeln('__mmApp.template = ${jsonEncode(templateHtml)};');
      }
      if (!scriptJs.contains('.mount(')) {
        buffer.writeln("Vue.createApp(__mmApp).mount('#root');");
      }
      return (js: buffer.toString().trim(), css: css);
    }
    buffer.writeln(scriptJs);
    if (templateHtml != null && !scriptJs.contains('createApp')) {
      if (RegExp(r'\b(?:const|let|var)\s+App\s*=').hasMatch(scriptJs)) {
        buffer.writeln('App.template = ${jsonEncode(templateHtml)};');
        buffer.writeln("Vue.createApp(App).mount('#root');");
      } else {
        buffer.writeln(
          'Vue.createApp({ template: ${jsonEncode(templateHtml)} })'
          ".mount('#root');",
        );
      }
    }
    return (js: buffer.toString().trim(), css: css);
  }

  // Template only.
  buffer.writeln(
    'Vue.createApp({ template: ${jsonEncode(templateHtml ?? '')} })'
    ".mount('#root');",
  );
  return (js: buffer.toString().trim(), css: css);
}

/// All `<tag>...</tag>` blocks (non-nesting tags: script/style) and
/// the code with those blocks removed.
({List<String> blocks, String rest}) _extractBlocks(String code, String tag) {
  final open = RegExp('<$tag(\\s[^>]*)?>');
  final close = RegExp('</$tag\\s*>');
  final blocks = <String>[];
  var rest = code;
  while (true) {
    final openMatch = open.firstMatch(rest);
    if (openMatch == null) break;
    final closeMatch = close.firstMatch(rest.substring(openMatch.end));
    if (closeMatch == null) break; // unterminated: leave code as-is
    blocks.add(rest.substring(openMatch.end, openMatch.end + closeMatch.start));
    rest =
        rest.substring(0, openMatch.start) +
        rest.substring(openMatch.end + closeMatch.end);
  }
  return (blocks: blocks, rest: rest);
}

/// The first `<template>...</template>` block, depth-counting nested
/// `<template>` tags, and the code with it removed.
({String? block, String rest}) _extractTemplate(String code) {
  final tagPattern = RegExp(r'<(/?)template(\s[^>]*)?(/?)>');
  final matches = tagPattern.allMatches(code).toList();
  var depth = 0;
  Match? openMatch;
  for (final match in matches) {
    final isClose = match.group(1) == '/';
    final isSelfClosing = match.group(3) == '/';
    if (!isClose && !isSelfClosing) {
      if (depth == 0) openMatch = match;
      depth++;
    } else if (isClose && depth > 0) {
      depth--;
      if (depth == 0 && openMatch != null) {
        final block = code.substring(openMatch.end, match.start);
        final rest =
            code.substring(0, openMatch.start) + code.substring(match.end);
        return (block: block, rest: rest);
      }
    }
  }
  return (block: null, rest: code);
}

// ---------------------------------------------------------------------------
// JSX transformer
// ---------------------------------------------------------------------------

// Previous-significant-token categories, for deciding whether `<`
// can start a JSX element (expression position) or must be a
// comparison operator (value position).
const int _prevStart = 0; // start of input
const int _prevExpr = 1; // an expression may follow: = ( , ? : return ...
const int _prevValue = 2; // a value just ended: identifier, ), ], string ...

const Set<String> _exprKeywords = {
  'return',
  'throw',
  'case',
  'typeof',
  'void',
  'delete',
  'new',
  'yield',
  'await',
  'else',
  'do',
};

class _Transformer {
  _Transformer(this.src);

  final String src;
  int pos = 0;
  final StringBuffer _out = StringBuffer();
  int _prev = _prevStart;

  bool get _eof => pos >= src.length;
  String get _ch => _eof ? '' : src[pos];
  String _chAt(int i) => i < src.length ? src[i] : '';

  int _lineAt(int at) {
    var line = 1;
    for (var i = 0; i < at && i < src.length; i++) {
      if (src[i] == '\n') line++;
    }
    return line;
  }

  FormatException _error(String message, [int? at]) {
    final where = at ?? pos;
    return FormatException('$message at line ${_lineAt(where)}', src, where);
  }

  String run() {
    while (!_eof) {
      final ch = _ch;
      if (_isWhitespace(ch)) {
        _out.write(ch);
        pos++;
      } else if (ch == '/' && _chAt(pos + 1) == '/') {
        _copyLineComment();
      } else if (ch == '/' && _chAt(pos + 1) == '*') {
        _copyBlockComment();
      } else if (ch == "'" || ch == '"') {
        _copyString();
        _prev = _prevValue;
      } else if (ch == '`') {
        _copyTemplate();
        _prev = _prevValue;
      } else if (ch == '/' && _prev != _prevValue && _tryCopyRegex()) {
        _prev = _prevValue;
      } else if (_isIdentStart(ch)) {
        final start = pos;
        while (!_eof && _isIdentChar(_ch)) {
          pos++;
        }
        final word = src.substring(start, pos);
        _out.write(word);
        _prev = _exprKeywords.contains(word) ? _prevExpr : _prevValue;
      } else if (_isDigit(ch) || (ch == '.' && _isDigit(_chAt(pos + 1)))) {
        _copyNumber();
        _prev = _prevValue;
      } else if (ch == '<' &&
          _prev != _prevValue &&
          (_isIdentStart(_chAt(pos + 1)) || _chAt(pos + 1) == '>')) {
        _out.write(_parseElement());
        _prev = _prevValue;
      } else {
        _copyOperator();
      }
    }
    return _out.toString();
  }

  // --- verbatim copying helpers -------------------------------------------

  void _copyLineComment() {
    final start = pos;
    while (!_eof && _ch != '\n') {
      pos++;
    }
    _out.write(src.substring(start, pos));
  }

  void _copyBlockComment() {
    final start = pos;
    pos += 2;
    while (!_eof && !(_ch == '*' && _chAt(pos + 1) == '/')) {
      pos++;
    }
    if (!_eof) pos += 2;
    _out.write(src.substring(start, pos));
  }

  void _copyString() {
    final quote = _ch;
    final start = pos;
    pos++;
    while (!_eof && _ch != quote && _ch != '\n') {
      if (_ch == '\\') pos++;
      if (!_eof) pos++;
    }
    if (!_eof && _ch == quote) pos++;
    _out.write(src.substring(start, pos));
  }

  /// Copies a template literal, transforming JSX inside `${...}`
  /// interpolations (real expressions) but never in the literal text.
  void _copyTemplate() {
    _out.write('`');
    pos++;
    while (!_eof) {
      final ch = _ch;
      if (ch == '\\') {
        _out.write(
          src.substring(pos, pos + 2 > src.length ? src.length : pos + 2),
        );
        pos += 2;
      } else if (ch == '`') {
        _out.write('`');
        pos++;
        return;
      } else if (ch == '\$' && _chAt(pos + 1) == '{') {
        pos++; // at '{'
        final inner = _extractBraced();
        _out.write('\${${transformJsx(inner)}}');
      } else {
        _out.write(ch);
        pos++;
      }
    }
  }

  /// If a regex literal starts at [pos], copies it and returns true.
  /// A `/` with no closing slash on the line is division instead.
  bool _tryCopyRegex() {
    var i = pos + 1;
    var inClass = false;
    while (i < src.length) {
      final ch = src[i];
      if (ch == '\n') return false;
      if (ch == '\\') {
        i += 2;
        continue;
      }
      if (ch == '[') inClass = true;
      if (ch == ']') inClass = false;
      if (ch == '/' && !inClass) {
        i++;
        while (i < src.length && _isIdentChar(src[i])) {
          i++; // flags
        }
        _out.write(src.substring(pos, i));
        pos = i;
        return true;
      }
      i++;
    }
    return false;
  }

  void _copyNumber() {
    final start = pos;
    if (_ch == '0' && pos + 1 < src.length && 'xXbBoO'.contains(_chAt(pos + 1))) {
      pos += 2;
      while (!_eof && (_isIdentChar(_ch))) {
        pos++;
      }
    } else {
      while (!_eof && (_isDigit(_ch) || _ch == '_' || _ch == '.')) {
        // Stop before a member-access dot: 1.toString()
        if (_ch == '.' && !_isDigit(_chAt(pos + 1))) break;
        pos++;
      }
      if (!_eof && (_ch == 'e' || _ch == 'E')) {
        pos++;
        if (!_eof && (_ch == '+' || _ch == '-')) pos++;
        while (!_eof && _isDigit(_ch)) {
          pos++;
        }
      }
    }
    if (!_eof && _ch == 'n') pos++; // BigInt
    _out.write(src.substring(start, pos));
  }

  void _copyOperator() {
    const multi = [
      '>>>=',
      '...',
      '===',
      '!==',
      '**=',
      '<<=',
      '>>=',
      '&&=',
      '||=',
      '??=',
      '=>',
      '&&',
      '||',
      '??',
      '?.',
      '==',
      '!=',
      '<=',
      '>=',
      '++',
      '--',
      '**',
      '<<',
      '>>',
      '+=',
      '-=',
      '*=',
      '/=',
      '%=',
      '&=',
      '|=',
      '^=',
    ];
    for (final op in multi) {
      if (src.startsWith(op, pos)) {
        _out.write(op);
        pos += op.length;
        _prev = (op == '++' || op == '--' || op == '?.')
            ? _prevValue
            : _prevExpr;
        return;
      }
    }
    final ch = _ch;
    _out.write(ch);
    pos++;
    // After ) ] } . a value has ended, so `<` is a comparison.
    // After anything else (= ( , [ { ? : ; ! + - * / % ~ ^ & | < >)
    // an expression — possibly JSX — may follow.
    _prev = (ch == ')' || ch == ']' || ch == '}' || ch == '.')
        ? _prevValue
        : _prevExpr;
  }

  // --- brace matching ------------------------------------------------------

  /// [pos] must be at `{`. Returns the inner text and advances past
  /// the matching `}`. Strings, comments, template literals, regex
  /// literals and nested JSX elements are skipped correctly, so
  /// braces inside them do not affect matching.
  String _extractBraced() {
    final openPos = pos;
    var i = pos + 1;
    var depth = 1;
    var prev = _prevExpr; // just after '{'
    while (i < src.length) {
      final ch = src[i];
      final next = _chAt(i + 1);
      if (_isWhitespace(ch)) {
        i++;
      } else if (ch == '/' && next == '/') {
        while (i < src.length && src[i] != '\n') {
          i++;
        }
      } else if (ch == '/' && next == '*') {
        i += 2;
        while (i < src.length && !(src[i] == '*' && _chAt(i + 1) == '/')) {
          i++;
        }
        i = i + 2 > src.length ? src.length : i + 2;
      } else if (ch == "'" || ch == '"') {
        i = _skipStringAt(i);
        prev = _prevValue;
      } else if (ch == '`') {
        i = _skipTemplateAt(i);
        prev = _prevValue;
      } else if (ch == '/' && prev != _prevValue) {
        final end = _regexEndAt(i);
        if (end != null) {
          i = end;
          prev = _prevValue;
        } else {
          i++;
          prev = _prevExpr;
        }
      } else if (ch == '<' &&
          prev != _prevValue &&
          (_isIdentStart(next) || next == '>')) {
        // Nested JSX: parse it (throwaway output) so quotes/braces
        // in its text and attributes cannot confuse brace matching.
        final probe = _Transformer(src)..pos = i;
        probe._parseElement();
        i = probe.pos;
        prev = _prevValue;
      } else if (ch == '{') {
        depth++;
        i++;
        prev = _prevExpr;
      } else if (ch == '}') {
        depth--;
        if (depth == 0) {
          final inner = src.substring(openPos + 1, i);
          pos = i + 1;
          return inner;
        }
        i++;
        prev = _prevValue;
      } else if (_isIdentStart(ch)) {
        final start = i;
        while (i < src.length && _isIdentChar(src[i])) {
          i++;
        }
        prev = _exprKeywords.contains(src.substring(start, i))
            ? _prevExpr
            : _prevValue;
      } else if (_isDigit(ch)) {
        while (i < src.length && (_isIdentChar(src[i]) || src[i] == '.')) {
          i++;
        }
        prev = _prevValue;
      } else {
        // Punctuation: mirror _copyOperator's classification roughly.
        if (src.startsWith('=>', i) ||
            src.startsWith('&&', i) ||
            src.startsWith('||', i)) {
          i += 2;
          prev = _prevExpr;
        } else {
          i++;
          prev = (ch == ')' || ch == ']' || ch == '.') ? _prevValue : _prevExpr;
        }
      }
    }
    throw _error('Unterminated { } expression in JSX', openPos);
  }

  int _skipStringAt(int i) {
    final quote = src[i];
    i++;
    while (i < src.length && src[i] != quote && src[i] != '\n') {
      if (src[i] == '\\') i++;
      if (i < src.length) i++;
    }
    return i < src.length && src[i] == quote ? i + 1 : i;
  }

  int _skipTemplateAt(int i) {
    i++; // opening backtick
    while (i < src.length) {
      final ch = src[i];
      if (ch == '\\') {
        i += 2;
      } else if (ch == '`') {
        return i + 1;
      } else if (ch == '\$' && _chAt(i + 1) == '{') {
        final probe = _Transformer(src)..pos = i + 1;
        probe._extractBraced();
        i = probe.pos;
      } else {
        i++;
      }
    }
    return i;
  }

  int? _regexEndAt(int i) {
    var j = i + 1;
    var inClass = false;
    while (j < src.length) {
      final ch = src[j];
      if (ch == '\n') return null;
      if (ch == '\\') {
        j += 2;
        continue;
      }
      if (ch == '[') inClass = true;
      if (ch == ']') inClass = false;
      if (ch == '/' && !inClass) {
        j++;
        while (j < src.length && _isIdentChar(src[j])) {
          j++;
        }
        return j;
      }
      j++;
    }
    return null;
  }

  // --- JSX element parsing -------------------------------------------------

  /// Parses one JSX element/fragment at [pos] (at `<`) and returns
  /// the `React.createElement(...)` source.
  String _parseElement() {
    final startPos = pos;
    pos++; // '<'
    if (_ch == '>') {
      pos++; // '<>'
      final children = _parseChildren(null, startPos);
      return _createElement('React.Fragment', 'null', children);
    }

    final name = _parseTagName(startPos);
    final props = <_Prop>[];
    var selfClosing = false;

    while (true) {
      _skipWhitespace();
      if (_eof) {
        throw _error('Unclosed JSX element <$name>', startPos);
      }
      if (_ch == '/' && _chAt(pos + 1) == '>') {
        pos += 2;
        selfClosing = true;
        break;
      }
      if (_ch == '>') {
        pos++;
        break;
      }
      if (_ch == '{') {
        final inner = _extractBraced().trim();
        if (!inner.startsWith('...')) {
          throw _error('Only spread {...props} is allowed in JSX attributes');
        }
        final expr = inner.substring(3).trim();
        if (expr.isEmpty) {
          throw _error('Empty spread in JSX attributes of <$name>');
        }
        props.add(_Prop.spread('(${transformJsx(expr)})'));
        continue;
      }
      props.add(_parseAttribute(name));
    }

    final children = selfClosing
        ? const <String>[]
        : _parseChildren(name, startPos);
    final type = _isComponentName(name) ? name : jsonEncode(name);
    return _createElement(type, _propsSource(props), children);
  }

  String _createElement(String type, String props, List<String> children) {
    final buffer = StringBuffer('React.createElement($type, $props');
    for (final child in children) {
      buffer.write(', $child');
    }
    buffer.write(')');
    return buffer.toString();
  }

  bool _isComponentName(String name) {
    if (name.contains('.')) return true;
    final first = name.codeUnitAt(0);
    return first >= 0x41 && first <= 0x5A; // A-Z
  }

  String _parseTagName(int startPos) {
    if (!_isIdentStart(_ch)) {
      throw _error('Expected a tag name after <', startPos);
    }
    final buffer = StringBuffer();
    while (!_eof && (_isIdentChar(_ch) || _ch == '-')) {
      buffer.write(_ch);
      pos++;
    }
    // Member components: <Foo.Bar.Baz />
    while (_ch == '.' && _isIdentStart(_chAt(pos + 1))) {
      buffer.write('.');
      pos++;
      while (!_eof && _isIdentChar(_ch)) {
        buffer.write(_ch);
        pos++;
      }
    }
    return buffer.toString();
  }

  _Prop _parseAttribute(String tagName) {
    final attrPos = pos;
    if (!_isIdentStart(_ch) && _ch != '_') {
      throw _error('Expected an attribute name in <$tagName>', attrPos);
    }
    final nameBuffer = StringBuffer();
    while (!_eof &&
        (_isIdentChar(_ch) || _ch == '-' || _ch == ':' || _ch == '.')) {
      nameBuffer.write(_ch);
      pos++;
    }
    final name = nameBuffer.toString();
    _skipWhitespace();
    if (_ch != '=') {
      return _Prop.attr(name, 'true'); // boolean shorthand
    }
    pos++; // '='
    _skipWhitespace();
    if (_ch == '"' || _ch == "'") {
      final quote = _ch;
      pos++;
      final valueStart = pos;
      while (!_eof && _ch != quote) {
        pos++;
      }
      if (_eof) {
        throw _error(
          'Unterminated string for attribute $name in <$tagName>',
          attrPos,
        );
      }
      final raw = src.substring(valueStart, pos);
      pos++; // closing quote
      return _Prop.attr(name, jsonEncode(_decodeEntities(raw)));
    }
    if (_ch == '{') {
      final inner = _extractBraced();
      if (_isEmptyOrCommentOnly(inner)) {
        throw _error(
          'Empty expression for attribute $name in <$tagName>',
          attrPos,
        );
      }
      return _Prop.attr(name, '(${transformJsx(inner)})');
    }
    throw _error(
      'Expected a string or {expression} value for attribute $name '
      'in <$tagName>',
      attrPos,
    );
  }

  String _propsSource(List<_Prop> props) {
    if (props.isEmpty) return 'null';
    if (!props.any((p) => p.isSpread)) {
      return '{${props.map((p) => '${_propKey(p.name!)}: ${p.value}').join(', ')}}';
    }
    // Preserve source order with Object.assign, grouping runs of
    // plain attributes into object literals (Babel's _extends).
    final parts = <String>['{}'];
    var run = <_Prop>[];
    void flushRun() {
      if (run.isEmpty) return;
      parts.add(
        '{${run.map((p) => '${_propKey(p.name!)}: ${p.value}').join(', ')}}',
      );
      run = <_Prop>[];
    }

    for (final prop in props) {
      if (prop.isSpread) {
        flushRun();
        parts.add(prop.value);
      } else {
        run.add(prop);
      }
    }
    flushRun();
    return 'Object.assign(${parts.join(', ')})';
  }

  String _propKey(String name) {
    final validIdent = RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*$');
    return validIdent.hasMatch(name) ? name : jsonEncode(name);
  }

  /// Parses children up to the matching closing tag. [tagName] is
  /// null for a fragment `<>...</>`.
  List<String> _parseChildren(String? tagName, int startPos) {
    final children = <String>[];
    final label = tagName == null ? '<>' : '<$tagName>';
    while (true) {
      if (_eof) {
        throw _error('Unclosed JSX element $label', startPos);
      }
      if (_ch == '<' && _chAt(pos + 1) == '/') {
        final closePos = pos;
        pos += 2;
        if (_ch == '>') {
          pos++;
          if (tagName != null) {
            throw _error('Mismatched closing tag </> for $label', closePos);
          }
          return children;
        }
        final closeName = _parseTagName(closePos);
        _skipWhitespace();
        if (_ch != '>') {
          throw _error('Malformed closing tag </$closeName>', closePos);
        }
        pos++;
        if (closeName != tagName) {
          throw _error(
            'Mismatched closing tag </$closeName> for $label',
            closePos,
          );
        }
        return children;
      }
      if (_ch == '<' &&
          (_isIdentStart(_chAt(pos + 1)) || _chAt(pos + 1) == '>')) {
        children.add(_parseElement());
        continue;
      }
      if (_ch == '{') {
        final inner = _extractBraced();
        if (!_isEmptyOrCommentOnly(inner)) {
          children.add('(${transformJsx(inner)})');
        }
        continue;
      }
      // Text run: everything up to the next tag or {expression}.
      // A `<` not starting a tag (e.g. "1 < 2") is literal text.
      final textStart = pos;
      while (!_eof && _ch != '{') {
        if (_ch == '<' &&
            (_chAt(pos + 1) == '/' ||
                _isIdentStart(_chAt(pos + 1)) ||
                _chAt(pos + 1) == '>')) {
          break;
        }
        pos++;
      }
      final text = _cleanJsxText(src.substring(textStart, pos));
      if (text.isNotEmpty) {
        children.add(jsonEncode(text));
      }
    }
  }

  /// JSX text whitespace rules: text without a newline is kept
  /// as-is; otherwise each line is trimmed, empty lines drop out,
  /// and the rest join with a single space.
  String _cleanJsxText(String raw) {
    final decoded = _decodeEntities(raw);
    if (!decoded.contains('\n')) return decoded;
    final lines = decoded
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    return lines.join(' ');
  }

  String _decodeEntities(String text) {
    const named = {
      'amp': '&',
      'lt': '<',
      'gt': '>',
      'quot': '"',
      'apos': "'",
      'nbsp': ' ',
    };
    return text.replaceAllMapped(
      RegExp(r'&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+);'),
      (match) {
        final body = match.group(1)!;
        if (body.startsWith('#x')) {
          final code = int.tryParse(body.substring(2), radix: 16);
          return code == null ? match.group(0)! : String.fromCharCode(code);
        }
        if (body.startsWith('#')) {
          final code = int.tryParse(body.substring(1));
          return code == null ? match.group(0)! : String.fromCharCode(code);
        }
        return named[body] ?? match.group(0)!;
      },
    );
  }

  bool _isEmptyOrCommentOnly(String inner) {
    var rest = inner.trim();
    while (rest.isNotEmpty) {
      if (rest.startsWith('/*')) {
        final end = rest.indexOf('*/');
        if (end < 0) return false;
        rest = rest.substring(end + 2).trim();
      } else if (rest.startsWith('//')) {
        final end = rest.indexOf('\n');
        if (end < 0) return true;
        rest = rest.substring(end + 1).trim();
      } else {
        return false;
      }
    }
    return true;
  }

  void _skipWhitespace() {
    while (!_eof && _isWhitespace(_ch)) {
      pos++;
    }
  }
}

class _Prop {
  _Prop.attr(this.name, this.value) : isSpread = false;
  _Prop.spread(this.value) : name = null, isSpread = true;

  final String? name;
  final String value;
  final bool isSpread;
}

bool _isWhitespace(String ch) =>
    ch == ' ' ||
    ch == '\t' ||
    ch == '\n' ||
    ch == '\r' ||
    ch == '\f' ||
    ch == '\v';

bool _isDigit(String ch) {
  if (ch.isEmpty) return false;
  final c = ch.codeUnitAt(0);
  return c >= 0x30 && c <= 0x39;
}

bool _isIdentStart(String ch) {
  if (ch.isEmpty) return false;
  final c = ch.codeUnitAt(0);
  return (c >= 0x41 && c <= 0x5A) || // A-Z
      (c >= 0x61 && c <= 0x7A) || // a-z
      c == 0x5F || // _
      c == 0x24 || // $
      c >= 0x80; // non-ASCII identifier characters (e.g. Burmese names)
}

bool _isIdentChar(String ch) => _isIdentStart(ch) || _isDigit(ch);
