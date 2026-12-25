/// VS Code-style panels (Smith, 2026-12-25): Command Palette /
/// Quick Open, workspace Search, Outline, Problems.
///
/// Logic lives in domain/vscode_features.dart (pure, tested);
/// these widgets only render + collect the tap. Icons, not emoji.
library;

import 'package:flutter/material.dart';

import '../domain/vscode_features.dart';

IconData _paletteIcon(String id) {
  if (id.startsWith('open:')) return Icons.description_outlined;
  if (id.contains('terminal')) return Icons.terminal;
  if (id.contains('search')) return Icons.search;
  if (id.contains('outline')) return Icons.account_tree_outlined;
  if (id.contains('problem')) return Icons.error_outline;
  if (id.contains('git')) return Icons.account_tree;
  if (id.contains('theme')) return Icons.palette_outlined;
  if (id.contains('format')) return Icons.format_align_left;
  if (id.contains('settings')) return Icons.settings_outlined;
  if (id.contains('lesson')) return Icons.school_outlined;
  if (id.contains('new')) return Icons.note_add_outlined;
  if (id.contains('run') || id.contains('preview')) {
    return Icons.play_arrow;
  }
  if (id.contains('save')) return Icons.save_outlined;
  if (id.contains('find') || id.contains('replace')) {
    return Icons.find_replace;
  }
  if (id.contains('explorer')) return Icons.folder_open_outlined;
  return Icons.keyboard_command_key;
}

/// Command Palette (Ctrl+Shift+P) / Quick Open (Ctrl+P).
/// Returns the chosen item id, or null when dismissed.
Future<String?> showCommandPalette(
  BuildContext context, {
  required List<PaletteItem> items,
  required String hint,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) {
      var query = '';
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          final ranked = rankPaletteItems(items, query);
          final height = MediaQuery.of(ctx).size.height * 0.75;
          return SafeArea(
            child: SizedBox(
              height: height,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: TextField(
                      autofocus: true,
                      decoration: InputDecoration(
                        hintText: hint,
                        prefixIcon: const Icon(Icons.search),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (v) => setSheetState(() => query = v),
                      onSubmitted: (_) {
                        if (ranked.isNotEmpty) {
                          Navigator.of(ctx).pop(ranked.first.id);
                        }
                      },
                    ),
                  ),
                  Expanded(
                    child: ranked.isEmpty
                        ? const Center(child: Text('မတွေ့ပါ (No results)'))
                        : ListView.builder(
                            itemCount: ranked.length,
                            itemBuilder: (ctx, i) {
                              final item = ranked[i];
                              return ListTile(
                                dense: true,
                                leading: Icon(_paletteIcon(item.id),
                                    size: 20),
                                title: Text(item.title),
                                subtitle: item.subtitle.isEmpty
                                    ? null
                                    : Text(item.subtitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis),
                                onTap: () =>
                                    Navigator.of(ctx).pop(item.id),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

/// Workspace Search panel: query + case toggle, tap a hit to
/// open the file at that line.
Future<void> showSearchPanel(
  BuildContext context, {
  required Map<String, String> files,
  required void Function(String path, int line, int column) onOpen,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) {
      var query = '';
      var caseSensitive = false;
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          final result = searchProjectFiles(
            files,
            query,
            caseSensitive: caseSensitive,
          );
          final height = MediaQuery.of(ctx).size.height * 0.8;
          return SafeArea(
            child: SizedBox(
              height: height,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            autofocus: true,
                            decoration: const InputDecoration(
                              hintText:
                                  'Project ထဲ ရှာရန် (Search in files)',
                              prefixIcon: Icon(Icons.search),
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            onChanged: (v) =>
                                setSheetState(() => query = v),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Match case',
                          icon: Text(
                            'Aa',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: caseSensitive
                                  ? Theme.of(ctx).colorScheme.primary
                                  : Theme.of(ctx)
                                      .colorScheme
                                      .onSurfaceVariant,
                            ),
                          ),
                          onPressed: () => setSheetState(
                              () => caseSensitive = !caseSensitive),
                        ),
                      ],
                    ),
                  ),
                  if (query.trim().isNotEmpty)
                    Padding(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 16),
                      child: Text(
                        '${result.total} ခု တွေ့ပါတယ်'
                        '${result.total > result.hits.length ? ' (${result.hits.length} ခု ပြထားပါတယ်)' : ''}',
                        style: Theme.of(ctx).textTheme.bodySmall,
                      ),
                    ),
                  Expanded(
                    child: result.hits.isEmpty
                        ? Center(
                            child: Text(query.trim().isEmpty
                                ? 'ရှာချင်တာ ရိုက်ပါ'
                                : 'မတွေ့ပါ (No results)'),
                          )
                        : ListView.builder(
                            itemCount: result.hits.length,
                            itemBuilder: (ctx, i) {
                              final hit = result.hits[i];
                              return ListTile(
                                dense: true,
                                leading: const Icon(
                                    Icons.description_outlined,
                                    size: 20),
                                title: Text(
                                  hit.preview,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 13),
                                ),
                                subtitle: Text(
                                    '${hit.path}:${hit.line}:${hit.column}'),
                                onTap: () {
                                  Navigator.of(ctx).pop();
                                  onOpen(hit.path, hit.line, hit.column);
                                },
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

IconData _symbolIcon(String kind) {
  switch (kind) {
    case 'class':
      return Icons.class_outlined;
    case 'component':
      return Icons.widgets_outlined;
    case 'method':
      return Icons.functions;
    case 'selector':
      return Icons.style_outlined;
    case 'heading':
      return Icons.title;
    case 'table':
      return Icons.table_chart_outlined;
    case 'key':
      return Icons.key_outlined;
    default:
      return Icons.functions;
  }
}

/// Outline panel: symbols of the current file, tap to jump.
Future<void> showOutlinePanel(
  BuildContext context, {
  required String path,
  required String text,
  required void Function(int line) onJump,
}) {
  final symbols = outlineSymbols(path, text);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) {
      final height = MediaQuery.of(ctx).size.height * 0.7;
      return SafeArea(
        child: SizedBox(
          height: height,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  'Outline · $path',
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
              ),
              Expanded(
                child: symbols.isEmpty
                    ? const Center(
                        child: Text(
                            'Symbol မတွေ့ပါ (function/class မရှိသေးပါ)'),
                      )
                    : ListView.builder(
                        itemCount: symbols.length,
                        itemBuilder: (ctx, i) {
                          final s = symbols[i];
                          return ListTile(
                            dense: true,
                            leading: Icon(_symbolIcon(s.kind), size: 20),
                            title: Text(s.name),
                            subtitle: Text(
                                '${s.kind}${s.detail.isEmpty ? '' : ' ${s.detail}'} · line ${s.line}'),
                            onTap: () {
                              Navigator.of(ctx).pop();
                              onJump(s.line);
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Problems panel: basic syntax check results, tap to jump.
Future<void> showProblemsPanel(
  BuildContext context, {
  required List<CodeProblem> problems,
  required void Function(CodeProblem problem) onJump,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) {
      final height = MediaQuery.of(ctx).size.height * 0.7;
      final errors = problems.where((p) => p.isError).length;
      return SafeArea(
        child: SizedBox(
          height: height,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  'Problems · $errors errors, '
                  '${problems.length - errors} warnings '
                  '(basic syntax check)',
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
              ),
              Expanded(
                child: problems.isEmpty
                    ? const Center(
                        child: Text(
                            'Problem မရှိပါ (basic check မှာ အမှား မတွေ့ပါ)'),
                      )
                    : ListView.builder(
                        itemCount: problems.length,
                        itemBuilder: (ctx, i) {
                          final p = problems[i];
                          return ListTile(
                            dense: true,
                            leading: Icon(
                              p.isError
                                  ? Icons.error_outline
                                  : Icons.warning_amber_outlined,
                              size: 20,
                              color: p.isError
                                  ? Theme.of(ctx).colorScheme.error
                                  : Colors.amber.shade700,
                            ),
                            title: Text(p.message),
                            subtitle:
                                Text('${p.path}:${p.line}:${p.column}'),
                            onTap: () {
                              Navigator.of(ctx).pop();
                              onJump(p);
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
