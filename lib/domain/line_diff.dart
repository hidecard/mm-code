/// Simple line diff for the Git panel (v1.4.0).
///
/// Longest-common-subsequence over lines with a size cap: files
/// whose line-count product exceeds [_maxCells] fall back to a
/// prefix/suffix trim diff (common head/tail lines are context,
/// the middle is shown as removed-then-added). That keeps the
/// panel responsive on big files while staying exact for the
/// small files learners actually edit.
library;

enum DiffLineKind { context, added, removed }

class DiffLine {
  final DiffLineKind kind;
  final String text;

  /// 1-based line number in the old/new file (0 when N/A).
  final int oldNumber;
  final int newNumber;

  const DiffLine(this.kind, this.text,
      {this.oldNumber = 0, this.newNumber = 0});
}

const int _maxCells = 400 * 400;

/// Diff [oldText] (remote) against [newText] (local).
List<DiffLine> lineDiff(String oldText, String newText) {
  final oldLines = oldText.isEmpty ? <String>[] : oldText.split('\n');
  final newLines = newText.isEmpty ? <String>[] : newText.split('\n');
  // A trailing newline produces a phantom empty last line in both;
  // drop it so it does not show as a change.
  if (oldLines.isNotEmpty && oldLines.last.isEmpty) oldLines.removeLast();
  if (newLines.isNotEmpty && newLines.last.isEmpty) newLines.removeLast();

  if (oldLines.length * newLines.length > _maxCells) {
    return _trimDiff(oldLines, newLines);
  }
  return _lcsDiff(oldLines, newLines);
}

List<DiffLine> _trimDiff(List<String> oldLines, List<String> newLines) {
  var head = 0;
  while (head < oldLines.length &&
      head < newLines.length &&
      oldLines[head] == newLines[head]) {
    head++;
  }
  var tail = 0;
  while (tail < oldLines.length - head &&
      tail < newLines.length - head &&
      oldLines[oldLines.length - 1 - tail] ==
          newLines[newLines.length - 1 - tail]) {
    tail++;
  }
  return [
    for (var i = 0; i < head; i++)
      DiffLine(DiffLineKind.context, oldLines[i],
          oldNumber: i + 1, newNumber: i + 1),
    for (var i = head; i < oldLines.length - tail; i++)
      DiffLine(DiffLineKind.removed, oldLines[i], oldNumber: i + 1),
    for (var i = head; i < newLines.length - tail; i++)
      DiffLine(DiffLineKind.added, newLines[i], newNumber: i + 1),
    for (var i = 0; i < tail; i++)
      DiffLine(
        DiffLineKind.context,
        oldLines[oldLines.length - tail + i],
        oldNumber: oldLines.length - tail + i + 1,
        newNumber: newLines.length - tail + i + 1,
      ),
  ];
}

List<DiffLine> _lcsDiff(List<String> oldLines, List<String> newLines) {
  final n = oldLines.length;
  final m = newLines.length;
  // dp[i][j] = LCS length of oldLines[i..] and newLines[j..].
  final dp = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      dp[i][j] = oldLines[i] == newLines[j]
          ? dp[i + 1][j + 1] + 1
          : (dp[i + 1][j] >= dp[i][j + 1] ? dp[i + 1][j] : dp[i][j + 1]);
    }
  }
  final out = <DiffLine>[];
  var i = 0;
  var j = 0;
  while (i < n && j < m) {
    if (oldLines[i] == newLines[j]) {
      out.add(DiffLine(DiffLineKind.context, oldLines[i],
          oldNumber: i + 1, newNumber: j + 1));
      i++;
      j++;
    } else if (dp[i + 1][j] >= dp[i][j + 1]) {
      out.add(DiffLine(DiffLineKind.removed, oldLines[i],
          oldNumber: i + 1));
      i++;
    } else {
      out.add(
          DiffLine(DiffLineKind.added, newLines[j], newNumber: j + 1));
      j++;
    }
  }
  while (i < n) {
    out.add(
        DiffLine(DiffLineKind.removed, oldLines[i], oldNumber: i + 1));
    i++;
  }
  while (j < m) {
    out.add(DiffLine(DiffLineKind.added, newLines[j], newNumber: j + 1));
    j++;
  }
  return out;
}
