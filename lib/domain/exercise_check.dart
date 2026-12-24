import '../models/models.dart';

/// Output comparison and test-harness building for exercises.
///
/// The normalisation rules here are the contract with the content
/// packs (docs/CONTENT_SCHEMA.md): trailing spaces per line and
/// trailing blank lines are ignored, everything else must match
/// exactly — including internal blank lines and leading spaces,
/// because indentation is part of what beginners are learning.

/// Normalises program output for comparison:
/// * CRLF and lone CR become LF;
/// * trailing spaces/tabs on each line are removed;
/// * trailing blank lines are removed (a single final newline in
///   [s] therefore does not matter).
///
/// Leading blank lines and internal spacing are preserved.
String normalizeOutput(String s) {
  final String lf = s.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final List<String> lines = lf.split('\n');
  final List<String> trimmed = lines
      .map((String line) => line.replaceAll(RegExp(r'[ \t]+$'), ''))
      .toList();
  while (trimmed.isNotEmpty && trimmed.last.isEmpty) {
    trimmed.removeLast();
  }
  return trimmed.join('\n');
}

/// True when [actual] output matches [expected] after
/// [normalizeOutput] on both sides.
bool outputMatches(String actual, String expected) {
  return normalizeOutput(actual) == normalizeOutput(expected);
}

/// Checks a "predict the output" answer. Same normalisation as
/// [outputMatches]; named separately so screens read clearly and the
/// rule can diverge later (e.g. ignoring a trailing period) without
/// touching run-output checking.
bool checkPredict(String answer, String expected) {
  return outputMatches(answer, expected);
}

/// Builds the full program to run for one hidden test: the learner's
/// [userCode], a comment separator, then the test harness [test.code]
/// (which typically calls the learner's function and prints results).
///
/// The separator is a comment in the language's own syntax so error
/// line numbers stay meaningful and the harness is visibly separate
/// if the combined program is ever shown. For HTML there is no
/// console harness; the test code is appended inside a `<script>`
/// block. For SQL the harness is appended as further statements —
/// content schema says SQL tests compare the learner query result
/// directly, so this path is only a fallback.
String buildTestProgram(
  CodeLanguage lang,
  String userCode,
  ExerciseTest test,
) {
  String separator = '';
  switch (lang) {
    case CodeLanguage.python:
      separator = '# --- Mm Code test: ${test.name} ---';
      break;
    case CodeLanguage.javascript:
      separator = '// --- Mm Code test: ${test.name} ---';
      break;
    case CodeLanguage.sql:
      separator = '-- --- Mm Code test: ${test.name} ---';
      break;
    case CodeLanguage.react:
    case CodeLanguage.vue:
    case CodeLanguage.vite:
      separator = '// --- Mm Code test: ${test.name} ---';
      break;
    case CodeLanguage.html:
      return '$userCode\n<!-- Mm Code test: ${test.name} -->\n'
          '<script>\n${test.code}\n</script>\n';
  }
  final StringBuffer buf = StringBuffer();
  buf.write(userCode);
  if (!userCode.endsWith('\n')) buf.write('\n');
  buf.write('\n');
  buf.write(separator);
  buf.write('\n');
  buf.write(test.code);
  if (!test.code.endsWith('\n')) buf.write('\n');
  return buf.toString();
}

/// Checks an HTML exercise by required/forbidden fragments.
///
/// Matching is case-insensitive substring matching after collapsing
/// every run of whitespace to a single space (and trimming) in both
/// the learner's [code] and each fragment, so formatting differences
/// such as extra indentation or line breaks still pass. Note the
/// collapse turns `<H1>\n  Hello\n</H1>` into `<h1> hello </h1>`,
/// which a required fragment `<h1>Hello</h1>` would NOT match —
/// authors should keep fragments short (a tag, an attribute, a CSS
/// property) rather than whole blocks.
///
/// Every fragment in [required] must be present and every fragment
/// in [forbidden] must be absent. Empty fragments are ignored (an
/// empty forbidden fragment would otherwise always "match").
/// This is a fragment check, not HTML validation: it does not parse
/// the document or verify nesting.
bool checkHtml(
  String code,
  List<String> required,
  List<String> forbidden,
) {
  String normalize(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
  final String normalizedCode = normalize(code);
  for (final String fragment in required) {
    final String f = normalize(fragment);
    if (f.isEmpty) continue;
    if (!normalizedCode.contains(f)) return false;
  }
  for (final String fragment in forbidden) {
    final String f = normalize(fragment);
    if (f.isEmpty) continue;
    if (normalizedCode.contains(f)) return false;
  }
  return true;
}

/// Serialises a SQL result table to the content-pack comparison
/// format: a `col1|col2` header line, then one `v1|v2` line per row,
/// with SQL NULL printed as `NULL`. No trailing newline; compare
/// with [outputMatches] against the pack's `expectedOutput`.
String serializeSqlResult(
  List<String> columns,
  List<List<Object?>> rows,
) {
  final List<String> lines = <String>[columns.join('|')];
  for (final List<Object?> row in rows) {
    lines.add(
      row.map((Object? v) => v == null ? 'NULL' : v.toString()).join('|'),
    );
  }
  return lines.join('\n');
}
