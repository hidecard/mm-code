import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../domain/error_explain.dart';
import '../l10n/strings.dart';
import '../models/models.dart';

/// Category colour/icon for Learn cards and project avatars
/// (python/javascript/html/sql/react/vue/vite + future categories).
Color categoryColor(String categoryId) {
  switch (categoryId) {
    case 'python':
      return const Color(0xFF3776AB);
    case 'javascript':
      return const Color(0xFFD97706);
    case 'html':
      return const Color(0xFFE34F26);
    case 'sql':
      return const Color(0xFF00758F);
    case 'react':
      return const Color(0xFF0891B2);
    case 'vue':
      return const Color(0xFF2F9E6E);
    case 'vite':
      return const Color(0xFF646CFF);
    default:
      return const Color(0xFF00897B);
  }
}

IconData categoryIcon(String categoryId) {
  switch (categoryId) {
    case 'python':
      return Icons.terminal_outlined;
    case 'javascript':
      return Icons.javascript;
    case 'html':
      return Icons.html;
    case 'sql':
      return Icons.storage_outlined;
    case 'react':
      return Icons.hub_outlined;
    case 'vue':
      return Icons.eco_outlined;
    case 'vite':
      return Icons.bolt_outlined;
    default:
      return Icons.code_outlined;
  }
}

/// Coloured rounded-square category avatar.
class CategoryAvatar extends StatelessWidget {
  final String categoryId;
  final double size;

  const CategoryAvatar({
    super.key,
    required this.categoryId,
    this.size = 52,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: categoryColor(categoryId),
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Icon(
        categoryIcon(categoryId),
        color: Colors.white,
        size: size * 0.52,
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  final String text;
  final Widget? trailing;

  const SectionHeader({super.key, required this.text, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 20,
            margin: const EdgeInsets.only(right: 10),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String text;

  const EmptyState({super.key, required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: color),
            const SizedBox(height: 16),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(color: color),
            ),
          ],
        ),
      ),
    );
  }
}

/// Thin progress bar with a "done / total" label.
class ProgressBar extends StatelessWidget {
  final int done;
  final int total;
  final Color? color;

  const ProgressBar({
    super.key,
    required this.done,
    required this.total,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final value = total == 0 ? 0.0 : done / total;
    return Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: value,
              minHeight: 8,
              color: color,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Text('$done / $total'),
      ],
    );
  }
}

/// Difficulty as 1-3 filled dots.
class DifficultyDots extends StatelessWidget {
  final int difficulty;

  const DifficultyDots({super.key, required this.difficulty});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(3, (i) {
        return Container(
          width: 8,
          height: 8,
          margin: const EdgeInsets.only(right: 3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: i < difficulty
                ? scheme.primary
                : scheme.surfaceContainerHighest,
          ),
        );
      }),
    );
  }
}

Future<bool> confirmDialog(
  BuildContext context, {
  required S s,
  required String message,
  String? confirmLabel,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(s.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmLabel ?? s.ok),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Ask for a name (new project / rename / save-as). Null when cancelled.
Future<String?> nameDialog(
  BuildContext context, {
  required S s,
  required String title,
  String initial = '',
}) async {
  final controller = TextEditingController(text: initial);
  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: InputDecoration(labelText: s.projectName),
        onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(s.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
          child: Text(s.save),
        ),
      ],
    ),
  );
  controller.dispose();
  if (result == null || result.isEmpty) return null;
  return result;
}

/// Burmese explanation card for a runtime error, when we recognise it.
class ErrorExplainCard extends StatelessWidget {
  final CodeLanguage language;
  final String stderr;
  final S s;

  /// Structured error info from the runtime, when available.
  final String? errorType;
  final int? errorLine;

  const ErrorExplainCard({
    super.key,
    required this.language,
    required this.stderr,
    required this.s,
    this.errorType,
    this.errorLine,
  });

  ErrorExplanation? get _explanation {
    if (stderr.trim().isEmpty && (errorType == null || errorType!.isEmpty)) {
      return null;
    }
    switch (language) {
      case CodeLanguage.python:
        if (errorType != null && errorType!.isNotEmpty) {
          return explainPythonErrorType(errorType!, stderr);
        }
        return explainPythonError(stderr);
      case CodeLanguage.javascript:
      case CodeLanguage.react:
      case CodeLanguage.vue:
      case CodeLanguage.vite:
        return explainJsError(stderr);
      case CodeLanguage.sql:
        return explainSqlError(stderr);
      case CodeLanguage.html:
        return null;
    }
  }

  int? get _line {
    if (errorLine != null) return errorLine;
    switch (language) {
      case CodeLanguage.python:
        return extractPythonErrorLine(stderr);
      case CodeLanguage.javascript:
      case CodeLanguage.react:
      case CodeLanguage.vue:
      case CodeLanguage.vite:
        return extractJsErrorLine(stderr);
      case CodeLanguage.sql:
      case CodeLanguage.html:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final explanation = _explanation;
    if (explanation == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final line = _line;
    return Card(
      color: scheme.errorContainer,
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.lightbulb_outline,
                    color: scheme.onErrorContainer),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${s.errorExplainTitle}: ${explanation.titleMm}',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ),
                if (line != null)
                  Chip(label: Text('${s.errorLine} $line')),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              explanation.explainMm,
              style: TextStyle(color: scheme.onErrorContainer),
            ),
            const SizedBox(height: 8),
            Text(
              '${s.fixIt}: ${explanation.fixMm}',
              style: TextStyle(color: scheme.onErrorContainer),
            ),
            if (explanation.lessonUrl.isNotEmpty)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () async {
                    final ok = await launchUrl(
                      Uri.parse(explanation.lessonUrl),
                      mode: LaunchMode.externalApplication,
                    );
                    if (!ok && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(s.lessonLinkFailed)),
                      );
                    }
                  },
                  icon: const Icon(Icons.menu_book_outlined),
                  label: Text(s.lessonLink),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
