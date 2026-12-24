import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../domain/autocomplete.dart';
import '../domain/editor_logic.dart';
import '../domain/editor_settings.dart';
import '../domain/highlight.dart';
import '../models/models.dart';

export '../domain/editor_settings.dart';

/// In-house code editor for Mm Code.
///
/// Decision note: this is written in-house instead of using the
/// `re_editor` package because this build environment has no
/// pub.dev access to verify re_editor's API against, and an
/// unverified third-party API is a bigger risk than a small editor
/// built on Flutter's own [TextField] + [TextEditingController]
/// highlighting. Revisit if/when pub.dev access is available and
/// editor needs outgrow this.
///
/// V1.1 additions: editor themes/settings ([EditorSettings]),
/// word wrap, line-number toggle, tab size, current-line band,
/// bracket-match highlight, indent guides and VS Code-style
/// keyboard shortcuts forwarded as [EditorCommand]s.
///
/// Known limitations (documented honestly):
/// * Highlighting is regex/scanner-based (see domain/highlight.dart),
///   not a real parser; JS template-literal `${...}` interpolation
///   is coloured as string.
/// * Auto-pairing does not know whether the cursor is inside a
///   string or comment, so typing `(` inside a comment still adds
///   the closing `)`. Quote pairing is suppressed right after a word
///   character so apostrophes like `don't` stay single.
/// * Undo history is snapshot-based per change (capped at 100);
///   typing a bracket and its auto-closed pair is one undo step,
///   but fast typing is not coalesced into word-sized steps.
/// * Horizontal scrolling uses an estimated content width
///   (longest line x measured character width); very wide glyphs
///   (some Burmese text in comments) may need a small extra scroll.
/// * No code folding: a [TextField] cannot hide lines without
///   rewriting the underlying text, which would corrupt the file
///   being edited, so no fold markers are rendered (fake markers
///   that do not fold would be worse). Ctrl/Cmd+Shift+[ still
///   forwards [EditorCommand.foldToggle] to the host, which may
///   implement folding its own way; the editor itself does not.
/// * The current-line band and indent guides are painted in an
///   overlay aligned by line height + scroll offset (wrapped-line
///   heights are measured with [TextPainter] using the same style
///   and strut as the field). Alignment assumes the forced strut
///   height wins, which holds for the monospace font; exotic
///   fallback glyphs taller than the strut could drift by a pixel.
/// * Indent guides are drawn per non-blank line from that line's
///   own leading indent, so guides break across blank lines
///   instead of continuing through them like VS Code.

/// Commands the editor forwards to its host screen (save, find,
/// replace, go-to-line, comment, duplicate/delete line, fold).
///
/// When [CodeEditor.onCommand] is set, the host performs the
/// command (the editor does not also edit, so nothing is applied
/// twice). When it is null, comment/duplicate/delete-line fall
/// back to the editor's own implementations and the rest are
/// no-ops, so standalone uses (exercise screen) still behave.
enum EditorCommand {
  save,
  find,
  replace,
  goToLine,
  comment,
  duplicateLine,
  deleteLine,
  foldToggle,
}

// ---------------------------------------------------------------------------
// Tab-size-aware editing helpers.
//
// domain/editor_logic.dart is fixed at 4 spaces; these wrappers use
// it verbatim for tabSize 4 (identical behaviour to V1) and a
// generalised copy otherwise. They are public so the symbol row
// (and hosts) can apply exactly what the editor's Tab/Enter keys do.
// ---------------------------------------------------------------------------

String _indentUnit(int tabSize) => ' ' * (tabSize < 1 ? 1 : tabSize);

int _lineStartOf(String text, int offset) {
  int i = offset > text.length ? text.length : offset;
  if (i < 0) i = 0;
  while (i > 0 && text[i - 1] != '\n') {
    i--;
  }
  return i;
}

int _lineEndOf(String text, int offset) {
  int i = offset < 0 ? 0 : offset;
  while (i < text.length && text[i] != '\n') {
    i++;
  }
  return i;
}

TextSelection _safeSel(TextEditingValue v) {
  if (v.selection.isValid) return v.selection;
  return TextSelection.collapsed(offset: v.text.length);
}

TextEditingValue _mkValue(String text, TextSelection selection) {
  return TextEditingValue(
    text: text,
    selection: selection,
    composing: TextRange.empty,
  );
}

/// Line starts touched by [sel] (a selection ending exactly at a
/// line start does not touch that last line).
List<int> _touchedLineStarts(String text, TextSelection sel) {
  final int first = _lineStartOf(text, sel.start);
  int lastTouched = sel.isCollapsed ? sel.start : sel.end;
  if (!sel.isCollapsed &&
      lastTouched > sel.start &&
      lastTouched <= text.length &&
      text[lastTouched - 1] == '\n') {
    lastTouched--;
  }
  final List<int> starts = <int>[first];
  for (int i = first; i < lastTouched && i < text.length; i++) {
    if (text[i] == '\n') starts.add(i + 1);
  }
  return starts;
}

/// [indentSelection] generalised to [tabSize] spaces.
TextEditingValue editorIndentSelection(TextEditingValue v, int tabSize) {
  if (tabSize == 4) return indentSelection(v);
  final String unit = _indentUnit(tabSize);
  final TextSelection sel = _safeSel(v);
  final String text = v.text;
  if (sel.isCollapsed) {
    return _mkValue(
      text.substring(0, sel.start) + unit + text.substring(sel.start),
      TextSelection.collapsed(offset: sel.start + unit.length),
    );
  }
  final List<int> starts = _touchedLineStarts(text, sel);
  String newText = text;
  for (final int at in starts.reversed) {
    newText = newText.substring(0, at) + unit + newText.substring(at);
  }
  return _mkValue(
    newText,
    TextSelection(
      baseOffset: sel.start + unit.length,
      extentOffset: sel.end + unit.length * starts.length,
    ),
  );
}

/// [dedentSelection] generalised to [tabSize] spaces.
TextEditingValue editorDedentSelection(TextEditingValue v, int tabSize) {
  if (tabSize == 4) return dedentSelection(v);
  final int width = tabSize < 1 ? 1 : tabSize;
  final TextSelection sel = _safeSel(v);
  final String text = v.text;
  final List<int> starts = _touchedLineStarts(text, sel);
  final Map<int, int> removals = <int, int>{};
  for (final int at in starts) {
    int remove = 0;
    if (at < text.length && text[at] == '\t') {
      remove = 1;
    } else {
      while (remove < width &&
          at + remove < text.length &&
          text[at + remove] == ' ') {
        remove++;
      }
    }
    if (remove > 0) removals[at] = remove;
  }
  if (removals.isEmpty) return _mkValue(text, sel);
  String newText = text;
  final List<int> sorted = removals.keys.toList()..sort();
  for (final int at in sorted.reversed) {
    newText =
        newText.substring(0, at) + newText.substring(at + removals[at]!);
  }
  int shiftBefore(int offset) {
    int shift = 0;
    for (final MapEntry<int, int> e in removals.entries) {
      if (e.key < offset) {
        final int removedBefore =
            (offset - e.key) < e.value ? (offset - e.key) : e.value;
        shift += removedBefore;
      }
    }
    return shift;
  }

  return _mkValue(
    newText,
    TextSelection(
      baseOffset: sel.start - shiftBefore(sel.start),
      extentOffset: sel.end - shiftBefore(sel.end),
    ),
  );
}

/// [handleNewline] generalised so the extra indent level after
/// `:`/`{`/`[`/`(` is [tabSize] spaces.
TextEditingValue editorHandleNewline(TextEditingValue v, int tabSize) {
  if (tabSize == 4) return handleNewline(v);
  final TextSelection sel = _safeSel(v);
  final String text = v.text;
  final int lineStart = _lineStartOf(text, sel.start);
  int indentEnd = lineStart;
  while (indentEnd < text.length &&
      (text[indentEnd] == ' ' || text[indentEnd] == '\t')) {
    indentEnd++;
  }
  final int indentLimit = indentEnd < sel.start ? indentEnd : sel.start;
  final String indent = text.substring(lineStart, indentLimit);
  final String trimmed = text.substring(lineStart, sel.start).trimRight();
  final bool opensBlock = trimmed.endsWith(':') ||
      trimmed.endsWith('{') ||
      trimmed.endsWith('[') ||
      trimmed.endsWith('(');
  final String newIndent =
      opensBlock ? '$indent${_indentUnit(tabSize)}' : indent;
  const Map<String, String> pairs = <String, String>{
    '(': ')',
    '[': ']',
    '{': '}',
  };
  final String? charBefore =
      sel.isCollapsed && sel.start > 0 ? text[sel.start - 1] : null;
  final String? charAfter =
      sel.isCollapsed && sel.start < text.length ? text[sel.start] : null;
  if (charBefore != null &&
      charAfter != null &&
      pairs[charBefore] == charAfter) {
    final String insertion = '\n$newIndent\n$indent';
    return _mkValue(
      text.substring(0, sel.start) + insertion + text.substring(sel.start),
      TextSelection.collapsed(offset: sel.start + 1 + newIndent.length),
    );
  }
  final String insertion = '\n$newIndent';
  return _mkValue(
    text.replaceRange(sel.start, sel.end, insertion),
    TextSelection.collapsed(offset: sel.start + insertion.length),
  );
}

/// Line-comment prefix for [language], or null when the language
/// only has block comments (CSS, HTML).
String? _lineCommentPrefix(EditorLanguage language) {
  switch (language) {
    case EditorLanguage.python:
      return '#';
    case EditorLanguage.sql:
      return '--';
    case EditorLanguage.javascript:
    case EditorLanguage.webJavascript:
    case EditorLanguage.react:
    case EditorLanguage.vue:
      return '//';
    case EditorLanguage.css:
    case EditorLanguage.html:
      return null;
  }
}

/// Toggles comments on the lines touched by the selection.
///
/// Python/SQL/JS use line comments (`#`, `--`, `//`) inserted at
/// each non-blank line's first non-whitespace character; if every
/// non-blank touched line is already commented, the prefixes are
/// removed instead. CSS/HTML wrap/unwrap the selection (or the
/// cursor line's trimmed content) in `/* ... */` / `<!-- ... -->`.
TextEditingValue toggleCommentValue(
  TextEditingValue v,
  EditorLanguage language,
) {
  final TextSelection sel = _safeSel(v);
  final String text = v.text;
  final String? prefix = _lineCommentPrefix(language);

  if (prefix == null) {
    final String open =
        language == EditorLanguage.html ? '<!-- ' : '/* ';
    final String close =
        language == EditorLanguage.html ? ' -->' : ' */';
    int from = sel.start;
    int to = sel.end;
    if (sel.isCollapsed) {
      final int ls = _lineStartOf(text, sel.start);
      final int le = _lineEndOf(text, sel.start);
      from = ls;
      while (from < le && (text[from] == ' ' || text[from] == '\t')) {
        from++;
      }
      to = le;
      while (to > from && (text[to - 1] == ' ' || text[to - 1] == '\t')) {
        to--;
      }
      if (from >= to) return _mkValue(text, sel); // blank line
    }
    final String inner = text.substring(from, to);
    final String openTrim = open.trimRight();
    final String closeTrim = close.trimLeft();
    if (inner.startsWith(openTrim) && inner.endsWith(closeTrim) &&
        inner.length >= openTrim.length + closeTrim.length) {
      String stripped =
          inner.substring(openTrim.length, inner.length - closeTrim.length);
      if (stripped.startsWith(' ')) stripped = stripped.substring(1);
      if (stripped.endsWith(' ')) {
        stripped = stripped.substring(0, stripped.length - 1);
      }
      return _mkValue(
        text.substring(0, from) + stripped + text.substring(to),
        TextSelection(
          baseOffset: from,
          extentOffset: from + stripped.length,
        ),
      );
    }
    return _mkValue(
      text.substring(0, from) + open + inner + close + text.substring(to),
      TextSelection(
        baseOffset: from + open.length,
        extentOffset: from + open.length + inner.length,
      ),
    );
  }

  final List<int> starts = _touchedLineStarts(text, sel);
  // For each touched line: insertion point (first non-ws) and
  // whether it is blank / already commented.
  final List<int> points = <int>[];
  bool allCommented = true;
  bool anyContent = false;
  for (final int ls in starts) {
    final int le = _lineEndOf(text, ls);
    int p = ls;
    while (p < le && (text[p] == ' ' || text[p] == '\t')) {
      p++;
    }
    points.add(p);
    if (p >= le) continue; // blank line
    anyContent = true;
    if (!text.startsWith(prefix, p)) allCommented = false;
  }
  if (!anyContent) return _mkValue(text, sel);

  // (offset, delta) edits, applied back-to-front; selection is
  // shifted by the deltas that fall before it.
  final List<List<int>> edits = <List<int>>[];
  String newText = text;
  for (int i = starts.length - 1; i >= 0; i--) {
    final int p = points[i];
    final int le = _lineEndOf(text, starts[i]);
    if (p >= le) continue;
    if (allCommented) {
      int remove = prefix.length;
      if (p + remove < text.length && text[p + remove] == ' ') remove++;
      newText = newText.substring(0, p) + newText.substring(p + remove);
      edits.add(<int>[p, -remove]);
    } else {
      final String insertion = '$prefix ';
      newText =
          newText.substring(0, p) + insertion + newText.substring(p);
      edits.add(<int>[p, insertion.length]);
    }
  }
  int shift(int offset) {
    int delta = 0;
    for (final List<int> e in edits) {
      if (e[0] < offset || (e[0] == offset && e[1] > 0)) delta += e[1];
    }
    final int shifted = offset + delta;
    return shifted < 0 ? 0 : shifted;
  }

  return _mkValue(
    newText,
    TextSelection(
      baseOffset: shift(sel.start),
      extentOffset: shift(sel.end),
    ),
  );
}

/// Duplicates the lines touched by the selection directly below
/// them; the selection moves onto the copy.
TextEditingValue duplicateLineValue(TextEditingValue v) {
  final TextSelection sel = _safeSel(v);
  final String text = v.text;
  final List<int> starts = _touchedLineStarts(text, sel);
  final int from = starts.first;
  final int to = _lineEndOf(text, starts.last);
  final String block = text.substring(from, to);
  final String newText =
      '${text.substring(0, to)}\n$block${text.substring(to)}';
  final int shift = block.length + 1;
  return _mkValue(
    newText,
    TextSelection(
      baseOffset: sel.start + shift,
      extentOffset: sel.end + shift,
    ),
  );
}

/// Deletes the lines touched by the selection (including one
/// newline); the cursor lands at the start of the following line,
/// or at the end of the previous line when deleting at EOF.
TextEditingValue deleteLineValue(TextEditingValue v) {
  final TextSelection sel = _safeSel(v);
  final String text = v.text;
  final List<int> starts = _touchedLineStarts(text, sel);
  final int from = starts.first;
  final int lineEnd = _lineEndOf(text, starts.last);
  final int to = lineEnd < text.length ? lineEnd + 1 : lineEnd;
  // Deleting the last line(s) also removes the preceding newline
  // so no dangling empty line is left behind.
  final int effectiveFrom = (to == text.length && from > 0) ? from - 1 : from;
  final String newText =
      text.substring(0, effectiveFrom) + text.substring(to);
  final int cursor =
      effectiveFrom <= newText.length ? effectiveFrom : newText.length;
  return _mkValue(newText, TextSelection.collapsed(offset: cursor));
}

/// Text controller that colourises code via [tokenize] and keeps its
/// own undo/redo snapshot stacks.
class CodeEditingController extends TextEditingController {
  /// Strict editor language of this file (HTML/CSS/JS separate).
  EditorLanguage language;

  /// Whether to use the dark colour palette when [palette] is null.
  /// [CodeEditor] sets this from the effective theme on every
  /// build; screens using the controller without [CodeEditor]
  /// should set it (or [palette]) themselves.
  bool dark;

  /// Theme palette applied to token colours and bracket-match
  /// highlight. [CodeEditor] sets this on every build from its
  /// effective [EditorSettings]; null keeps the legacy dark/light
  /// colours selected by [dark].
  EditorPalette? palette;

  CodeEditingController({
    String? text,
    this.language = EditorLanguage.python,
    this.dark = false,
    this.palette,
  }) : super(text: text);

  static const int _maxHistory = 100;
  final List<TextEditingValue> _undoStack = <TextEditingValue>[];
  final List<TextEditingValue> _redoStack = <TextEditingValue>[];
  bool _applyingHistory = false;
  bool _suppressAutoTransform = false;

  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;

  @override
  set value(TextEditingValue newValue) {
    if (!_applyingHistory && newValue.text != value.text) {
      _undoStack.add(value);
      if (_undoStack.length > _maxHistory) {
        _undoStack.removeAt(0);
      }
      _redoStack.clear();
    }
    super.value = newValue;
  }

  void undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(value);
    final TextEditingValue target = _undoStack.removeLast();
    _applyingHistory = true;
    _suppressAutoTransform = true;
    value = target;
    _applyingHistory = false;
  }

  void redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(value);
    final TextEditingValue target = _redoStack.removeLast();
    _applyingHistory = true;
    _suppressAutoTransform = true;
    value = target;
    _applyingHistory = false;
  }

  /// Marks the next value change as programmatic (undo/redo, loading
  /// a file, applying a template) so [CodeEditor] does not treat a
  /// single inserted bracket/newline in it as user typing and
  /// auto-pair/auto-indent it. Undo/redo set this themselves.
  void markProgrammaticEdit() {
    _suppressAutoTransform = true;
  }

  /// Returns and clears the programmatic-edit flag. Used by
  /// [CodeEditor]; screens normally do not need this.
  /// Peek at the programmatic-edit flag without clearing it.
  bool get hasSuppressAutoTransform => _suppressAutoTransform;

  bool consumeSuppressAutoTransform() {
    final bool v = _suppressAutoTransform;
    _suppressAutoTransform = false;
    return v;
  }

  Color _colorFor(TokenKind kind) {
    final EditorPalette? p = palette;
    if (p != null) {
      switch (kind) {
        case TokenKind.keyword:
          return Color(p.keyword);
        case TokenKind.string:
          return Color(p.string);
        case TokenKind.number:
          return Color(p.number);
        case TokenKind.comment:
          return Color(p.comment);
        case TokenKind.builtin:
          return Color(p.builtin);
        case TokenKind.plain:
          return Color(p.plain);
      }
    }
    if (dark) {
      switch (kind) {
        case TokenKind.keyword:
          return const Color(0xFFC792EA);
        case TokenKind.string:
          return const Color(0xFFC3E88D);
        case TokenKind.number:
          return const Color(0xFFF78C6C);
        case TokenKind.comment:
          return const Color(0xFF7A7E9B);
        case TokenKind.builtin:
          return const Color(0xFF82AAFF);
        case TokenKind.plain:
          return const Color(0xFFD6DEEB);
      }
    }
    switch (kind) {
      case TokenKind.keyword:
        return const Color(0xFF7C3AED);
      case TokenKind.string:
        return const Color(0xFF15803D);
      case TokenKind.number:
        return const Color(0xFFC2410C);
      case TokenKind.comment:
        return const Color(0xFF6B7280);
      case TokenKind.builtin:
        return const Color(0xFF1D4ED8);
      case TokenKind.plain:
        return const Color(0xFF1F2937);
    }
  }

  /// Offsets of the bracket pair adjacent to a collapsed cursor
  /// (empty when there is none). Brackets inside strings/comments
  /// are ignored, using the same tokens that colour the text.
  Set<int> _matchedBracketOffsets(String text, List<CodeToken> tokens) {
    final TextSelection sel = value.selection;
    if (!sel.isValid || !sel.isCollapsed) return const <int>{};
    const Map<String, String> openToClose = <String, String>{
      '(': ')',
      '[': ']',
      '{': '}',
    };
    const Map<String, String> closeToOpen = <String, String>{
      ')': '(',
      ']': '[',
      '}': '{',
    };

    // Ranges covered by string/comment tokens.
    final List<List<int>> ignored = <List<int>>[];
    int offset = 0;
    for (final CodeToken token in tokens) {
      if (token.kind == TokenKind.string ||
          token.kind == TokenKind.comment) {
        ignored.add(<int>[offset, offset + token.text.length]);
      }
      offset += token.text.length;
    }
    bool isIgnored(int at) {
      for (final List<int> range in ignored) {
        if (at >= range[0] && at < range[1]) return true;
      }
      return false;
    }

    Set<int>? matchFrom(int at) {
      if (at < 0 || at >= text.length || isIgnored(at)) return null;
      final String ch = text[at];
      if (openToClose.containsKey(ch)) {
        int depth = 0;
        for (int i = at; i < text.length; i++) {
          if (isIgnored(i)) continue;
          if (text[i] == ch) depth++;
          if (text[i] == openToClose[ch]) {
            depth--;
            if (depth == 0) return <int>{at, i};
          }
        }
        return null;
      }
      if (closeToOpen.containsKey(ch)) {
        int depth = 0;
        for (int i = at; i >= 0; i--) {
          if (isIgnored(i)) continue;
          if (text[i] == ch) depth++;
          if (text[i] == closeToOpen[ch]) {
            depth--;
            if (depth == 0) return <int>{at, i};
          }
        }
        return null;
      }
      return null;
    }

    // Prefer the bracket just before the cursor (the one just
    // typed / stepped over), then the one at the cursor.
    return matchFrom(sel.start - 1) ??
        matchFrom(sel.start) ??
        const <int>{};
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final String text = value.text;
    if (text.isEmpty) {
      return TextSpan(style: style, text: '');
    }
    final List<CodeToken> tokens = tokenize(text, language);
    final TextRange composing = value.composing;
    final bool hasComposing =
        withComposing && composing.isValid && !composing.isCollapsed;
    final Set<int> brackets = _matchedBracketOffsets(text, tokens);
    final Color bracketBg = palette != null
        ? Color(palette!.bracketMatch)
        : (dark
            ? const Color(0xFF3B4261)
            : const Color(0xFFDDEBF7));

    final List<TextSpan> children = <TextSpan>[];
    int offset = 0;
    for (final CodeToken token in tokens) {
      final TextStyle tokenStyle = TextStyle(
        color: _colorFor(token.kind),
        fontStyle:
            token.kind == TokenKind.comment ? FontStyle.italic : null,
      );
      final int tokenStart = offset;
      final int tokenEnd = offset + token.text.length;
      offset = tokenEnd;

      if (!hasComposing && brackets.isEmpty) {
        children.add(TextSpan(text: token.text, style: tokenStyle));
        continue;
      }
      // Split the token at composing-range and bracket boundaries
      // so those single characters / ranges can be decorated
      // (IME underline, bracket-match background) without losing
      // the token colour.
      final Set<int> cuts = <int>{tokenStart, tokenEnd};
      if (hasComposing) {
        if (composing.start > tokenStart && composing.start < tokenEnd) {
          cuts.add(composing.start);
        }
        if (composing.end > tokenStart && composing.end < tokenEnd) {
          cuts.add(composing.end);
        }
      }
      for (final int b in brackets) {
        if (b > tokenStart && b < tokenEnd) cuts.add(b);
        if (b + 1 > tokenStart && b + 1 < tokenEnd) cuts.add(b + 1);
      }
      final List<int> sortedCuts = cuts.toList()..sort();
      for (int i = 0; i + 1 < sortedCuts.length; i++) {
        final int from = sortedCuts[i];
        final int to = sortedCuts[i + 1];
        if (to <= from) continue;
        TextStyle partStyle = tokenStyle;
        if (hasComposing && from >= composing.start && from < composing.end) {
          partStyle = partStyle.copyWith(
            decoration: TextDecoration.underline,
          );
        }
        if (brackets.contains(from)) {
          partStyle = partStyle.copyWith(backgroundColor: bracketBg);
        }
        children.add(TextSpan(
          text: text.substring(from, to),
          style: partStyle,
        ));
      }
    }
    return TextSpan(style: style, children: children);
  }
}

/// Code editor with line-number gutter, syntax highlighting,
/// auto-indent and bracket auto-close.
///
/// Give it a bounded height (e.g. inside [Expanded] or a [SizedBox]);
/// with unbounded height it falls back to 300 logical pixels.
///
/// Settings: when [settings] is provided it fully drives theme,
/// font size, word wrap, line numbers and tab size ([fontSize] is
/// then ignored). When [settings] is null the editor follows the
/// app brightness (Tokyo Night in dark mode, GitHub Light in light
/// mode) at [fontSize], with wrap off, line numbers on, tab size 4
/// — the V1 behaviour.
class CodeEditor extends StatefulWidget {
  final CodeEditingController controller;
  final double fontSize;
  final bool readOnly;
  final ValueChanged<String>? onChanged;

  /// Editor theme/settings; see class doc for precedence.
  final EditorSettings? settings;

  /// Receives keyboard-shortcut commands (Ctrl/Cmd+S/F/H/G,
  /// Ctrl/Cmd+/ comment, Ctrl/Cmd+D duplicate line,
  /// Ctrl/Cmd+Shift+K delete line, Ctrl/Cmd+Shift+[ fold).
  /// When set, the host performs the command and the editor does
  /// not edit text itself for it. When null, comment/duplicate/
  /// delete fall back to built-in implementations.
  final void Function(EditorCommand)? onCommand;

  /// When provided, applied to [CodeEditingController.language] on
  /// every build (highlighting, autocomplete, comment prefix).
  /// When null, the controller's own language is left untouched.
  final EditorLanguage? editorLanguage;

  const CodeEditor({
    super.key,
    required this.controller,
    this.fontSize = 15,
    this.readOnly = false,
    this.onChanged,
    this.settings,
    this.onCommand,
    this.editorLanguage,
  });

  @override
  State<CodeEditor> createState() => _CodeEditorState();
}

class _CodeEditorState extends State<CodeEditor> {
  final ScrollController _editorScroll = ScrollController();
  final ScrollController _gutterScroll = ScrollController();
  final ScrollController _hScroll = ScrollController();
  late final FocusNode _focusNode;
  late TextEditingValue _lastValue;
  bool _applyingTransform = false;
  List<CompletionItem> _suggestions = const <CompletionItem>[];

  /// When a newline was last inserted (any path). The IME action
  /// callback (onSubmitted) dedupes against this: keyboards that
  /// BOTH commit '\n' and send the editor action must not get
  /// two newlines (v1.3.2 Enter fix).
  DateTime? _lastNewlineAt;
  bool _suggestionRefreshQueued = false;
  bool _rebuildQueued = false;

  /// 0-based line containing the cursor, for the gutter highlight.
  /// The current-line band itself is painted from the controller
  /// directly (see [_EditorOverlayPainter]), so it tracks the
  /// cursor even between rebuilds.
  int _currentLine = 0;

  static const double _lineHeightFactor = 1.4;
  static const double _padding = 12;

  int get _tabSize => widget.settings?.tabSize ?? 4;
  bool get _wordWrap => widget.settings?.wordWrap ?? false;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode(onKeyEvent: _onKeyEvent);
    _focusNode.addListener(_onFocusChanged);
    _lastValue = widget.controller.value;
    _currentLine = _lineOfOffset(
      widget.controller.text,
      widget.controller.selection.isValid
          ? widget.controller.selection.start
          : 0,
    );
    widget.controller.addListener(_onControllerChanged);
    _editorScroll.addListener(_syncGutter);
  }

  static int _lineOfOffset(String text, int offset) {
    int line = 0;
    final int end = offset.clamp(0, text.length).toInt();
    for (int i = 0; i < end; i++) {
      if (text[i] == '\n') line++;
    }
    return line;
  }

  void _onFocusChanged() {
    if (mounted) setState(() {});
    _queueSuggestionRefresh();
  }

  /// Insert a newline at the cursor with auto-indent. Used by the
  /// Enter key handler and exposed for the symbol-row Enter button,
  /// so Enter works on every keyboard (Smith, 2026-12-24: "Enter
  /// နက် အောက်ကို ဆင်းမရပါ" — Enter did not move to a new line;
  /// previously Enter was not handled here at all and relied solely
  /// on the soft keyboard's IME action, which some Android
  /// keyboards deliver as a key event / IME_ACTION_NONE no-op
  /// instead of committing a newline).
  void insertNewline() {
    if (widget.readOnly) return;
    _lastNewlineAt = DateTime.now();
    widget.controller.markProgrammaticEdit();
    widget.controller.value =
        editorHandleNewline(widget.controller.value, _tabSize);
    _focusNode.requestFocus();
    _queueSuggestionRefresh();
  }

  /// Soft-keyboard Enter delivered as an editor action instead of
  /// a committed '\n' (see textInputAction note in build).
  /// onEditingComplete and onSubmitted both fire for one press;
  /// the timestamp dedupe collapses them (and a just-committed
  /// newline) into exactly one newline.
  void _onImeActionEnter() {
    if (widget.readOnly) return;
    final last = _lastNewlineAt;
    if (last != null &&
        DateTime.now().difference(last) <
            const Duration(milliseconds: 400)) {
      return;
    }
    insertNewline();
  }

  /// Maps a Ctrl/Cmd shortcut to an [EditorCommand], or null.
  EditorCommand? _commandForKey(KeyEvent event) {
    final HardwareKeyboard keyboard = HardwareKeyboard.instance;
    final bool mod = keyboard.isControlPressed || keyboard.isMetaPressed;
    if (!mod || keyboard.isAltPressed) return null;
    final LogicalKeyboardKey key = event.logicalKey;
    if (key == LogicalKeyboardKey.keyS) return EditorCommand.save;
    if (key == LogicalKeyboardKey.keyF) return EditorCommand.find;
    if (key == LogicalKeyboardKey.keyH) return EditorCommand.replace;
    if (key == LogicalKeyboardKey.keyG) return EditorCommand.goToLine;
    if (key == LogicalKeyboardKey.slash) return EditorCommand.comment;
    if (key == LogicalKeyboardKey.keyD) {
      return EditorCommand.duplicateLine;
    }
    if (key == LogicalKeyboardKey.keyK && keyboard.isShiftPressed) {
      return EditorCommand.deleteLine;
    }
    if (key == LogicalKeyboardKey.bracketLeft &&
        keyboard.isShiftPressed) {
      return EditorCommand.foldToggle;
    }
    return null;
  }

  bool _isUndoRedoKey(KeyEvent event) {
    final HardwareKeyboard keyboard = HardwareKeyboard.instance;
    final bool mod = keyboard.isControlPressed || keyboard.isMetaPressed;
    if (!mod || keyboard.isAltPressed) return false;
    final LogicalKeyboardKey key = event.logicalKey;
    if (key == LogicalKeyboardKey.keyZ) {
      if (keyboard.isShiftPressed) {
        widget.controller.redo();
      } else {
        widget.controller.undo();
      }
      return true;
    }
    if (key == LogicalKeyboardKey.keyY) {
      widget.controller.redo();
      return true;
    }
    return false;
  }

  /// Forwards [command] to the host, or applies the built-in
  /// fallback when there is no host handler. See [EditorCommand].
  void _dispatchCommand(EditorCommand command) {
    final void Function(EditorCommand)? handler = widget.onCommand;
    if (handler != null) {
      handler(command);
      return;
    }
    if (widget.readOnly) return;
    final CodeEditingController controller = widget.controller;
    switch (command) {
      case EditorCommand.comment:
        controller.markProgrammaticEdit();
        controller.value =
            toggleCommentValue(controller.value, controller.language);
        break;
      case EditorCommand.duplicateLine:
        controller.markProgrammaticEdit();
        controller.value = duplicateLineValue(controller.value);
        break;
      case EditorCommand.deleteLine:
        controller.markProgrammaticEdit();
        controller.value = deleteLineValue(controller.value);
        break;
      case EditorCommand.save:
      case EditorCommand.find:
      case EditorCommand.replace:
      case EditorCommand.goToLine:
      case EditorCommand.foldToggle:
        break; // Host-only commands; nothing to do standalone.
    }
  }

  /// Enter always inserts a newline (hardware + soft keyboards that
  /// send key events). Tab: accept the top suggestion when the bar
  /// is showing, otherwise indent (VS Code behaviour); Shift+Tab
  /// dedents. Ctrl/Cmd shortcuts dispatch [EditorCommand]s and are
  /// always consumed so the browser/OS default never fires.
  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent) {
      final EditorCommand? command = _commandForKey(event);
      if (command != null) {
        final bool allowedWhenReadOnly =
            command == EditorCommand.save ||
                command == EditorCommand.find ||
                command == EditorCommand.replace ||
                command == EditorCommand.goToLine;
        if (!widget.readOnly || allowedWhenReadOnly) {
          _dispatchCommand(command);
        }
        return KeyEventResult.handled;
      }
      if (!widget.readOnly && _isUndoRedoKey(event)) {
        return KeyEventResult.handled;
      }
    }
    if (widget.readOnly) return KeyEventResult.ignored;
    if ((event is KeyDownEvent || event is KeyRepeatEvent) &&
        (event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter ||
            event.character == '\n' ||
            event.character == '\r')) {
      // A modified Enter (Ctrl/Cmd+Enter etc.) is not a newline.
      final HardwareKeyboard keyboard = HardwareKeyboard.instance;
      if (keyboard.isControlPressed ||
          keyboard.isMetaPressed ||
          keyboard.isAltPressed) {
        return KeyEventResult.ignored;
      }
      insertNewline();
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.tab) {
      if (HardwareKeyboard.instance.isShiftPressed) {
        widget.controller.markProgrammaticEdit();
        widget.controller.value =
            editorDedentSelection(widget.controller.value, _tabSize);
      } else if (_suggestions.isNotEmpty) {
        _applySuggestion(_suggestions.first);
      } else {
        widget.controller.markProgrammaticEdit();
        widget.controller.value =
            editorIndentSelection(widget.controller.value, _tabSize);
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _applySuggestion(CompletionItem item) {
    widget.controller.markProgrammaticEdit();
    widget.controller.value =
        applyCompletion(widget.controller.value, item);
    _focusNode.requestFocus();
    _queueSuggestionRefresh();
  }

  void _queueSuggestionRefresh() {
    if (_suggestionRefreshQueued) return;
    _suggestionRefreshQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _suggestionRefreshQueued = false;
      if (!mounted) return;
      final TextEditingValue v = widget.controller.value;
      final List<CompletionItem> next = (widget.readOnly ||
              !_focusNode.hasFocus ||
              !v.selection.isValid ||
              !v.selection.isCollapsed)
          ? const <CompletionItem>[]
          : suggestionsFor(
              widget.controller.language, v.text, v.selection.start);
      final String oldLabels =
          _suggestions.map((CompletionItem e) => e.label).join('|');
      final String newLabels =
          next.map((CompletionItem e) => e.label).join('|');
      if (oldLabels != newLabels) {
        setState(() => _suggestions = next);
      }
    });
  }

  @override
  void didUpdateWidget(CodeEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
      _lastValue = widget.controller.value;
      _currentLine = _lineOfOffset(
        widget.controller.text,
        widget.controller.selection.isValid
            ? widget.controller.selection.start
            : 0,
      );
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _editorScroll.removeListener(_syncGutter);
    _editorScroll.dispose();
    _gutterScroll.dispose();
    _hScroll.dispose();
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    super.dispose();
  }

  void _syncGutter() {
    if (!_gutterScroll.hasClients || !_editorScroll.hasClients) return;
    final double target = _editorScroll.offset
        .clamp(
          _gutterScroll.position.minScrollExtent,
          _gutterScroll.position.maxScrollExtent,
        )
        .toDouble();
    if ((target - _gutterScroll.offset).abs() > 0.5) {
      _gutterScroll.jumpTo(target);
    }
  }

  /// Rebuild after the frame (a controller change can arrive during
  /// a parent's build, where setState would throw).
  void _queueRebuild() {
    if (_rebuildQueued) return;
    _rebuildQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _rebuildQueued = false;
      if (mounted) setState(() {});
    });
  }

  void _onControllerChanged() {
    if (_applyingTransform) return;
    final TextEditingValue newValue = widget.controller.value;
    // IME composing (Myanmar keyboards compose multi-codepoint
    // syllables): never rewrite the value mid-composition — doing
    // so drops the composing region and typing/Enter breaks
    // (Smith phone v1.3.0). The committed value is handled on the
    // next change, when composing has collapsed.
    if (newValue.composing.isValid && !newValue.composing.isCollapsed) {
      _lastValue = newValue;
      widget.onChanged?.call(newValue.text);
      return;
    }
    final TextEditingValue oldValue = _lastValue;
    if (newValue.text.length == oldValue.text.length + 1 &&
        newValue.selection.isCollapsed &&
        newValue.selection.start > 0 &&
        newValue.selection.start <= newValue.text.length &&
        newValue.text[newValue.selection.start - 1] == '\n' &&
        !widget.controller.hasSuppressAutoTransform) {
      // Keyboard committed a newline itself; an editor-action
      // callback arriving right after must not add another.
      _lastNewlineAt = DateTime.now();
    }
    if (newValue.text == oldValue.text) {
      _lastValue = newValue;
      // Cursor moved: gutter current-line number may need repaint.
      // (The band/indent overlay repaints itself via the controller
      // listenable, without a rebuild.)
      if (newValue.selection.isValid) {
        final int line =
            _lineOfOffset(newValue.text, newValue.selection.start);
        if (line != _currentLine) {
          _currentLine = line;
          _queueRebuild();
        }
      }
      _queueSuggestionRefresh();
      return;
    }

    TextEditingValue finalValue = newValue;
    final bool programmatic =
        widget.controller.consumeSuppressAutoTransform();
    if (!programmatic && !widget.readOnly) {
      final TextEditingValue? transformed =
          _autoTransform(oldValue, newValue);
      if (transformed != null &&
          (transformed.text != newValue.text ||
              transformed.selection != newValue.selection)) {
        _applyingTransform = true;
        widget.controller.value = transformed;
        _applyingTransform = false;
        finalValue = transformed;
      }
    }

    _lastValue = finalValue;
    _queueSuggestionRefresh();
    if (finalValue.selection.isValid) {
      _currentLine =
          _lineOfOffset(finalValue.text, finalValue.selection.start);
    }
    if (lineCountOf(finalValue.text) != lineCountOf(oldValue.text) ||
        _wordWrap) {
      // Rebuild the gutter. In wrap mode any text change can change
      // a line's wrapped height, so rebuild then too.
      _queueRebuild();
    }
    widget.onChanged?.call(finalValue.text);
  }

  /// Detects a single-character insertion replacing the old
  /// selection and applies auto-indent / auto-pair / skip-over.
  /// Returns null for pastes, deletions and anything else.
  TextEditingValue? _autoTransform(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final TextSelection oldSel = oldValue.selection;
    if (!oldSel.isValid) return null;
    if (newValue.text.length !=
        oldValue.text.length - (oldSel.end - oldSel.start) + 1) {
      return null;
    }
    if (!newValue.selection.isCollapsed ||
        newValue.selection.start != oldSel.start + 1) {
      return null;
    }
    final String inserted = newValue.text[oldSel.start];
    final String reconstructed = oldValue.text.substring(0, oldSel.start) +
        inserted +
        oldValue.text.substring(oldSel.end);
    if (reconstructed != newValue.text) return null;

    if (inserted == '\n') {
      return editorHandleNewline(oldValue, _tabSize);
    }
    if (widget.controller.language == EditorLanguage.html) {
      // '<' pairs with '>' so typing <h1> flows: <, h, 1, then '>'
      // steps over the paired '>' and auto-closes </h1>.
      if (inserted == '<') {
        final String text = oldValue.text.substring(0, oldSel.start) +
            '<>' +
            oldValue.text.substring(oldSel.end);
        return TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: oldSel.start + 1),
        );
      }
      if (inserted == '>') {
        if (oldSel.isCollapsed &&
            oldSel.start < oldValue.text.length &&
            oldValue.text[oldSel.start] == '>') {
          final TextEditingValue stepped = TextEditingValue(
            text: oldValue.text,
            selection: TextSelection.collapsed(offset: oldSel.start + 1),
          );
          return autoCloseHtmlTag(stepped) ?? stepped;
        }
        return autoCloseHtmlTag(newValue);
      }
    }
    const String openers = '([{"\'';
    if (openers.contains(inserted)) {
      // Don't pair a quote right after a word character (don't,
      // it's) — that is an apostrophe, not a string start.
      if ((inserted == '"' || inserted == "'") &&
          oldSel.start > 0 &&
          _isWordChar(oldValue.text[oldSel.start - 1])) {
        return null;
      }
      return insertSymbol(oldValue, inserted);
    }
    // Typing a closing bracket that auto-close already placed:
    // step over it instead of duplicating it.
    const String closers = ')]}';
    if (closers.contains(inserted) &&
        oldSel.isCollapsed &&
        oldSel.start < oldValue.text.length &&
        oldValue.text[oldSel.start] == inserted) {
      return TextEditingValue(
        text: oldValue.text,
        selection: TextSelection.collapsed(offset: oldSel.start + 1),
      );
    }
    return null;
  }

  bool _isWordChar(String c) {
    final int u = c.codeUnitAt(0);
    return (u >= 0x41 && u <= 0x5A) ||
        (u >= 0x61 && u <= 0x7A) ||
        (u >= 0x30 && u <= 0x39) ||
        u == 0x5F ||
        u >= 0x80;
  }

  double _estimatedContentWidth(double availableWidth, double charWidth) {
    int longest = 0;
    for (final String line in widget.controller.text.split('\n')) {
      if (line.length > longest) longest = line.length;
    }
    final double estimated = longest * charWidth + _padding * 2 + 24;
    return estimated > availableWidth ? estimated : availableWidth;
  }

  /// Height of one logical line when word wrap is on, measured
  /// with the same style/strut the [TextField] uses.
  static double _wrappedLineHeight(
    String line,
    TextStyle style,
    StrutStyle strut,
    double maxWidth,
    double lineHeight,
  ) {
    if (maxWidth <= 0) return lineHeight;
    final TextPainter painter = TextPainter(
      text: TextSpan(text: line.isEmpty ? ' ' : line, style: style),
      textDirection: TextDirection.ltr,
      strutStyle: strut,
    )..layout(maxWidth: maxWidth);
    final double height = painter.height;
    painter.dispose();
    // Never shorter than one row, whatever the measurer says.
    return height < lineHeight ? lineHeight : height;
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool appDark = theme.brightness == Brightness.dark;
    final EditorSettings settings = widget.settings ??
        EditorSettings(
          theme: appDark
              ? EditorThemeId.tokyoNight
              : EditorThemeId.githubLight,
          fontSize: widget.fontSize,
        );
    final EditorPalette palette = paletteFor(settings.theme);
    // Same pattern as the old `dark` flag: the controller reads
    // these in buildTextSpan, which re-runs when this rebuilds.
    widget.controller.palette = palette;
    widget.controller.dark = settings.theme.isDark;
    if (widget.editorLanguage != null) {
      widget.controller.language = widget.editorLanguage!;
    }

    final double fontSize = settings.fontSize;
    final double lineHeight = fontSize * _lineHeightFactor;
    final List<String> lines = widget.controller.text.split('\n');
    final int lineCount = lines.length;
    final Color background = Color(palette.bg);
    final Color gutterBackground = Color(palette.gutterBg);
    final Color gutterText = Color(palette.gutterText);
    final Color divider = Color(palette.divider);
    final Color plain = Color(palette.plain);

    final TextStyle codeStyle = TextStyle(
      fontFamily: 'monospace',
      fontFamilyFallback: const <String>['NotoSansMyanmar'],
      fontSize: fontSize,
      height: _lineHeightFactor,
      color: plain,
    );
    final StrutStyle strut = StrutStyle(
      fontFamily: 'monospace',
      fontFamilyFallback: const <String>['NotoSansMyanmar'],
      fontSize: fontSize,
      height: _lineHeightFactor,
      forceStrutHeight: true,
    );
    // Measured monospace advance (digits are tabular in monospace
    // fonts); used for indent guides and content-width estimate.
    final TextPainter measure = TextPainter(
      text: TextSpan(text: '0000000000', style: codeStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    final double charWidth =
        measure.width > 0 ? measure.width / 10 : fontSize * 0.6;
    measure.dispose();

    return Container(
      color: background,
      child: Column(
        children: <Widget>[
          Expanded(
            // Tap anywhere (gutter, empty space below the code, the
            // code itself) focuses the editor and opens the keyboard.
            // A Listener is used, not a GestureDetector, so it never
            // enters the gesture arena against the TextField's own
            // tap/selection recognizers or the scroll views — that
            // competition is what made taps unreliable on Android.
            child: Listener(
              onPointerDown: (PointerDownEvent event) {
                if (widget.readOnly) return;
                if (!_focusNode.hasFocus) {
                  _focusNode.requestFocus();
                }
                // In wrap mode the text bottom is not simply
                // lines * lineHeight, so only do the VS Code
                // "tap below code -> cursor to end" trick unwrapped.
                if (settings.wordWrap) return;
                final double textBottom =
                    _padding + lineCount * lineHeight;
                final bool unscrolled = !_editorScroll.hasClients ||
                    _editorScroll.offset == 0;
                if (unscrolled &&
                    event.localPosition.dy > textBottom + 8) {
                  // Tapped the empty area below the code: cursor to
                  // the end, like VS Code.
                  widget.controller.selection = TextSelection.collapsed(
                    offset: widget.controller.text.length,
                  );
                }
              },
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final double height = constraints.maxHeight.isFinite
                      ? constraints.maxHeight
                      : 300;
                  final double totalWidth = constraints.maxWidth.isFinite
                      ? constraints.maxWidth
                      : 400;
                  // Gutter width grows with the number of digits.
                  final int digits = lineCount.toString().length;
                  final double gutterWidth = settings.showLineNumbers
                      ? (digits < 2 ? 2 : digits) * charWidth + 20
                      : 0;
                  final double editorAreaWidth = totalWidth -
                      gutterWidth -
                      (settings.showLineNumbers ? 1 : 0);

                  // Per-logical-line heights: uniform unwrapped,
                  // measured when wrapped so gutter numbers and the
                  // current-line band stay aligned with the text.
                  final List<double> lineHeights = settings.wordWrap
                      ? <double>[
                          for (final String line in lines)
                            _wrappedLineHeight(
                              line,
                              codeStyle,
                              strut,
                              editorAreaWidth - _padding * 2,
                              lineHeight,
                            ),
                        ]
                      : List<double>.filled(lineCount, lineHeight);

                  final Widget textField = TextField(
                    controller: widget.controller,
                    focusNode: _focusNode,
                    scrollController: _editorScroll,
                    readOnly: widget.readOnly,
                    maxLines: null,
                    expands: true,
                    textAlignVertical: TextAlignVertical.top,
                    keyboardType: TextInputType.multiline,
                    // NOT TextInputAction.newline (v1.3.2): that maps
                    // to Android IME_ACTION_NONE, and Flutter's
                    // EditableText.performAction(newline) is a NO-OP
                    // for multiline fields ("the newline is already
                    // inserted"). Keyboards that send only the
                    // editor action without committing '\n' (Smith's
                    // Myanmar keyboard) therefore did nothing.
                    // unspecified -> IME_ACTION_UNSPECIFIED ->
                    // performAction finalizes WITHOUT unfocusing or
                    // restarting the IME connection, so
                    // onSubmitted below reliably inserts the
                    // newline; keyboards that commit '\n' are
                    // deduped via _lastNewlineAt.
                    textInputAction: TextInputAction.unspecified,
                    onSubmitted: (_) => _onImeActionEnter(),
                    onEditingComplete: _onImeActionEnter,
                    autocorrect: false,
                    enableSuggestions: false,
                    smartDashesType: SmartDashesType.disabled,
                    smartQuotesType: SmartQuotesType.disabled,
                    style: codeStyle,
                    strutStyle: strut,
                    cursorColor: plain,
                    enableInteractiveSelection: true,
                    scrollPadding:
                        const EdgeInsets.only(bottom: 96, top: 24),
                    onTap: () {
                      if (!widget.readOnly && !_focusNode.hasFocus) {
                        _focusNode.requestFocus();
                      }
                    },
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      // The overlay (current-line band, indent
                      // guides) paints behind the field, so the
                      // field itself must not paint a fill.
                      filled: false,
                      contentPadding: EdgeInsets.all(_padding),
                    ),
                  );

                  // Overlay behind the text: current-line band +
                  // indent guides. It repaints from the scroll
                  // controllers and text controller directly, so
                  // scrolling/cursor moves need no widget rebuild.
                  final Widget editorStack = Stack(
                    children: <Widget>[
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _EditorOverlayPainter(
                            controller: widget.controller,
                            palette: palette,
                            settings: settings,
                            codeStyle: codeStyle,
                            strutStyle: strut,
                            lineHeight: lineHeight,
                            charWidth: charWidth,
                            padding: _padding,
                            editorWidth: editorAreaWidth,
                            verticalScroll: _editorScroll,
                          ),
                        ),
                      ),
                      textField,
                    ],
                  );

                  final Widget editorArea = settings.wordWrap
                      ? SizedBox(
                          width: editorAreaWidth,
                          height: height,
                          child: editorStack,
                        )
                      : SingleChildScrollView(
                          controller: _hScroll,
                          scrollDirection: Axis.horizontal,
                          child: SizedBox(
                            width: _estimatedContentWidth(
                              editorAreaWidth,
                              charWidth,
                            ),
                            height: height,
                            child: editorStack,
                          ),
                        );

                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      if (settings.showLineNumbers) ...<Widget>[
                        Container(
                          width: gutterWidth,
                          color: gutterBackground,
                          child: SingleChildScrollView(
                            controller: _gutterScroll,
                            physics:
                                const NeverScrollableScrollPhysics(),
                            child: Padding(
                              padding: const EdgeInsets.only(
                                top: _padding,
                                bottom: _padding,
                                right: 8,
                              ),
                              child: Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.end,
                                children: <Widget>[
                                  for (int n = 1; n <= lineCount; n++)
                                    SizedBox(
                                      height: lineHeights[n - 1],
                                      child: Text(
                                        '$n',
                                        textAlign: TextAlign.right,
                                        style: TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: fontSize * 0.85,
                                          height: _lineHeightFactor,
                                          fontWeight:
                                              (n - 1) == _currentLine
                                                  ? FontWeight.bold
                                                  : FontWeight.normal,
                                          color: (n - 1) == _currentLine
                                              ? plain
                                              : gutterText,
                                        ),
                                        strutStyle: strut,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Container(width: 1, color: divider),
                      ],
                      Expanded(child: editorArea),
                    ],
                  );
                },
              ),
            ),
          ),
          if (_suggestions.isNotEmpty && _focusNode.hasFocus)
            _buildSuggestionBar(theme, palette),
        ],
      ),
    );
  }

  /// VS Code-style suggestion chips above the symbol row/keyboard.
  Widget _buildSuggestionBar(ThemeData theme, EditorPalette palette) {
    return Container(
      height: 48,
      decoration: BoxDecoration(
        color: Color(palette.gutterBg),
        border: Border(top: BorderSide(color: Color(palette.divider))),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        children: <Widget>[
          for (final CompletionItem item in _suggestions)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Material(
                color: theme.colorScheme.secondaryContainer,
                borderRadius: BorderRadius.circular(8),
                child: InkWell(
                  // Keep focus/keyboard on the editor.
                  canRequestFocus: false,
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _applySuggestion(item),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 36),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          item.label,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: theme.colorScheme.onSecondaryContainer,
                          ),
                        ),
                        if (item.detail.isNotEmpty) ...<Widget>[
                          const SizedBox(width: 6),
                          Text(
                            item.detail,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              color: theme.colorScheme.onSecondaryContainer
                                  .withValues(alpha: 0.7),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Paints the current-line band and indent guides behind the text.
///
/// Geometry: the field's content starts at ([padding], [padding])
/// in content coordinates; the visible position subtracts the
/// field's internal vertical scroll offset (horizontally the
/// overlay scrolls with the content, so no compensation). Line tops
/// are `line * lineHeight` unwrapped; wrapped lines are measured
/// with [TextPainter] in the same style/strut as the field. The
/// painter repaints from the scroll/text controllers as listenables
/// and reads text/selection fresh in [paint], so it stays correct
/// between widget rebuilds.
class _EditorOverlayPainter extends CustomPainter {
  final CodeEditingController controller;
  final EditorPalette palette;
  final EditorSettings settings;
  final TextStyle codeStyle;
  final StrutStyle strutStyle;
  final double lineHeight;
  final double charWidth;
  final double padding;
  final double editorWidth;
  final ScrollController verticalScroll;

  _EditorOverlayPainter({
    required this.controller,
    required this.palette,
    required this.settings,
    required this.codeStyle,
    required this.strutStyle,
    required this.lineHeight,
    required this.charWidth,
    required this.padding,
    required this.editorWidth,
    required this.verticalScroll,
  }) : super(
          repaint: Listenable.merge(<Listenable?>[
            controller,
            verticalScroll,
          ]),
        );

  @override
  void paint(Canvas canvas, Size size) {
    final String text = controller.text;
    final List<String> lines = text.split('\n');
    final double vOffset =
        verticalScroll.hasClients ? verticalScroll.offset : 0;
    // No horizontal offset subtraction: unwrapped, this overlay
    // sits inside the horizontal scroll view's content, so it
    // already moves with the text. Only the field's internal
    // vertical scroll needs compensating.

    final TextSelection selection = controller.selection;
    final int currentLine = selection.isValid
        ? _CodeEditorState._lineOfOffset(text, selection.start)
        : 0;

    final Paint bandPaint = Paint()..color = Color(palette.currentLine);
    final Paint guidePaint = Paint()
      ..color = Color(palette.indentGuide)
      ..strokeWidth = 1;
    final int tabSize = settings.tabSize < 1 ? 1 : settings.tabSize;

    double top = padding;
    for (int i = 0; i < lines.length; i++) {
      final double height = settings.wordWrap
          ? _CodeEditorState._wrappedLineHeight(
              lines[i],
              codeStyle,
              strutStyle,
              editorWidth - padding * 2,
              lineHeight,
            )
          : lineHeight;
      final double visibleTop = top - vOffset;
      if (visibleTop > size.height) break;
      if (visibleTop + height >= 0) {
        if (i == currentLine) {
          canvas.drawRect(
            Rect.fromLTWH(0, visibleTop, size.width, height),
            bandPaint,
          );
        }
        // Indent guides at each tab stop inside this line's own
        // leading indent. Blank lines draw none (documented).
        final String line = lines[i];
        int indent = 0;
        for (int c = 0; c < line.length; c++) {
          if (line[c] == ' ') {
            indent++;
          } else if (line[c] == '\t') {
            indent += tabSize - (indent % tabSize);
          } else {
            break;
          }
        }
        final bool blank = indent >= line.length;
        if (!blank) {
          for (int col = tabSize; col <= indent; col += tabSize) {
            final double x = padding + col * charWidth;
            if (x < 0 || x > size.width) continue;
            canvas.drawLine(
              Offset(x, visibleTop),
              Offset(x, visibleTop + height),
              guidePaint,
            );
          }
        }
      }
      top += height;
    }
  }

  @override
  bool shouldRepaint(_EditorOverlayPainter oldDelegate) {
    return oldDelegate.controller != controller ||
        oldDelegate.palette != palette ||
        oldDelegate.settings != settings ||
        oldDelegate.codeStyle != codeStyle ||
        oldDelegate.lineHeight != lineHeight ||
        oldDelegate.charWidth != charWidth ||
        oldDelegate.editorWidth != editorWidth ||
        oldDelegate.verticalScroll != verticalScroll;
  }
}
