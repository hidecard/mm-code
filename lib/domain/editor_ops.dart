import '../models/models.dart';

/// Pure-Dart editor operations for Mm Code v1.1.0 (find/replace,
/// comment toggling, line duplicate/delete, go-to-line maths, code
/// folding ranges and bracket matching).
///
/// No Flutter imports: every function takes plain text plus offsets
/// and returns plain text plus offsets, so the widget layer only has
/// to translate to/from `TextEditingValue`. Offsets are Dart string
/// indices (UTF-16 code units), matching `TextSelection` offsets.
///
/// Conventions used throughout:
/// * Selections are normalised first: clamped to the text and swapped
///   if reversed, so callers may pass a raw selection in any state.
/// * A selection ending exactly at column 0 of a line does not touch
///   that last line (the usual editor rule for line operations).
/// * Line numbers in [lineColAt] / [offsetOfLine] are 1-based (what
///   a status bar / go-to-line box shows); [FoldRange] line numbers
///   are 0-based (what a gutter renderer iterates).

// ---------------------------------------------------------------------------
// Find / replace
// ---------------------------------------------------------------------------

/// One literal match of a search query: [start] inclusive, [end]
/// exclusive.
class FindMatch {
  final int start;
  final int end;

  const FindMatch(this.start, this.end);

  int get length => end - start;

  @override
  bool operator ==(Object other) =>
      other is FindMatch && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'FindMatch($start, $end)';
}

bool _isWordChar(String ch) {
  final int u = ch.codeUnitAt(0);
  return (u >= 0x41 && u <= 0x5A) || // A-Z
      (u >= 0x61 && u <= 0x7A) || // a-z
      (u >= 0x30 && u <= 0x39) || // 0-9
      ch == '_' ||
      u >= 0x80; // non-ASCII (e.g. Myanmar) counts as a word character
}

/// All non-overlapping literal matches of [query] in [text], in
/// order. The query is plain text, never a regular expression.
/// An empty query matches nothing.
///
/// Case-insensitive by default. With [wholeWord], a match must not
/// be immediately preceded or followed by a word character
/// (letter/digit/`_`/non-ASCII).
List<FindMatch> findAll(
  String text,
  String query, {
  bool caseSensitive = false,
  bool wholeWord = false,
}) {
  if (query.isEmpty || query.length > text.length) {
    return const <FindMatch>[];
  }
  final List<FindMatch> matches = <FindMatch>[];
  // Fast path: lower-casing preserves length for almost all text, so
  // offsets in the lowered copy are offsets in the original. When it
  // does not (a few Unicode characters expand), fall back to
  // comparing each candidate substring.
  final String haystack = caseSensitive ? text : text.toLowerCase();
  final String needle = caseSensitive ? query : query.toLowerCase();
  final bool fastPath = haystack.length == text.length &&
      needle.length == query.length;

  int from = 0;
  while (from + query.length <= text.length) {
    final int at;
    if (fastPath) {
      at = haystack.indexOf(needle, from);
      if (at < 0) break;
    } else {
      int found = -1;
      for (int i = from; i + query.length <= text.length; i++) {
        if (text.substring(i, i + query.length).toLowerCase() ==
            query.toLowerCase()) {
          found = i;
          break;
        }
      }
      if (found < 0) break;
      at = found;
    }
    final int end = at + query.length;
    if (wholeWord &&
        ((at > 0 && _isWordChar(text[at - 1])) ||
            (end < text.length && _isWordChar(text[end])))) {
      // Rejected candidate: advance one character so a later,
      // overlapping candidate is not missed.
      from = at + 1;
      continue;
    }
    matches.add(FindMatch(at, end));
    from = end; // non-overlapping
  }
  return matches;
}

/// Index of the next match strictly after [cursorOffset] (a match
/// starting exactly at the cursor counts as the *current* match, so
/// Find Next moves past it), wrapping to the first match.
/// Returns -1 when [matches] is empty.
int nextMatchIndex(List<FindMatch> matches, int cursorOffset) {
  if (matches.isEmpty) return -1;
  for (int i = 0; i < matches.length; i++) {
    if (matches[i].start > cursorOffset) return i;
  }
  return 0;
}

/// Index of the previous match strictly before [cursorOffset],
/// wrapping to the last match. Returns -1 when [matches] is empty.
int prevMatchIndex(List<FindMatch> matches, int cursorOffset) {
  if (matches.isEmpty) return -1;
  for (int i = matches.length - 1; i >= 0; i--) {
    if (matches[i].start < cursorOffset) return i;
  }
  return matches.length - 1;
}

/// Replaces the single match [m] with [replacement] (literal text;
/// `$` has no special meaning). The returned cursor sits right after
/// the inserted replacement. Out-of-range matches are clamped.
({String text, int cursor}) replaceOne(
    String text, FindMatch m, String replacement) {
  final int start = m.start.clamp(0, text.length);
  final int end = m.end.clamp(start, text.length);
  return (
    text: text.replaceRange(start, end, replacement),
    cursor: start + replacement.length,
  );
}

/// Replaces every match of [query] (same matching rules as
/// [findAll]) with the literal [replacement], returning the new text
/// and how many replacements were made.
({String text, int count}) replaceAllMatches(
  String text,
  String query,
  String replacement, {
  bool caseSensitive = false,
  bool wholeWord = false,
}) {
  final List<FindMatch> matches = findAll(
    text,
    query,
    caseSensitive: caseSensitive,
    wholeWord: wholeWord,
  );
  if (matches.isEmpty) return (text: text, count: 0);
  final StringBuffer out = StringBuffer();
  int pos = 0;
  for (final FindMatch m in matches) {
    out.write(text.substring(pos, m.start));
    out.write(replacement);
    pos = m.end;
  }
  out.write(text.substring(pos));
  return (text: out.toString(), count: matches.length);
}

// ---------------------------------------------------------------------------
// Line helpers
// ---------------------------------------------------------------------------

class _Line {
  /// Offset of the first character of the line.
  final int start;

  /// Offset just past the last character, excluding the `\n`
  /// (and excluding a `\r` before it, for CRLF text).
  final int end;

  const _Line(this.start, this.end);
}

List<_Line> _linesOf(String text) {
  final List<_Line> lines = <_Line>[];
  int start = 0;
  for (int i = 0; i < text.length; i++) {
    if (text[i] == '\n') {
      int end = i;
      if (end > start && text[end - 1] == '\r') end--;
      lines.add(_Line(start, end));
      start = i + 1;
    }
  }
  int end = text.length;
  if (end > start && text[end - 1] == '\r') end--;
  lines.add(_Line(start, end));
  return lines;
}

(int, int) _normaliseSelection(String text, int selStart, int selEnd) {
  int a = selStart.clamp(0, text.length);
  int b = selEnd.clamp(0, text.length);
  if (a > b) {
    final int tmp = a;
    a = b;
    b = tmp;
  }
  return (a, b);
}

int _lineIndexAt(List<_Line> lines, int offset) {
  int index = 0;
  for (int i = 0; i < lines.length; i++) {
    if (lines[i].start <= offset) {
      index = i;
    } else {
      break;
    }
  }
  return index;
}

/// (first, last) line indices touched by a normalised selection.
/// A selection ending at column 0 does not touch that last line.
(int, int) _touchedLines(List<_Line> lines, int selStart, int selEnd) {
  final int first = _lineIndexAt(lines, selStart);
  int last = _lineIndexAt(lines, selEnd);
  if (selEnd > selStart && last > first && selEnd == lines[last].start) {
    last--;
  }
  return (first, last);
}

/// 1-based (line, column) of [offset] (clamped to the text), for a
/// status bar. Column counts characters from the line start, so the
/// first character of a line is column 1.
({int line, int column}) lineColAt(String text, int offset) {
  final int at = offset.clamp(0, text.length);
  int line = 1;
  int lineStart = 0;
  for (int i = 0; i < at; i++) {
    if (text[i] == '\n') {
      line++;
      lineStart = i + 1;
    }
  }
  return (line: line, column: at - lineStart + 1);
}

/// Offset of the start of 1-based line [line1Based], clamped to the
/// first/last line of [text] (go-to-line beyond the end lands at the
/// start of the last line).
int offsetOfLine(String text, int line1Based) {
  if (line1Based <= 1) return 0;
  int line = 1;
  for (int i = 0; i < text.length; i++) {
    if (text[i] == '\n') {
      line++;
      if (line == line1Based) return i + 1;
    }
  }
  // Beyond the last line: start of the last line.
  final int lastNewline = text.lastIndexOf('\n');
  return lastNewline < 0 ? 0 : lastNewline + 1;
}

// ---------------------------------------------------------------------------
// Comment toggling
// ---------------------------------------------------------------------------

/// The comment marker that starts a comment in [language]:
/// `#` Python, `//` JavaScript, `--` SQL, `/*` CSS (closed by
/// `*/`), `<!--` HTML (closed by `-->`).
String commentPrefixFor(EditorLanguage language) {
  switch (language) {
    case EditorLanguage.python:
      return '#';
    case EditorLanguage.javascript:
    case EditorLanguage.webJavascript:
    case EditorLanguage.react:
    case EditorLanguage.vue:
      return '//';
    case EditorLanguage.sql:
      return '--';
    case EditorLanguage.css:
      return '/*';
    case EditorLanguage.html:
      return '<!--';
  }
}

/// Closing marker for block-comment languages, or null for
/// line-comment languages.
String? _commentSuffixFor(EditorLanguage language) {
  switch (language) {
    case EditorLanguage.css:
      return '*/';
    case EditorLanguage.html:
      return '-->';
    case EditorLanguage.python:
    case EditorLanguage.javascript:
    case EditorLanguage.webJavascript:
    case EditorLanguage.react:
    case EditorLanguage.vue:
    case EditorLanguage.sql:
      return null;
  }
}

class _Edit {
  final int pos;
  final int remove;
  final String insert;

  const _Edit(this.pos, this.remove, this.insert);
}

String _applyEdits(String text, List<_Edit> edits) {
  final List<_Edit> sorted = List<_Edit>.of(edits)
    ..sort((_Edit a, _Edit b) => b.pos.compareTo(a.pos));
  String out = text;
  for (final _Edit e in sorted) {
    out = out.replaceRange(e.pos, e.pos + e.remove, e.insert);
  }
  return out;
}

/// Maps an original offset through [edits] (original coordinates).
/// An offset exactly at an insertion point stays put; an offset
/// inside a removed span clamps to the start of that span. Together
/// these make toggling a comment twice restore the selection as
/// well as the text (except for a cursor parked inside the comment
/// marker itself).
int _mapOffset(int offset, List<_Edit> edits) {
  final List<_Edit> sorted = List<_Edit>.of(edits)
    ..sort((_Edit a, _Edit b) => a.pos.compareTo(b.pos));
  int delta = 0;
  for (final _Edit e in sorted) {
    if (e.remove == 0) {
      if (offset > e.pos) delta += e.insert.length;
    } else if (offset >= e.pos + e.remove) {
      delta -= e.remove;
    } else if (offset > e.pos) {
      return e.pos + delta;
    }
  }
  return offset + delta;
}

/// Toggles comments on every line touched by the selection.
///
/// * Python `#`, JavaScript `//`, SQL `--`: the marker plus one
///   space is inserted after each line's indentation
///   (`    # code`), or removed again.
/// * CSS `/* ... */` and HTML `<!-- ... -->`: each touched line is
///   wrapped individually (`/* code */`, `<!-- code -->`).
///
/// If every non-blank touched line is already commented, the
/// comments are removed; otherwise every non-blank line is
/// commented (already-commented lines gain a second layer, so a
/// mixed selection toggles back to exactly what it was). Blank lines
/// are skipped unless the whole selection is blank, in which case
/// they are commented too. Toggling twice restores the original
/// text (and, apart from a cursor inside a marker, the selection).
({String text, int selStart, int selEnd}) toggleComment(
  String text,
  int selStart,
  int selEnd,
  EditorLanguage language,
) {
  final (int start, int end) = _normaliseSelection(text, selStart, selEnd);
  final List<_Line> lines = _linesOf(text);
  final (int first, int last) = _touchedLines(lines, start, end);
  final String prefix = commentPrefixFor(language);
  final String? suffix = _commentSuffixFor(language);

  // Per touched line: where its content starts (after indentation)
  // and whether it is blank / already commented.
  final List<int> contentStarts = <int>[];
  final List<bool> blanks = <bool>[];
  final List<bool> commented = <bool>[];
  for (int i = first; i <= last; i++) {
    final _Line line = lines[i];
    int contentStart = line.start;
    while (contentStart < line.end &&
        (text[contentStart] == ' ' || text[contentStart] == '\t')) {
      contentStart++;
    }
    contentStarts.add(contentStart);
    final bool blank = contentStart >= line.end;
    blanks.add(blank);
    if (blank) {
      commented.add(false);
    } else if (suffix == null) {
      commented.add(text.startsWith(prefix, contentStart));
    } else {
      int contentEnd = line.end;
      while (contentEnd > contentStart &&
          (text[contentEnd - 1] == ' ' || text[contentEnd - 1] == '\t')) {
        contentEnd--;
      }
      commented.add(text.startsWith(prefix, contentStart) &&
          contentEnd - contentStart >= prefix.length + suffix.length &&
          text.substring(contentEnd - suffix.length, contentEnd) ==
              suffix);
    }
  }

  final bool anyNonBlank = blanks.any((bool b) => !b);
  final bool allCommented = anyNonBlank &&
      List<int>.generate(last - first + 1, (int i) => i)
          .every((int i) => blanks[i] || commented[i]);

  final List<_Edit> edits = <_Edit>[];
  for (int i = first; i <= last; i++) {
    final int idx = i - first;
    final _Line line = lines[i];
    final int contentStart = contentStarts[idx];
    if (blanks[idx] && anyNonBlank) continue; // skip blank lines
    if (allCommented) {
      // Remove the opener plus one following space, if present.
      int remove = prefix.length;
      if (contentStart + remove < line.end &&
          text[contentStart + remove] == ' ') {
        remove++;
      }
      edits.add(_Edit(contentStart, remove, ''));
      if (suffix != null) {
        int contentEnd = line.end;
        while (contentEnd > contentStart &&
            (text[contentEnd - 1] == ' ' ||
                text[contentEnd - 1] == '\t')) {
          contentEnd--;
        }
        int closerStart = contentEnd - suffix.length;
        int closerRemove = suffix.length;
        // Also remove one space before the closer, without reaching
        // back into the opener removal (e.g. `/* */`).
        if (closerStart - 1 >= contentStart + remove &&
            text[closerStart - 1] == ' ') {
          closerStart--;
          closerRemove++;
        }
        edits.add(_Edit(closerStart, closerRemove, ''));
      }
    } else if (suffix == null) {
      edits.add(_Edit(contentStart, 0, '$prefix '));
    } else if (contentStart >= line.end) {
      // Blank line (whole selection blank): one combined edit so the
      // two markers land in the right order at the same offset.
      edits.add(_Edit(contentStart, 0, '$prefix  $suffix'));
    } else {
      edits.add(_Edit(contentStart, 0, '$prefix '));
      edits.add(_Edit(line.end, 0, ' $suffix'));
    }
  }

  return (
    text: _applyEdits(text, edits),
    selStart: _mapOffset(start, edits),
    selEnd: _mapOffset(end, edits),
  );
}

// ---------------------------------------------------------------------------
// Duplicate / delete line
// ---------------------------------------------------------------------------

/// Duplicates the touched line(s) directly below themselves. The
/// selection moves onto the copy, keeping its shape.
({String text, int selStart, int selEnd}) duplicateLine(
    String text, int selStart, int selEnd) {
  final (int start, int end) = _normaliseSelection(text, selStart, selEnd);
  final List<_Line> lines = _linesOf(text);
  final (int first, int last) = _touchedLines(lines, start, end);
  final int blockStart = lines[first].start;
  final int blockEnd = lines[last].end;
  final String block = text.substring(blockStart, blockEnd);
  final String newText =
      '${text.substring(0, blockEnd)}\n$block${text.substring(blockEnd)}';
  final int shift = block.length + 1;
  return (text: newText, selStart: start + shift, selEnd: end + shift);
}

/// Deletes the touched line(s) including their newline. Deleting
/// the final line(s) removes the preceding newline instead, so no
/// stray blank line is left. The selection collapses to the same
/// column on the line that takes their place (clamped to that
/// line's end; deleting everything leaves an empty text, cursor 0).
({String text, int selStart, int selEnd}) deleteLine(
    String text, int selStart, int selEnd) {
  final (int start, int end) = _normaliseSelection(text, selStart, selEnd);
  final List<_Line> lines = _linesOf(text);
  final (int first, int last) = _touchedLines(lines, start, end);
  final int column = start - lines[first].start;

  if (first == 0 && last == lines.length - 1) {
    return (text: '', selStart: 0, selEnd: 0);
  }
  if (last == lines.length - 1) {
    // Final line(s): swallow the newline before them.
    final int removeFrom = lines[first].start - 1;
    final String newText = text.substring(0, removeFrom);
    return (
      text: newText,
      selStart: newText.length,
      selEnd: newText.length,
    );
  }
  final int removeFrom = lines[first].start;
  final int removeTo = lines[last + 1].start;
  final String newText =
      text.substring(0, removeFrom) + text.substring(removeTo);
  int lineEnd = newText.indexOf('\n', removeFrom);
  if (lineEnd < 0) lineEnd = newText.length;
  int cursor = removeFrom + column;
  if (cursor > lineEnd) cursor = lineEnd;
  return (text: newText, selStart: cursor, selEnd: cursor);
}

// ---------------------------------------------------------------------------
// Strings/comments masking (shared by folding + bracket matching)
// ---------------------------------------------------------------------------

/// Returns a copy of [text] the same length, with every character
/// inside a string or comment replaced by a space (newlines kept),
/// so bracket scans never see brackets inside strings/comments.
/// This is deliberately rough: JS regex literals, Python f-string
/// expressions and HTML text apostrophes can fool it.
///
/// With no [language], a generic mix is used (all comment forms,
/// with `#`/`--` only treated as comments when they look like one:
/// at a line start or after whitespace, followed by a space — so
/// CSS `#id` selectors and `--custom` properties survive). Pass the
/// language whenever it is known for exact rules.
String _maskStringsAndComments(String text, EditorLanguage? language) {
  final bool slashLine;
  final bool hashLine;
  final bool hashHeuristic;
  final bool dashLine;
  final bool dashHeuristic;
  final bool slashBlock;
  final bool htmlBlock;
  final bool tripleQuotes;
  final Set<String> quotes;
  final bool backslashEscapes;
  final bool doubledQuoteEscapes;

  switch (language) {
    case EditorLanguage.python:
      slashLine = false;
      hashLine = true;
      hashHeuristic = false;
      dashLine = false;
      dashHeuristic = false;
      slashBlock = false;
      htmlBlock = false;
      tripleQuotes = true;
      quotes = <String>{'"', "'"};
      backslashEscapes = true;
      doubledQuoteEscapes = false;
    case EditorLanguage.javascript:
    case EditorLanguage.webJavascript:
    case EditorLanguage.react:
    case EditorLanguage.vue:
      slashLine = true;
      hashLine = false;
      hashHeuristic = false;
      dashLine = false;
      dashHeuristic = false;
      slashBlock = true;
      htmlBlock = false;
      tripleQuotes = false;
      quotes = <String>{'"', "'", '`'};
      backslashEscapes = true;
      doubledQuoteEscapes = false;
    case EditorLanguage.css:
      slashLine = false;
      hashLine = false;
      hashHeuristic = false;
      dashLine = false;
      dashHeuristic = false;
      slashBlock = true;
      htmlBlock = false;
      tripleQuotes = false;
      quotes = <String>{'"', "'"};
      backslashEscapes = true;
      doubledQuoteEscapes = false;
    case EditorLanguage.html:
      slashLine = false;
      hashLine = false;
      hashHeuristic = false;
      dashLine = false;
      dashHeuristic = false;
      slashBlock = false;
      htmlBlock = true;
      tripleQuotes = false;
      quotes = <String>{'"', "'"};
      backslashEscapes = false;
      doubledQuoteEscapes = false;
    case EditorLanguage.sql:
      slashLine = false;
      hashLine = false;
      hashHeuristic = false;
      dashLine = true;
      dashHeuristic = false;
      slashBlock = true;
      htmlBlock = false;
      tripleQuotes = false;
      quotes = <String>{'"', "'"};
      backslashEscapes = false;
      doubledQuoteEscapes = true;
    case null:
      slashLine = true;
      hashLine = false;
      hashHeuristic = true;
      dashLine = false;
      dashHeuristic = true;
      slashBlock = true;
      htmlBlock = true;
      tripleQuotes = false;
      quotes = <String>{'"', "'", '`'};
      backslashEscapes = true;
      doubledQuoteEscapes = false;
  }

  bool atLineStartOrAfterSpace(int i) =>
      i == 0 || text[i - 1] == '\n' || text[i - 1] == ' ' ||
      text[i - 1] == '\t';

  final List<String> out = text.split('');
  void blank(int from, int toExclusive) {
    for (int i = from; i < toExclusive && i < text.length; i++) {
      if (out[i] != '\n') out[i] = ' ';
    }
  }

  int i = 0;
  while (i < text.length) {
    final String ch = text[i];
    final String next = i + 1 < text.length ? text[i + 1] : '';

    // Line comments.
    final bool lineComment = (slashLine && ch == '/' && next == '/') ||
        (hashLine && ch == '#') ||
        (hashHeuristic &&
            ch == '#' &&
            atLineStartOrAfterSpace(i) &&
            (next == ' ' || next == '\t' || next == '' || next == '\n')) ||
        (dashLine && ch == '-' && next == '-') ||
        (dashHeuristic &&
            ch == '-' &&
            next == '-' &&
            atLineStartOrAfterSpace(i) &&
            (i + 2 >= text.length ||
                text[i + 2] == ' ' ||
                text[i + 2] == '\t' ||
                text[i + 2] == '\n'));
    if (lineComment) {
      int j = i;
      while (j < text.length && text[j] != '\n') {
        j++;
      }
      blank(i, j);
      i = j;
      continue;
    }

    // Block comments.
    if (slashBlock && ch == '/' && next == '*') {
      final int close = text.indexOf('*/', i + 2);
      final int j = close < 0 ? text.length : close + 2;
      blank(i, j);
      i = j;
      continue;
    }
    if (htmlBlock && text.startsWith('<!--', i)) {
      final int close = text.indexOf('-->', i + 4);
      final int j = close < 0 ? text.length : close + 3;
      blank(i, j);
      i = j;
      continue;
    }

    // Python triple-quoted strings.
    if (tripleQuotes &&
        (text.startsWith("'''", i) || text.startsWith('"""', i))) {
      final String marker = text.substring(i, i + 3);
      final int close = text.indexOf(marker, i + 3);
      final int j = close < 0 ? text.length : close + 3;
      blank(i, j);
      i = j;
      continue;
    }

    // Ordinary strings. A newline ends a single-line string (the
    // quote was probably an apostrophe or unterminated); backtick
    // template literals may span lines.
    if (quotes.contains(ch)) {
      int j = i + 1;
      while (j < text.length) {
        final String c = text[j];
        if (backslashEscapes && c == '\\') {
          j += 2;
          continue;
        }
        if (c == ch) {
          if (doubledQuoteEscapes &&
              j + 1 < text.length &&
              text[j + 1] == ch) {
            j += 2;
            continue;
          }
          j++;
          break;
        }
        if (c == '\n' && ch != '`') break;
        j++;
      }
      if (j > text.length) j = text.length;
      blank(i, j);
      i = j;
      continue;
    }

    i++;
  }
  return out.join();
}

// ---------------------------------------------------------------------------
// Bracket matching
// ---------------------------------------------------------------------------

const Map<String, String> _openToClose = <String, String>{
  '(': ')',
  '[': ']',
  '{': '}',
};
const Map<String, String> _closeToOpen = <String, String>{
  ')': '(',
  ']': '[',
  '}': '{',
};

/// Offset of the bracket matching the one at [offset], or — when
/// there is no bracket at [offset] — the one just before it (so a
/// cursor parked right after a bracket still matches). Only
/// `() [] {}` count; brackets inside strings/comments are ignored
/// (roughly — see the masking notes). Returns null when there is no
/// bracket at/before the cursor, it sits inside a string/comment,
/// or it has no (properly nested) partner.
///
/// Pass [language] when known so comment/string rules are exact for
/// that language; without it a generic heuristic mix is used.
int? matchingBracket(String text, int offset, {EditorLanguage? language}) {
  if (text.isEmpty) return null;
  final int at = offset.clamp(0, text.length);
  int pos = -1;
  if (at < text.length &&
      (_openToClose.containsKey(text[at]) ||
          _closeToOpen.containsKey(text[at]))) {
    pos = at;
  } else if (at > 0 &&
      (_openToClose.containsKey(text[at - 1]) ||
          _closeToOpen.containsKey(text[at - 1]))) {
    pos = at - 1;
  }
  if (pos < 0) return null;

  final String masked = _maskStringsAndComments(text, language);
  if (masked[pos] != text[pos]) return null; // inside string/comment

  if (_openToClose.containsKey(text[pos])) {
    final List<String> stack = <String>[_openToClose[text[pos]]!];
    for (int i = pos + 1; i < text.length; i++) {
      final String ch = masked[i];
      final String? closer = _openToClose[ch];
      if (closer != null) {
        stack.add(closer);
      } else if (_closeToOpen.containsKey(ch)) {
        if (ch != stack.last) return null; // mismatched nesting
        stack.removeLast();
        if (stack.isEmpty) return i;
      }
    }
    return null;
  }

  final List<String> stack = <String>[_closeToOpen[text[pos]]!];
  for (int i = pos - 1; i >= 0; i--) {
    final String ch = masked[i];
    final String? opener = _closeToOpen[ch];
    if (opener != null) {
      stack.add(opener);
    } else if (_openToClose.containsKey(ch)) {
      if (ch != stack.last) return null;
      stack.removeLast();
      if (stack.isEmpty) return i;
    }
  }
  return null;
}

// ---------------------------------------------------------------------------
// Code folding
// ---------------------------------------------------------------------------

/// A foldable region: 0-based [startLine] (the line that stays
/// visible, with the fold arrow) through 0-based [endLine]
/// inclusive. Only regions spanning more than one line are reported.
class FoldRange {
  final int startLine;
  final int endLine;

  const FoldRange(this.startLine, this.endLine);

  @override
  bool operator ==(Object other) =>
      other is FoldRange &&
      other.startLine == startLine &&
      other.endLine == endLine;

  @override
  int get hashCode => Object.hash(startLine, endLine);

  @override
  String toString() => 'FoldRange($startLine, $endLine)';
}

int _indentWidth(String line) {
  int width = 0;
  for (int i = 0; i < line.length; i++) {
    if (line[i] == ' ') {
      width++;
    } else if (line[i] == '\t') {
      width += 4;
    } else {
      break;
    }
  }
  return width;
}

final RegExp _pythonBlockOpener = RegExp(
    r'^(async\s+)?(def|class|if|elif|else|for|while|try|except|finally|with|match|case)\b');

List<FoldRange> _pythonIndentFolds(List<String> lines) {
  final List<FoldRange> ranges = <FoldRange>[];
  for (int i = 0; i < lines.length; i++) {
    String trimmed = lines[i].trim();
    // A trailing comment must not hide the colon: `if x:  # note`.
    final int commentAt = trimmed.indexOf(' #');
    if (commentAt >= 0) trimmed = trimmed.substring(0, commentAt).trimRight();
    if (!trimmed.endsWith(':') || !_pythonBlockOpener.hasMatch(trimmed)) {
      continue;
    }
    final int indent = _indentWidth(lines[i]);
    int end = i;
    for (int j = i + 1; j < lines.length; j++) {
      if (lines[j].trim().isEmpty) continue; // blank: may be inside
      if (_indentWidth(lines[j]) > indent) {
        end = j;
      } else {
        break;
      }
    }
    if (end > i) ranges.add(FoldRange(i, end));
  }
  return ranges;
}

const Set<String> _voidHtmlTags = <String>{
  'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link',
  'meta', 'param', 'source', 'track', 'wbr',
};

List<FoldRange> _htmlTagFolds(String masked, List<_Line> lines) {
  final List<FoldRange> ranges = <FoldRange>[];
  final List<(String, int)> stack = <(String, int)>[]; // (tag, line)
  final RegExp tagPattern =
      RegExp(r'<(/?)([A-Za-z][A-Za-z0-9-]*)[^>]*?(/?)>');
  for (final RegExpMatch m in tagPattern.allMatches(masked)) {
    final bool closing = m.group(1) == '/';
    final String tag = m.group(2)!.toLowerCase();
    final bool selfClosing = m.group(3) == '/';
    final int line = _lineIndexAt(lines, m.start);
    if (!closing) {
      if (!selfClosing && !_voidHtmlTags.contains(tag)) {
        stack.add((tag, line));
      }
      continue;
    }
    // Find the matching opener, discarding any unclosed inner tags.
    for (int i = stack.length - 1; i >= 0; i--) {
      if (stack[i].$1 == tag) {
        final int startLine = stack[i].$2;
        stack.removeRange(i, stack.length);
        if (line > startLine) ranges.add(FoldRange(startLine, line));
        break;
      }
    }
  }
  return ranges;
}

/// Foldable regions in [text] for [language], sorted by start line,
/// at most one per start line (the outermost when several blocks
/// open on the same line, e.g. `function f() { if (x) {`).
///
/// * Bracket blocks `{ }`, `[ ]`, `( )` spanning multiple lines, in
///   every language (JS/CSS blocks, Python dicts/lists, SQL
///   `CREATE TABLE (...)`, …), ignoring brackets in strings and
///   comments.
/// * Python additionally folds indentation blocks opened by
///   `def`/`class`/`if`/`elif`/`else`/`for`/`while`/`try`/`except`/
///   `finally`/`with`/`match`/`case` (incl. `async def`/`for`/
///   `with`); trailing blank lines are not part of the fold.
/// * HTML additionally folds paired tags (`<div> … </div>`); void
///   and self-closing tags never fold.
/// * SQL `BEGIN … END` is not folded (brackets still are).
List<FoldRange> foldRangesFor(String text, EditorLanguage language) {
  final List<_Line> lines = _linesOf(text);
  final String masked = _maskStringsAndComments(text, language);
  final List<FoldRange> ranges = <FoldRange>[];

  // Bracket blocks.
  final List<(String, int)> stack = <(String, int)>[]; // (closer, line)
  int line = 0;
  for (int i = 0; i < masked.length; i++) {
    final String ch = masked[i];
    if (ch == '\n') {
      line++;
      continue;
    }
    final String? closer = _openToClose[ch];
    if (closer != null) {
      stack.add((closer, line));
    } else if (_closeToOpen.containsKey(ch) &&
        stack.isNotEmpty &&
        stack.last.$1 == ch) {
      final int startLine = stack.removeLast().$2;
      if (line > startLine) ranges.add(FoldRange(startLine, line));
    }
    // A mismatched closer is ignored so one typo cannot lose every
    // later fold.
  }

  if (language == EditorLanguage.python) {
    ranges.addAll(_pythonIndentFolds(text.split('\n')));
  }
  if (language == EditorLanguage.html) {
    ranges.addAll(_htmlTagFolds(masked, lines));
  }

  // Sort by start line, outermost (largest end) first, then keep one
  // range per start line.
  ranges.sort((FoldRange a, FoldRange b) {
    final int byStart = a.startLine.compareTo(b.startLine);
    return byStart != 0 ? byStart : b.endLine.compareTo(a.endLine);
  });
  final List<FoldRange> out = <FoldRange>[];
  for (final FoldRange r in ranges) {
    if (out.isEmpty || out.last.startLine != r.startLine) out.add(r);
  }
  return out;
}
