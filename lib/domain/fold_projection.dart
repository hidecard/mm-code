/// Code-folding display projection (v1.4.0, Smith: VS Code-like).
///
/// The editor's host controller always holds the FULL file text
/// (save/run/status read it directly). When regions are folded the
/// visible [TextField] edits a *projection*: the full text minus
/// the hidden lines of each folded region. This file is the pure
/// mapping between the two coordinate systems plus edit transfer:
///
/// * [FoldProjection.applyDisplayEdit] — user typed in the folded
///   view; returns the new full text. The edit is located by
///   common prefix/suffix diff, then mapped through the segments,
///   so hidden text is preserved byte-for-byte unless the edit
///   itself spans a hidden region (e.g. select-all + delete),
///   in which case the hidden text inside the span is removed too
///   — exactly what VS Code does.
/// * [FoldProjection.applyFullEdit] — an external edit landed on
///   the full text (symbol row, comment toggle, find/replace,
///   undo). Returns the new projection keeping folds whose hidden
///   lines the edit does not touch (fold start lines shift with
///   line-count changes above them), or null when the edit
///   intersects hidden lines — the caller then unfolds everything
///   rather than guessing.
///
/// Only outermost folded regions hide lines: a folded region
/// inside another folded region is redundant, and a fold whose
/// start line is itself hidden cannot be toggled from the gutter.
library;

import '../models/models.dart';
import 'editor_ops.dart';

/// One text edit located by diff: replace
/// `oldText[start:end]` with [inserted].
class TextEdit {
  final int start;
  final int end;
  final String inserted;
  const TextEdit(this.start, this.end, this.inserted);

  int get delta => inserted.length - (end - start);
}

/// Common prefix/suffix diff between [oldText] and [newText].
/// Returns null when identical. The suffix never overlaps the
/// prefix, so a pure insertion has start == end.
TextEdit? diffEdit(String oldText, String newText) {
  if (oldText == newText) return null;
  var prefix = 0;
  final maxPrefix =
      oldText.length < newText.length ? oldText.length : newText.length;
  while (prefix < maxPrefix && oldText[prefix] == newText[prefix]) {
    prefix++;
  }
  var suffix = 0;
  while (suffix < oldText.length - prefix &&
      suffix < newText.length - prefix &&
      oldText[oldText.length - 1 - suffix] ==
          newText[newText.length - 1 - suffix]) {
    suffix++;
  }
  return TextEdit(
    prefix,
    oldText.length - suffix,
    newText.substring(prefix, newText.length - suffix),
  );
}

int _countNewlines(String s, int start, int end) {
  var n = 0;
  for (var i = start; i < end && i < s.length; i++) {
    if (s[i] == '\n') n++;
  }
  return n;
}

/// Folded view of [fullText] for [language] with the regions
/// starting at [foldedStarts] (0-based full-text lines) collapsed.
class FoldProjection {
  FoldProjection._(
    this.fullText,
    this.language,
    this.foldedStarts,
    this.activeRanges,
    this.displayText,
    this.displayToFullLine,
    this._fullLineStarts,
    this._displayLineStarts,
  );

  final String fullText;
  final EditorLanguage language;

  /// Folded region start lines (full-text coordinates) that are
  /// actually in effect (outermost only, still foldable).
  final Set<int> foldedStarts;

  /// The ranges being hidden, sorted by start line.
  final List<FoldRange> activeRanges;

  /// Text shown in the editor: full text minus hidden lines.
  final String displayText;

  /// displayToFullLine[i] = full-text line shown at display line i.
  final List<int> displayToFullLine;

  final List<int> _fullLineStarts;
  final List<int> _displayLineStarts;

  bool get hasFolds => activeRanges.isNotEmpty;

  /// Last hidden line of [r]: the end line stays visible when it
  /// is a closing brace/bracket or HTML closing tag (VS Code
  /// shows the `}`), while a Python indent block's last body
  /// line is hidden.
  int _hiddenEnd(FoldRange r) {
    final lines = fullText.split('\n');
    if (r.endLine < lines.length) {
      final endTrimmed = lines[r.endLine].trimLeft();
      if (endTrimmed.startsWith('}') ||
          endTrimmed.startsWith(']') ||
          endTrimmed.startsWith(')') ||
          endTrimmed.startsWith('</')) {
        return r.endLine - 1;
      }
    }
    return r.endLine;
  }

  /// Full-text lines hidden by folds.
  Set<int> get hiddenLines => {
        for (final r in activeRanges)
          for (var l = r.startLine + 1; l <= _hiddenEnd(r); l++) l,
      };

  bool isHiddenLine(int fullLine) => activeRanges
      .any((r) => fullLine > r.startLine && fullLine <= _hiddenEnd(r));

  /// The active range starting at [fullLine], if any.
  FoldRange? rangeAt(int fullLine) {
    for (final r in activeRanges) {
      if (r.startLine == fullLine) return r;
    }
    return null;
  }

  static List<int> _lineStarts(String text) {
    final starts = <int>[0];
    for (var i = 0; i < text.length; i++) {
      if (text[i] == '\n') starts.add(i + 1);
    }
    return starts;
  }

  /// Build the projection. [foldedStarts] entries that are no
  /// longer foldable, or nested inside another folded region, are
  /// dropped from [FoldProjection.foldedStarts].
  factory FoldProjection.build(
    String fullText,
    EditorLanguage language,
    Set<int> foldedStarts,
  ) {
    final allRanges = foldRangesFor(fullText, language);
    final byStart = {for (final r in allRanges) r.startLine: r};
    final wanted = foldedStarts.where(byStart.containsKey).toList()
      ..sort();
    final active = <FoldRange>[];
    for (final start in wanted) {
      final range = byStart[start]!;
      // Skip regions nested inside an already-active fold.
      if (active.any(
          (r) => start > r.startLine && start <= r.endLine)) {
        continue;
      }
      active.add(range);
    }
    final fullLinesAll = fullText.split('\n');
    bool endLineVisible(FoldRange r) {
      if (r.endLine >= fullLinesAll.length) return false;
      final t = fullLinesAll[r.endLine].trimLeft();
      return t.startsWith('}') ||
          t.startsWith(']') ||
          t.startsWith(')') ||
          t.startsWith('</');
    }

    final hidden = <int>{
      for (final r in active)
        for (var l = r.startLine + 1;
            l <= (endLineVisible(r) ? r.endLine - 1 : r.endLine);
            l++)
          l,
    };
    final fullLines = fullText.split('\n');
    final displayLines = <String>[];
    final displayToFull = <int>[];
    for (var i = 0; i < fullLines.length; i++) {
      if (hidden.contains(i)) continue;
      displayLines.add(fullLines[i]);
      displayToFull.add(i);
    }
    final displayText = displayLines.join('\n');
    return FoldProjection._(
      fullText,
      language,
      {for (final r in active) r.startLine},
      active,
      displayText,
      displayToFull,
      _lineStarts(fullText),
      _lineStarts(displayText),
    );
  }

  int _lineOf(List<int> starts, int offset) {
    var lo = 0;
    var hi = starts.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) ~/ 2;
      if (starts[mid] <= offset) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  /// Map a display offset to the corresponding full-text offset.
  /// The end of a folded start line maps to the end of that line
  /// in the full text (before the hidden lines).
  int displayOffsetToFull(int displayOffset) {
    final offset = displayOffset.clamp(0, displayText.length).toInt();
    if (!hasFolds) return offset;
    final dLine = _lineOf(_displayLineStarts, offset);
    final col = offset - _displayLineStarts[dLine];
    final fLine = displayToFullLine[dLine];
    return _fullLineStarts[fLine] + col;
  }

  /// Map a full-text offset to the display. Offsets inside hidden
  /// lines land at the end of the folded start line.
  int fullOffsetToDisplay(int fullOffset) {
    final offset = fullOffset.clamp(0, fullText.length).toInt();
    if (!hasFolds) return offset;
    final fLine = _lineOf(_fullLineStarts, offset);
    final col = offset - _fullLineStarts[fLine];
    final dLine = displayToFullLine.indexOf(fLine);
    if (dLine >= 0) return _displayLineStarts[dLine] + col;
    // Hidden line: end of its fold's start line.
    for (final r in activeRanges) {
      if (fLine > r.startLine && fLine <= _hiddenEnd(r)) {
        final startDisplay = displayToFullLine.indexOf(r.startLine);
        final startLineText =
            displayText.split('\n')[startDisplay].length;
        return _displayLineStarts[startDisplay] + startLineText;
      }
    }
    return offset;
  }

  /// Transfer an edit made in the display (the whole new display
  /// text) back to the full text. Returns the new full text and
  /// the fold starts adjusted for line changes above them; folds
  /// whose region the edit overlaps are dropped (unfolded).
  ({String fullText, Set<int> foldedStarts}) applyDisplayEdit(
    String newDisplayText,
  ) {
    final edit = diffEdit(displayText, newDisplayText);
    if (edit == null) {
      return (fullText: fullText, foldedStarts: foldedStarts);
    }
    if (!hasFolds) {
      return (fullText: newDisplayText, foldedStarts: const <int>{});
    }
    final fullStart = displayOffsetToFull(edit.start);
    // For a pure insertion at the very end of a folded start line,
    // displayOffsetToFull(end) would jump past the hidden lines
    // when the next display line follows them; insertions belong
    // before the hidden block, so anchor end == start there.
    final fullEnd = edit.start == edit.end
        ? fullStart
        : displayOffsetToFull(edit.end);
    final newFull = fullText.substring(0, fullStart) +
        edit.inserted +
        fullText.substring(fullEnd);
    final lineDelta = _countNewlines(
            edit.inserted, 0, edit.inserted.length) -
        _countNewlines(fullText, fullStart, fullEnd);
    final editStartLine = _lineOf(_fullLineStarts, fullStart);
    final editEndLine = _lineOf(_fullLineStarts, fullEnd);
    final kept = <int>{};
    for (final r in activeRanges) {
      if (r.endLine < editStartLine) {
        kept.add(r.startLine);
      } else if (r.startLine > editEndLine) {
        kept.add(r.startLine + lineDelta);
      } else if (r.startLine == editStartLine &&
          editEndLine <= r.startLine) {
        if (lineDelta == 0) {
          // Edit confined to the folded start line itself.
          kept.add(r.startLine);
        } else if (edit.start == edit.end &&
            fullStart == _fullLineStarts[r.startLine]) {
          // Whole lines inserted above the fold: it shifts down.
          kept.add(r.startLine + lineDelta);
        }
      }
      // Overlapping the hidden region: drop the fold.
    }
    return (fullText: newFull, foldedStarts: kept);
  }

  /// Transfer an external edit to the full text into the display,
  /// keeping folds the edit does not touch. Returns null when the
  /// edit intersects hidden lines (caller unfolds all).
  ({String displayText, Set<int> foldedStarts})? applyFullEdit(
    String newFullText,
  ) {
    final edit = diffEdit(fullText, newFullText);
    if (edit == null) {
      return (displayText: displayText, foldedStarts: foldedStarts);
    }
    if (!hasFolds) {
      return (displayText: newFullText, foldedStarts: const <int>{});
    }
    final editStartLine = _lineOf(_fullLineStarts, edit.start);
    final editEndLine = _lineOf(_fullLineStarts, edit.end);
    final lineDelta =
        _countNewlines(edit.inserted, 0, edit.inserted.length) -
            _countNewlines(fullText, edit.start, edit.end);
    final kept = <int>{};
    for (final r in activeRanges) {
      final hiddenStart = r.startLine + 1;
      if (editEndLine < hiddenStart) {
        // Edit entirely at/above the start line. If it changes the
        // line count on the start line itself the region shifts;
        // keep only when the start line moves as a whole.
        if (editEndLine < r.startLine) {
          kept.add(r.startLine + lineDelta);
        } else if (lineDelta == 0) {
          kept.add(r.startLine);
        } else if (edit.start == edit.end &&
            edit.start == _fullLineStarts[r.startLine]) {
          kept.add(r.startLine + lineDelta);
        } else {
          return null;
        }
      } else if (editStartLine > r.endLine) {
        kept.add(r.startLine);
      } else {
        return null; // touches hidden lines
      }
    }
    final rebuilt = FoldProjection.build(newFullText, language, kept);
    // A kept fold may have become unfoldable (e.g. closing brace
    // deleted above it); that is fine, it just opens.
    return (
      displayText: rebuilt.displayText,
      foldedStarts: rebuilt.foldedStarts,
    );
  }
}
