import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import 'playground_screen.dart';
import 'settings_screen.dart';

/// Pro lock dialog: explains the gate and routes to the licence
/// activation UI in Settings (Ed25519 device-bound key, Device code
/// + Telegram buy steps there). Used by locked lessons/exercises.
Future<void> showProLockedDialog(BuildContext context) async {
  final state = AppScope.of(context);
  final s = state.s;
  final go = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      icon: const Icon(Icons.lock_outline),
      title: Text(s.tr('Pro သင်ခန်းစာ', 'Pro lesson')),
      content: Text(s.tr(
        'ဒီသင်ခန်းစာက Pro အတွက်ပါ။ category တစ်ခုစီ သင်ခန်းစာ ၃၀ ခု အခမဲ့ '
            'ဖတ်လို့ရပြီး ကျန်တာတွေက Pro licence key ထည့်မှ ပွင့်မယ်။',
        'This is a Pro lesson. The first 30 lessons of each category are free; '
            'the rest unlock with a Pro licence key.',
      )),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(s.tr('နောက်မှ', 'Later')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(s.tr('Licence ထည့်မယ်', 'Enter licence')),
        ),
      ],
    ),
  );
  if (go == true && context.mounted) {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const SettingsScreen()),
    );
  }
}

/// Free / Pro badge chip used in lesson and exercise lists.
class ProBadge extends StatelessWidget {
  final bool free;
  const ProBadge({super.key, required this.free});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: free ? scheme.primaryContainer : scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        free ? state.s.tr('အခမဲ့', 'Free') : 'Pro',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          color: free
              ? scheme.onPrimaryContainer
              : scheme.onTertiaryContainer,
        ),
      ),
    );
  }
}

/// Lesson reader: sections, example code (Run in editor), common
/// mistake, checkpoint with reveal-answer, mark-done, AtuThin link.
class LessonScreen extends StatefulWidget {
  final Lesson lesson;

  /// Next lesson in the same chapter, if any (for the footer button;
  /// gating is re-checked when tapped).
  final Lesson? nextLesson;

  const LessonScreen({super.key, required this.lesson, this.nextLesson});

  @override
  State<LessonScreen> createState() => _LessonScreenState();
}

class _LessonScreenState extends State<LessonScreen> {
  bool _answerShown = false;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final lesson = widget.lesson;
    final scheme = Theme.of(context).colorScheme;
    final done = state.lessonDone.contains(lesson.id);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${lesson.language.label} · ${lesson.order}',
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(child: ProBadge(free: lesson.free)),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          Text(
            lesson.title,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 16),
          for (final section in lesson.sections) ...[
            if (section.heading.isNotEmpty) ...[
              Text(
                section.heading,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 6),
            ],
            if (section.body.isNotEmpty) ...[
              Text(section.body, style: const TextStyle(height: 1.6)),
              const SizedBox(height: 16),
            ],
          ],
          if (lesson.exampleCode.isNotEmpty) ...[
            SectionHeader(
              text: s.tr('ဥပမာ Code', 'Example code'),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SelectableText(
                lesson.exampleCode,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontFamilyFallback: ['NotoSansMyanmar'],
                  fontSize: 14,
                  height: 1.5,
                ),
              ),
            ),
            if (lesson.exampleNote.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(lesson.exampleNote,
                  style: const TextStyle(height: 1.6)),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: const Icon(Icons.play_arrow),
              label: Text(s.tr('Editor မှာ Run မယ်', 'Run in editor')),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => PlaygroundScreen(
                      initialLanguage: lesson.language,
                      initialCode: lesson.exampleCode,
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 16),
          ],
          if (lesson.mistake.isNotEmpty) ...[
            Card(
              color: scheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.warning_amber_outlined,
                            color: scheme.onErrorContainer),
                        const SizedBox(width: 8),
                        Text(
                          s.tr('အဖြစ်များတဲ့ အမှား', 'Common mistake'),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: scheme.onErrorContainer,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      lesson.mistake,
                      style: TextStyle(
                        height: 1.6,
                        color: scheme.onErrorContainer,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (lesson.checkpointQuestion.isNotEmpty) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.quiz_outlined, color: scheme.primary),
                        const SizedBox(width: 8),
                        Text(
                          s.tr('ကိုယ့်ကိုယ်ကို စစ်ပါ', 'Checkpoint'),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(lesson.checkpointQuestion,
                        style: const TextStyle(height: 1.6)),
                    const SizedBox(height: 12),
                    if (_answerShown)
                      Text(
                        lesson.checkpointAnswer,
                        style: TextStyle(
                          height: 1.6,
                          color: scheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      )
                    else
                      OutlinedButton(
                        onPressed: () =>
                            setState(() => _answerShown = true),
                        child: Text(
                            s.tr('အဖြေ ကြည့်မယ်', 'Show answer')),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          FilledButton.icon(
            icon: Icon(done ? Icons.check_circle : Icons.check),
            label: Text(done
                ? s.tr('ပြီးပြီ (ပြန်ဖယ်မယ်)', 'Done (tap to undo)')
                : s.tr('ပြီးပြီ မှတ်မယ်', 'Mark as done')),
            onPressed: () => state.setLessonDone(lesson.id, !done),
          ),
          const SizedBox(height: 12),
          if (atuthinUrlFor(lesson.language).isNotEmpty)
          OutlinedButton.icon(
            icon: const Icon(Icons.open_in_new),
            label: Text(s.tr(
              'AtuThin မှာ ဆက်ဖတ်မယ်',
              'Continue on AtuThin',
            )),
            onPressed: () async {
              final ok = await launchUrl(
                Uri.parse(atuthinUrlFor(lesson.language)),
                mode: LaunchMode.externalApplication,
              );
              if (!ok && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(s.tr(
                      'Link ဖွင့်မရပါ',
                      'Could not open link',
                    )),
                  ),
                );
              }
            },
          ),
          if ((widget.nextLesson ??
                  nextLessonInCurriculum(
                      lesson, state.lessons, state.packs)) !=
              null) ...[
            const SizedBox(height: 12),
            TextButton.icon(
              icon: const Icon(Icons.arrow_forward),
              label: Text(s.tr(
                'နောက် သင်ခန်းစာ: ${(widget.nextLesson ?? nextLessonInCurriculum(lesson, state.lessons, state.packs))!.title}',
                'Next lesson: ${(widget.nextLesson ?? nextLessonInCurriculum(lesson, state.lessons, state.packs))!.title}',
              )),
              onPressed: () {
                final next = widget.nextLesson ??
                    nextLessonInCurriculum(
                        lesson, state.lessons, state.packs)!;
                if (!canOpenLesson(next, isPro: state.isPro)) {
                  showProLockedDialog(context);
                  return;
                }
                Navigator.of(context).pushReplacement(
                  MaterialPageRoute(
                    builder: (_) => LessonScreen(
                      lesson: next,
                      nextLesson: nextLessonInCurriculum(
                          next, state.lessons, state.packs),
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}
