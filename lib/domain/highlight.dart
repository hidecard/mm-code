import '../models/models.dart';

/// Kinds of token the editor colourises.
enum TokenKind { keyword, string, number, comment, builtin, plain }

/// One run of source text with a single [TokenKind].
class CodeToken {
  final String text;
  final TokenKind kind;
  const CodeToken(this.text, this.kind);

  @override
  String toString() => 'CodeToken($kind, ${text.replaceAll('\n', r'\n')})';
}

/// Splits [code] into coloured tokens for [lang].
///
/// Invariant: `tokenize(code, lang).map((t) => t.text).join() == code`
/// for every input, including partial / half-typed code. This function
/// never throws: an unterminated string or comment simply runs to the
/// end of the input (or end of line, where the language requires it).
///
/// This is a small hand-written scanner, not a real parser. It is good
/// enough for editor colouring of beginner code; it does not validate
/// syntax. HTML mode colourises tags/attributes and switches to CSS
/// rules inside `<style>...</style>` and JavaScript rules inside
/// `<script>...</script>`.
List<CodeToken> tokenize(String code, EditorLanguage lang) {
  if (code.isEmpty) return const <CodeToken>[];
  try {
    switch (lang) {
      case EditorLanguage.python:
        return _Scanner(code, _pythonRules).run();
      case EditorLanguage.javascript:
      case EditorLanguage.webJavascript:
        return _Scanner(code, _jsRules).run();
      case EditorLanguage.react:
        return _Scanner(code, _reactRules).run();
      case EditorLanguage.vue:
        return _Scanner(code, _vueRules).run();
      case EditorLanguage.sql:
        return _Scanner(code, _sqlRules).run();
      case EditorLanguage.css:
        return _Scanner(code, _cssRules).run();
      case EditorLanguage.html:
        return _tokenizeHtml(code);
    }
  } catch (_) {
    // Defensive: colouring must never break the editor. The scanner is
    // written to be total, but if anything unexpected slips through we
    // fall back to one plain token, preserving the round-trip invariant.
    return <CodeToken>[CodeToken(code, TokenKind.plain)];
  }
}

// ---------------------------------------------------------------------------
// Language rule tables
// ---------------------------------------------------------------------------

class _Rules {
  final Set<String> keywords;
  final Set<String> builtins;

  /// Line-comment starters, e.g. `#` or `//`.
  final List<String> lineComments;

  /// Block comment pair, e.g. `/*` ... `*/`, or null.
  final String? blockCommentStart;
  final String? blockCommentEnd;

  /// Whether keywords/builtins match case-insensitively (SQL).
  final bool caseInsensitiveWords;

  /// Python-style triple-quoted strings and `r`/`f`/`b` prefixes.
  final bool pythonStrings;

  /// JavaScript template literals with backticks.
  final bool templateStrings;

  /// SQL: a doubled single quote (`''`) is an escaped quote, and
  /// double-quoted text is an identifier/string.
  final bool sqlStrings;

  const _Rules({
    required this.keywords,
    required this.builtins,
    required this.lineComments,
    this.blockCommentStart,
    this.blockCommentEnd,
    this.caseInsensitiveWords = false,
    this.pythonStrings = false,
    this.templateStrings = false,
    this.sqlStrings = false,
  });
}

const _Rules _pythonRules = _Rules(
  keywords: <String>{
    'False', 'None', 'True', 'and', 'as', 'assert', 'async', 'await',
    'break', 'class', 'continue', 'def', 'del', 'elif', 'else', 'except',
    'finally', 'for', 'from', 'global', 'if', 'import', 'in', 'is',
    'lambda', 'nonlocal', 'not', 'or', 'pass', 'raise', 'return', 'try',
    'while', 'with', 'yield', 'match', 'case',
  },
  builtins: <String>{
    'print', 'input', 'len', 'range', 'str', 'int', 'float', 'bool',
    'list', 'dict', 'set', 'tuple', 'type', 'abs', 'min', 'max', 'sum',
    'sorted', 'reversed', 'enumerate', 'zip', 'open', 'round', 'isinstance',
    'repr', 'ord', 'chr', 'id', 'help', 'map', 'filter', 'any', 'all',
    'self',
  },
  lineComments: <String>['#'],
  pythonStrings: true,
);

const _Rules _jsRules = _Rules(
  keywords: <String>{
    'break', 'case', 'catch', 'class', 'const', 'continue', 'debugger',
    'default', 'delete', 'do', 'else', 'export', 'extends', 'finally',
    'for', 'function', 'if', 'import', 'in', 'instanceof', 'let', 'new',
    'return', 'super', 'switch', 'this', 'throw', 'try', 'typeof', 'var',
    'void', 'while', 'with', 'yield', 'async', 'await', 'of', 'static',
    'get', 'set', 'true', 'false', 'null', 'undefined', 'NaN', 'Infinity',
  },
  builtins: <String>{
    'console', 'Math', 'JSON', 'Array', 'Object', 'String', 'Number',
    'Boolean', 'Promise', 'Symbol', 'Map', 'Set', 'Date', 'Error',
    'parseInt', 'parseFloat', 'isNaN', 'isFinite', 'require', 'module',
    'exports', 'prompt', 'alert', 'setTimeout', 'setInterval',
    'clearTimeout', 'clearInterval', 'globalThis', 'window', 'document',
  },
  lineComments: <String>['//'],
  blockCommentStart: '/*',
  blockCommentEnd: '*/',
  templateStrings: true,
);

const _Rules _reactRules = _Rules(
  keywords: <String>{
    'break', 'case', 'catch', 'class', 'const', 'continue', 'default',
    'delete', 'do', 'else', 'export', 'extends', 'finally', 'for',
    'function', 'if', 'import', 'in', 'instanceof', 'let', 'new',
    'return', 'super', 'switch', 'this', 'throw', 'try', 'typeof', 'var',
    'void', 'while', 'yield', 'async', 'await', 'of', 'true', 'false',
    'null', 'undefined',
  },
  builtins: <String>{
    'React', 'ReactDOM', 'useState', 'useEffect', 'useRef', 'useMemo',
    'useCallback', 'useContext', 'createContext', 'Fragment', 'console',
    'Math', 'JSON', 'Array', 'Object', 'String', 'Number', 'Boolean',
    'Promise', 'Map', 'Set', 'Date', 'parseInt', 'parseFloat',
    'setTimeout', 'setInterval', 'className', 'onClick', 'onChange',
    'onSubmit', 'props', 'children', 'key',
  },
  lineComments: <String>['//'],
  blockCommentStart: '/*',
  blockCommentEnd: '*/',
  templateStrings: true,
);

const _Rules _vueRules = _Rules(
  keywords: <String>{
    'break', 'case', 'catch', 'class', 'const', 'continue', 'default',
    'delete', 'do', 'else', 'export', 'extends', 'finally', 'for',
    'function', 'if', 'import', 'in', 'instanceof', 'let', 'new',
    'return', 'super', 'switch', 'this', 'throw', 'try', 'typeof', 'var',
    'void', 'while', 'yield', 'async', 'await', 'of', 'true', 'false',
    'null', 'undefined',
  },
  builtins: <String>{
    'Vue', 'createApp', 'ref', 'reactive', 'computed', 'watch',
    'onMounted', 'data', 'methods', 'template', 'components', 'props',
    'console', 'Math', 'JSON', 'Array', 'Object', 'String', 'Number',
    'Boolean', 'Promise', 'Map', 'Set', 'Date', 'parseInt',
    'parseFloat', 'setTimeout', 'setInterval',
  },
  lineComments: <String>['//'],
  blockCommentStart: '/*',
  blockCommentEnd: '*/',
  templateStrings: true,
);

const _Rules _cssRules = _Rules(
  keywords: <String>{
    // At-rules and common values; properties are matched separately in
    // _tokenizeCss via the builtin set below (kept simple on purpose).
    'important', 'inherit', 'initial', 'none', 'auto', 'block', 'inline',
    'flex', 'grid', 'absolute', 'relative', 'fixed', 'sticky', 'hidden',
    'visible', 'center', 'left', 'right', 'bold', 'normal', 'pointer',
    'solid', 'dashed', 'dotted', 'transparent', 'media', 'keyframes',
    'import', 'font-face', 'root', 'hover', 'focus', 'active', 'visited',
    'first-child', 'last-child', 'nth-child', 'before', 'after',
  },
  builtins: <String>{
    'color', 'background', 'background-color', 'font-size', 'font-family',
    'font-weight', 'margin', 'margin-top', 'margin-bottom', 'margin-left',
    'margin-right', 'padding', 'padding-top', 'padding-bottom',
    'padding-left', 'padding-right', 'border', 'border-radius', 'width',
    'height', 'max-width', 'min-width', 'max-height', 'min-height',
    'display', 'position', 'top', 'bottom', 'text-align', 'line-height',
    'flex-direction', 'justify-content', 'align-items', 'gap', 'opacity',
    'cursor', 'overflow', 'box-sizing', 'text-decoration', 'list-style',
    'vertical-align', 'z-index', 'transition', 'transform', 'box-shadow',
    'grid-template-columns', 'grid-template-rows', 'flex-wrap',
    'letter-spacing', 'white-space', 'object-fit', 'visibility',
  },
  lineComments: <String>[],
  blockCommentStart: '/*',
  blockCommentEnd: '*/',
);

const _Rules _sqlRules = _Rules(
  keywords: <String>{
    'select', 'from', 'where', 'insert', 'into', 'values', 'update', 'set',
    'delete', 'create', 'table', 'drop', 'alter', 'add', 'primary', 'key',
    'foreign', 'references', 'not', 'null', 'and', 'or', 'order', 'by',
    'group', 'having', 'limit', 'offset', 'join', 'inner', 'left', 'right',
    'outer', 'full', 'cross', 'on', 'as', 'distinct', 'union', 'all',
    'case', 'when', 'then', 'else', 'end', 'in', 'is', 'like', 'between',
    'exists', 'asc', 'desc', 'unique', 'check', 'default', 'index', 'view',
    'if', 'begin', 'commit', 'rollback', 'transaction', 'pragma',
    'autoincrement', 'integer', 'text', 'real', 'blob', 'numeric',
    'varchar', 'boolean', 'date', 'datetime',
  },
  builtins: <String>{
    'count', 'sum', 'avg', 'min', 'max', 'round', 'abs', 'length',
    'upper', 'lower', 'trim', 'coalesce', 'ifnull', 'substr', 'replace',
    'typeof', 'random', 'date', 'time', 'datetime', 'strftime',
    'group_concat', 'total',
  },
  lineComments: <String>['--'],
  blockCommentStart: '/*',
  blockCommentEnd: '*/',
  caseInsensitiveWords: true,
  sqlStrings: true,
);

// ---------------------------------------------------------------------------
// Generic scanner (python / javascript / sql / css)
// ---------------------------------------------------------------------------

bool _isDigit(String c) {
  final int u = c.codeUnitAt(0);
  return u >= 0x30 && u <= 0x39;
}

bool _isWordStart(String c) {
  final int u = c.codeUnitAt(0);
  return (u >= 0x41 && u <= 0x5A) || // A-Z
      (u >= 0x61 && u <= 0x7A) || // a-z
      u == 0x5F || // _
      u == 0x24 || // $
      u >= 0x80; // non-ASCII letters (e.g. Burmese identifiers/comments text)
}

bool _isWordChar(String c) => _isWordStart(c) || _isDigit(c) || c == '-';

class _Scanner {
  final String code;
  final _Rules rules;
  final List<CodeToken> _tokens = <CodeToken>[];
  int _i = 0;

  _Scanner(this.code, this.rules);

  bool get _atEnd => _i >= code.length;
  String get _cur => code[_i];
  String _peek(int ahead) =>
      (_i + ahead < code.length) ? code[_i + ahead] : '';

  bool _startsWith(String s) => code.startsWith(s, _i);

  void _emit(String text, TokenKind kind) {
    if (text.isEmpty) return;
    // Merge with the previous token when the kind matches, so callers
    // (and tests) see tidy runs instead of one token per character.
    if (_tokens.isNotEmpty && _tokens.last.kind == kind) {
      final CodeToken last = _tokens.removeLast();
      _tokens.add(CodeToken(last.text + text, kind));
    } else {
      _tokens.add(CodeToken(text, kind));
    }
  }

  List<CodeToken> run() {
    while (!_atEnd) {
      if (_tryComment()) continue;
      if (_tryString()) continue;
      if (_tryNumber()) continue;
      if (_tryWord()) continue;
      // Anything else (punctuation, whitespace, operators): one plain
      // character; consecutive plain characters merge in _emit.
      _emit(_cur, TokenKind.plain);
      _i++;
    }
    return _tokens;
  }

  bool _tryComment() {
    for (final String starter in rules.lineComments) {
      if (_startsWith(starter)) {
        final int start = _i;
        while (!_atEnd && _cur != '\n') {
          _i++;
        }
        _emit(code.substring(start, _i), TokenKind.comment);
        return true;
      }
    }
    final String? blockStart = rules.blockCommentStart;
    final String? blockEnd = rules.blockCommentEnd;
    if (blockStart != null && blockEnd != null && _startsWith(blockStart)) {
      final int start = _i;
      final int endIdx = code.indexOf(blockEnd, _i + blockStart.length);
      _i = endIdx == -1 ? code.length : endIdx + blockEnd.length;
      _emit(code.substring(start, _i), TokenKind.comment);
      return true;
    }
    return false;
  }

  bool _tryString() {
    int prefixLen = 0;
    if (rules.pythonStrings) {
      // Optional r / b / f / rb / fr ... prefix directly before a quote.
      final String lower2 = code
          .substring(_i, _i + 2 <= code.length ? _i + 2 : code.length)
          .toLowerCase();
      final String lower1 = _cur.toLowerCase();
      if ((lower2 == 'rb' || lower2 == 'br' || lower2 == 'rf' ||
              lower2 == 'fr') &&
          (_peek(2) == '"' || _peek(2) == "'")) {
        prefixLen = 2;
      } else if ((lower1 == 'r' || lower1 == 'b' || lower1 == 'f' ||
              lower1 == 'u') &&
          (_peek(1) == '"' || _peek(1) == "'")) {
        prefixLen = 1;
      }
    }

    final int quoteAt = _i + prefixLen;
    if (quoteAt >= code.length) return false;
    final String q = code[quoteAt];
    final bool isQuote = q == '"' ||
        q == "'" ||
        (rules.templateStrings && q == '`');
    if (!isQuote) return false;

    final int start = _i;
    _i = quoteAt;

    // Python triple-quoted string: runs until the matching triple,
    // across lines; unterminated runs to end of input.
    if (rules.pythonStrings &&
        _startsWith(q * 3)) {
      final String triple = q * 3;
      final int endIdx = code.indexOf(triple, _i + 3);
      _i = endIdx == -1 ? code.length : endIdx + 3;
      _emit(code.substring(start, _i), TokenKind.string);
      return true;
    }

    final bool multiline = q == '`'; // JS template literal
    _i++; // opening quote
    while (!_atEnd) {
      final String c = _cur;
      if (c == r'\' && !rules.sqlStrings) {
        // Escape: skip the next character too (if any). In a JS
        // template literal this also covers \` and \${ well enough
        // for colouring; ${...} interpolation is coloured as string,
        // a documented simplification.
        _i += (_i + 1 < code.length) ? 2 : 1;
        continue;
      }
      if (rules.sqlStrings && c == "'" && q == "'" && _peek(1) == "'") {
        _i += 2; // SQL '' escaped quote
        continue;
      }
      if (c == q) {
        _i++;
        break;
      }
      if (c == '\n' && !multiline) {
        break; // unterminated single-line string ends at the newline
      }
      _i++;
    }
    _emit(code.substring(start, _i), TokenKind.string);
    return true;
  }

  bool _tryNumber() {
    final String c = _cur;
    final bool startsNumber = _isDigit(c) ||
        (c == '.' && _peek(1).isNotEmpty && _isDigit(_peek(1)));
    if (!startsNumber) return false;
    // Don't split an identifier like `x1` — _tryWord consumes those
    // whole, and we only reach here at a fresh position, so a digit
    // here really starts a number.
    final int start = _i;
    if (c == '0' && (_peek(1) == 'x' || _peek(1) == 'X')) {
      _i += 2;
      while (!_atEnd &&
          (_isDigit(_cur) ||
              ('abcdefABCDEF'.contains(_cur)) ||
              _cur == '_')) {
        _i++;
      }
    } else {
      while (!_atEnd && (_isDigit(_cur) || _cur == '_')) {
        _i++;
      }
      if (!_atEnd && _cur == '.') {
        _i++;
        while (!_atEnd && (_isDigit(_cur) || _cur == '_')) {
          _i++;
        }
      }
      if (!_atEnd && (_cur == 'e' || _cur == 'E')) {
        int j = _i + 1;
        if (j < code.length && (code[j] == '+' || code[j] == '-')) j++;
        if (j < code.length && _isDigit(code[j])) {
          _i = j;
          while (!_atEnd && _isDigit(_cur)) {
            _i++;
          }
        }
      }
    }
    // CSS units / JS bigint suffix ride along with the number.
    while (!_atEnd && (_isWordStart(_cur) || _cur == '%')) {
      _i++;
    }
    _emit(code.substring(start, _i), TokenKind.number);
    return true;
  }

  bool _tryWord() {
    if (!_isWordStart(_cur)) return false;
    final int start = _i;
    while (!_atEnd && _isWordChar(_cur)) {
      // A '-' only continues a word when followed by a word character
      // (CSS property names like font-size); `a-b` in code stays
      // identifier, operator, identifier. In Python/JS/SQL '-' is an
      // operator, so only allow it for CSS-ish rules: those have no
      // line comments and a block comment. Simpler: allow '-' inside
      // a word only when the whole hyphenated word is a known
      // keyword/builtin; checked below by rewinding.
      _i++;
    }
    String word = code.substring(start, _i);
    if (word.contains('-')) {
      final String lookup =
          rules.caseInsensitiveWords ? word.toLowerCase() : word;
      final bool known = rules.keywords.contains(lookup) ||
          rules.builtins.contains(lookup);
      if (!known) {
        // Rewind to the first '-': emit only the part before it.
        final int dash = word.indexOf('-');
        word = word.substring(0, dash);
        _i = start + dash;
      }
    }
    final String lookup =
        rules.caseInsensitiveWords ? word.toLowerCase() : word;
    TokenKind kind = TokenKind.plain;
    if (rules.keywords.contains(lookup)) {
      kind = TokenKind.keyword;
    } else if (rules.builtins.contains(lookup)) {
      kind = TokenKind.builtin;
    }
    _emit(word, kind);
    return true;
  }
}

// ---------------------------------------------------------------------------
// HTML (with CSS inside <style> and JS inside <script>)
// ---------------------------------------------------------------------------

List<CodeToken> _tokenizeHtml(String code) {
  final List<CodeToken> tokens = <CodeToken>[];
  void emit(String text, TokenKind kind) {
    if (text.isEmpty) return;
    if (tokens.isNotEmpty && tokens.last.kind == kind) {
      final CodeToken last = tokens.removeLast();
      tokens.add(CodeToken(last.text + text, kind));
    } else {
      tokens.add(CodeToken(text, kind));
    }
  }

  int i = 0;
  final String lower = code.toLowerCase();
  while (i < code.length) {
    // HTML comment.
    if (code.startsWith('<!--', i)) {
      final int end = code.indexOf('-->', i + 4);
      final int stop = end == -1 ? code.length : end + 3;
      emit(code.substring(i, stop), TokenKind.comment);
      i = stop;
      continue;
    }

    if (code[i] == '<') {
      // A tag: colour '<', '/', tag name as keyword; attribute names
      // as builtin; quoted attribute values as string; rest plain.
      final int tagStart = i;
      i++; // '<'
      if (i < code.length && code[i] == '/') i++;
      if (i < code.length && code[i] == '!') i++; // <!DOCTYPE ...>
      final int nameStart = i;
      while (i < code.length &&
          (_isWordChar(code[i]) && code[i] != '-')) {
        i++;
      }
      final String tagName = lower.substring(nameStart, i);
      emit(code.substring(tagStart, nameStart), TokenKind.plain);
      if (i > nameStart) {
        emit(code.substring(nameStart, i), TokenKind.keyword);
      }

      bool selfClosed = false;
      // Attributes until '>' or end of input.
      while (i < code.length && code[i] != '>') {
        final String c = code[i];
        if (c == '"' || c == "'") {
          final int sStart = i;
          i++;
          while (i < code.length && code[i] != c && code[i] != '\n') {
            i++;
          }
          if (i < code.length && code[i] == c) i++;
          emit(code.substring(sStart, i), TokenKind.string);
        } else if (_isWordStart(c)) {
          final int aStart = i;
          while (i < code.length &&
              (_isWordChar(code[i]) || code[i] == ':')) {
            i++;
          }
          emit(code.substring(aStart, i), TokenKind.builtin);
        } else {
          if (c == '/' && i + 1 < code.length && code[i + 1] == '>') {
            selfClosed = true;
          }
          emit(c, TokenKind.plain);
          i++;
        }
      }
      if (i < code.length && code[i] == '>') {
        emit('>', TokenKind.plain);
        i++;
      }

      // Embedded CSS / JS bodies.
      final bool isOpening = !(tagStart + 1 < code.length &&
          code[tagStart + 1] == '/');
      if (isOpening && !selfClosed &&
          (tagName == 'style' || tagName == 'script')) {
        final String closeTag = '</$tagName';
        final int closeAt = lower.indexOf(closeTag, i);
        final int bodyEnd = closeAt == -1 ? code.length : closeAt;
        if (bodyEnd > i) {
          final String body = code.substring(i, bodyEnd);
          final List<CodeToken> inner = tagName == 'style'
              ? _Scanner(body, _cssRules).run()
              : _Scanner(body, _jsRules).run();
          for (final CodeToken t in inner) {
            emit(t.text, t.kind);
          }
          i = bodyEnd;
        }
      }
      continue;
    }

    // Text content up to the next '<' (or a stray '<' handled above).
    final int next = code.indexOf('<', i);
    final int stop = next == -1 ? code.length : next;
    if (stop == i) {
      emit(code[i], TokenKind.plain);
      i++;
    } else {
      emit(code.substring(i, stop), TokenKind.plain);
      i = stop;
    }
  }
  return tokens;
}
