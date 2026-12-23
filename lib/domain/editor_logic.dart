import 'package:flutter/services.dart';

/// Pure text-editing helpers for the code editor.
///
/// Every function takes a [TextEditingValue] and returns a new one;
/// none of them touch widgets, so they are unit-testable and are shared
/// by the symbol row, the editor's auto-pair/auto-indent handling and
/// (later) keyboard shortcuts.
///
/// Selection conventions: an invalid selection (offset -1, e.g. before
/// the field is first focused) is treated as a cursor at the end of
/// the text. Returned selections are always valid and collapsed or
/// covering exactly the edited region, as documented per function.

const Map<String, String> _pairs = <String, String>{
  '(': ')',
  '[': ']',
  '{': '}',
  '"': '"',
  "'": "'",
};

TextSelection _safeSelection(TextEditingValue v) {
  if (v.selection.isValid) return v.selection;
  return TextSelection.collapsed(offset: v.text.length);
}

TextEditingValue _value(String text, TextSelection selection) {
  return TextEditingValue(
    text: text,
    selection: selection,
    composing: TextRange.empty,
  );
}

/// Inserts [symbol] into [v].
///
/// * Pair symbols `( [ { " '` insert the matching pair with the cursor
///   in the middle: `(` becomes `()` with the cursor between them.
/// * If text is selected, a pair symbol wraps the selection:
///   selecting `x` and inserting `(` gives `(x)` with `x` still
///   selected.
/// * Any other symbol replaces the selection (or inserts at the
///   cursor) and leaves the cursor right after it.
TextEditingValue insertSymbol(TextEditingValue v, String symbol) {
  final TextSelection sel = _safeSelection(v);
  final String text = v.text;
  final String? closing = _pairs[symbol];

  if (closing != null) {
    if (sel.isCollapsed) {
      final String newText =
          text.substring(0, sel.start) + symbol + closing +
              text.substring(sel.start);
      return _value(
        newText,
        TextSelection.collapsed(offset: sel.start + symbol.length),
      );
    }
    final String selected = text.substring(sel.start, sel.end);
    final String newText = text.substring(0, sel.start) +
        symbol +
        selected +
        closing +
        text.substring(sel.end);
    return _value(
      newText,
      TextSelection(
        baseOffset: sel.start + symbol.length,
        extentOffset: sel.start + symbol.length + selected.length,
      ),
    );
  }

  final String newText = text.replaceRange(sel.start, sel.end, symbol);
  return _value(
    newText,
    TextSelection.collapsed(offset: sel.start + symbol.length),
  );
}

/// Indents by 4 spaces.
///
/// * With a selection: inserts 4 spaces at the start of every line the
///   selection touches (a selection ending exactly at a line start
///   does not indent that last line). The selection grows to cover the
///   same text.
/// * With a bare cursor: inserts 4 spaces at the cursor (Tab key
///   behaviour) and moves the cursor after them.
TextEditingValue indentSelection(TextEditingValue v) {
  final TextSelection sel = _safeSelection(v);
  final String text = v.text;

  if (sel.isCollapsed) {
    final String newText =
        text.substring(0, sel.start) + '    ' + text.substring(sel.start);
    return _value(
      newText,
      TextSelection.collapsed(offset: sel.start + 4),
    );
  }

  final int firstLineStart = _lineStart(text, sel.start);
  int lastTouched = sel.end;
  // Selection ending at column 0 does not touch that line.
  if (lastTouched > sel.start && text[lastTouched - 1] == '\n') {
    lastTouched--;
  }
  final List<int> lineStarts = <int>[firstLineStart];
  for (int i = firstLineStart; i < lastTouched; i++) {
    if (text[i] == '\n') lineStarts.add(i + 1);
  }

  String newText = text;
  // Insert from the end so earlier offsets stay valid.
  for (final int at in lineStarts.reversed) {
    newText = newText.substring(0, at) + '    ' + newText.substring(at);
  }
  return _value(
    newText,
    TextSelection(
      baseOffset: sel.start + 4,
      extentOffset: sel.end + 4 * lineStarts.length,
    ),
  );
}

/// Removes up to 4 leading spaces from every line the selection
/// touches (or the cursor's line when there is no selection). A
/// leading tab counts as one indent level and is removed whole.
/// The selection is shifted/clamped to stay over the same text.
TextEditingValue dedentSelection(TextEditingValue v) {
  final TextSelection sel = _safeSelection(v);
  final String text = v.text;

  final int firstLineStart = _lineStart(text, sel.start);
  int lastTouched = sel.isCollapsed ? sel.start : sel.end;
  if (!sel.isCollapsed &&
      lastTouched > sel.start &&
      text[lastTouched - 1] == '\n') {
    lastTouched--;
  }
  final List<int> lineStarts = <int>[firstLineStart];
  for (int i = firstLineStart; i < lastTouched; i++) {
    if (text[i] == '\n') lineStarts.add(i + 1);
  }

  // How many characters will be removed at each line start.
  final Map<int, int> removals = <int, int>{};
  for (final int at in lineStarts) {
    int remove = 0;
    if (at < text.length && text[at] == '\t') {
      remove = 1;
    } else {
      while (remove < 4 &&
          at + remove < text.length &&
          text[at + remove] == ' ') {
        remove++;
      }
    }
    if (remove > 0) removals[at] = remove;
  }
  if (removals.isEmpty) {
    return _value(text, sel);
  }

  String newText = text;
  final List<int> sorted = removals.keys.toList()..sort();
  for (final int at in sorted.reversed) {
    newText = newText.substring(0, at) +
        newText.substring(at + removals[at]!);
  }

  int shiftBefore(int offset) {
    int shift = 0;
    for (final MapEntry<int, int> e in removals.entries) {
      if (e.key < offset) {
        // Removal entirely before the offset shifts it fully; a
        // removal straddling the offset shifts it to the line start.
        final int removedBefore =
            (offset - e.key) < e.value ? (offset - e.key) : e.value;
        shift += removedBefore;
      }
    }
    return shift;
  }

  final int newStart = sel.start - shiftBefore(sel.start);
  final int newEnd = sel.end - shiftBefore(sel.end);
  return _value(
    newText,
    TextSelection(baseOffset: newStart, extentOffset: newEnd),
  );
}

/// Inserts a newline at the cursor (replacing any selection) with
/// auto-indent:
///
/// * the new line copies the indentation of the line the cursor is on;
/// * if that line (up to the cursor, trailing spaces ignored) ends
///   with `:`, `{`, `[` or `(`, one extra indent level (4 spaces) is
///   added — this covers Python blocks and JS/SQL/HTML braces;
/// * if the cursor sits between a matching pair such as `{|}`, the
///   closing bracket is pushed onto its own line at the original
///   indent and the cursor lands on the middle line.
///
/// Dedenting after `return`/`pass`/closing keywords is intentionally
/// not done in V1.
TextEditingValue handleNewline(TextEditingValue v) {
  final TextSelection sel = _safeSelection(v);
  final String text = v.text;

  final int lineStart = _lineStart(text, sel.start);
  int indentEnd = lineStart;
  while (indentEnd < text.length &&
      (text[indentEnd] == ' ' || text[indentEnd] == '\t')) {
    indentEnd++;
  }
  // Indent is the line's leading whitespace, but never past the cursor.
  final int indentLimit = indentEnd < sel.start ? indentEnd : sel.start;
  final String indent = text.substring(lineStart, indentLimit);

  final String beforeCursor = text.substring(lineStart, sel.start);
  final String trimmed = beforeCursor.trimRight();
  final bool opensBlock = trimmed.endsWith(':') ||
      trimmed.endsWith('{') ||
      trimmed.endsWith('[') ||
      trimmed.endsWith('(');
  final String newIndent = opensBlock ? '$indent    ' : indent;

  // Cursor between a pair, e.g. {|} or [|]: split onto three lines.
  final String? charBefore =
      sel.isCollapsed && sel.start > 0 ? text[sel.start - 1] : null;
  final String? charAfter =
      sel.isCollapsed && sel.start < text.length ? text[sel.start] : null;
  final bool betweenPair = charBefore != null &&
      charAfter != null &&
      _pairs[charBefore] == charAfter &&
      charBefore != '"' &&
      charBefore != "'";

  if (betweenPair) {
    final String insertion = '\n$newIndent\n$indent';
    final String newText =
        text.substring(0, sel.start) + insertion + text.substring(sel.start);
    return _value(
      newText,
      TextSelection.collapsed(
        offset: sel.start + 1 + newIndent.length,
      ),
    );
  }

  final String insertion = '\n$newIndent';
  final String newText = text.replaceRange(sel.start, sel.end, insertion);
  return _value(
    newText,
    TextSelection.collapsed(offset: sel.start + insertion.length),
  );
}

/// Number of lines in [text]. Empty text is 1 line; a trailing newline
/// starts a new (empty) line, matching editor gutter behaviour.
int lineCountOf(String text) {
  int count = 1;
  for (int i = 0; i < text.length; i++) {
    if (text[i] == '\n') count++;
  }
  return count;
}

int _lineStart(String text, int offset) {
  int i = offset > text.length ? text.length : offset;
  while (i > 0 && text[i - 1] != '\n') {
    i--;
  }
  return i;
}
