import '../models/models.dart';
import 'file_tree.dart';

/// Pure tab-strip logic for the playground editor (v1.3.0).
///
/// Smith, 2026-12-24 (phone screenshots): "Tab တေပိတ်လို့ရချင်တာပါ"
/// (tabs must be closable — including the starter tabs) and
/// "သက်ဆိုင်ရာ template ခေါ်ရင်လဲ တခြား မလိုတဲ့ file တေပါပါလာနေတယ်
/// မပါချင်ပါ" (opening a template/project must show only its own
/// files, no unrelated starter files).
///
/// Tab ids are strings so the logic is testable without widgets:
/// starter pages are `starter:<pageName>` (e.g. `starter:python`),
/// opened project files are `file:<projectId>/<fileName>`.

String starterTabId(EditorLanguage page) => 'starter:${page.name}';

String fileTabId(int projectId, String fileName) =>
    'file:$projectId/$fileName';

bool isStarterTabId(String tabId) => tabId.startsWith('starter:');

/// Starter pages visible in each mode. Project mode (a template or
/// saved project was opened) shows NO starter tabs — only the
/// project's own files. The home playground shows the starter pages
/// the user has not closed.
List<EditorLanguage> visibleStarterPages({
  required bool projectMode,
  required Set<EditorLanguage> openStarterPages,
}) {
  if (projectMode) return const [];
  return [
    for (final page in EditorLanguage.values)
      if (openStarterPages.contains(page)) page,
  ];
}

/// Canonical tab order for a project's files: the web trio first
/// (index.html, style.css, script.js), then the single-file mains,
/// then any other files alphabetically. Only files that exist in
/// the project are returned — a Python template yields exactly
/// ['main.py'], never the other languages' starters.
List<String> projectTabFileNames(Map<String, String> files) {
  const canonical = [
    'src/App.jsx',
    'src/App.vue',
    'App.jsx',
    'App.vue',
    'index.html',
    'style.css',
    'script.js',
    'main.py',
    'main.js',
    'query.sql',
    'src/main.jsx',
    'src/main.js',
    'src/index.css',
    'vite.config.js',
    'package.json',
  ];
  final ordered = <String>[
    for (final name in canonical)
      if (files.containsKey(name)) name,
  ];
  final rest = files.keys
      .where((n) => !canonical.contains(n) && isEditablePath(n))
      .toList()
    ..sort();
  // Image/font assets and .keep placeholders are never editor tabs.
  return [
    for (final name in ordered)
      if (isEditablePath(name)) name,
    ...rest,
  ];
}

/// Which tab becomes active after [closingId] is removed from
/// [tabIds] (in tab-bar order).
///
/// - Closing a non-active tab keeps the active tab.
/// - Closing the active tab activates the next tab, or the
///   previous one when closing the last tab.
/// - Closing the only tab returns null (empty state).
String? activeTabAfterClose(
  List<String> tabIds,
  String? activeId,
  String closingId,
) {
  if (closingId != activeId) return activeId;
  final index = tabIds.indexOf(closingId);
  if (index < 0) return activeId;
  final remaining = [...tabIds]..removeAt(index);
  if (remaining.isEmpty) return null;
  // Prefer the tab that slid into the closed tab's place (next),
  // otherwise the new last tab (previous).
  return remaining[index.clamp(0, remaining.length - 1).toInt()];
}
