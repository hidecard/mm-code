import 'package:flutter/material.dart';

import '../app.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import 'exercise_screen.dart';
import 'lesson_screen.dart';
import 'wrong_book_screen.dart';

/// Learn tab with two sub-tabs (v1.2.0): Lessons (chapter-grouped,
/// first lesson per chapter free, rest Pro) and Exercises (streak
/// card, then every language pack with each chapter as its own card
/// listing its exercises individually — Smith, 2026-12-24:
/// "Lesson တေကို တစ်ခုချင်းစုပါ"). Built with [ListView.builder]
/// over section descriptors so exercise tiles (840 with content
/// v2) are not all built at once; counts are dynamic.
class LearnScreen extends StatefulWidget {
  const LearnScreen({super.key});

  @override
  State<LearnScreen> createState() => _LearnScreenState();
}

class _LearnScreenState extends State<LearnScreen> {
  int _tab = 0; // 0 = lessons, 1 = exercises

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    return Scaffold(
      appBar: AppBar(title: Text(s.learn)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: SegmentedButton<int>(
              segments: [
                ButtonSegment(
                  value: 0,
                  icon: const Icon(Icons.menu_book_outlined),
                  label: Text(s.tr('သင်ခန်းစာ', 'Lessons')),
                ),
                ButtonSegment(
                  value: 1,
                  icon: const Icon(Icons.fitness_center_outlined),
                  label: Text(s.tr('လေ့ကျင့်ခန်း', 'Exercises')),
                ),
              ],
              selected: {_tab},
              onSelectionChanged: (v) => setState(() => _tab = v.first),
            ),
          ),
          Expanded(
            child: _tab == 0
                ? _lessonsBody(context)
                : _exercisesBody(context),
          ),
        ],
      ),
    );
  }

  Widget _lessonsBody(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    if (state.lessons.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(32),
        child: EmptyState(
          icon: Icons.menu_book_outlined,
          text: s.tr(
            'သင်ခန်းစာများ မကြာခင် လာမယ်',
            'Lessons are coming soon',
          ),
        ),
      );
    }
    final groups = groupLessonsByChapter(state.lessons, state.packs);
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: groups.length + 1,
      itemBuilder: (BuildContext context, int index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.menu_book_outlined,
                            color: Theme.of(context).colorScheme.primary),
                        const SizedBox(width: 8),
                        Text(
                          s.tr('သင်ခန်းစာ တိုးတက်မှု',
                              'Lesson progress'),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        const Spacer(),
                        Text(
                            '${state.lessonsDoneCount}/${state.lessons.length}'),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ProgressBar(
                      done: state.lessonsDoneCount,
                      total: state.lessons.length,
                    ),
                    if (!state.isPro) ...[
                      const SizedBox(height: 8),
                      Text(
                        s.tr(
                          'Chapter တိုင်းရဲ့ ပထမ သင်ခန်းစာ အခမဲ့၊ '
                              'ကျန်တာ Pro ပါ',
                          'First lesson of each chapter is free, '
                              'the rest are Pro',
                        ),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }
        return _lessonChapterCard(context, groups[index - 1]);
      },
    );
  }

  Widget _lessonChapterCard(
      BuildContext context, LessonChapterGroup group) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final int done = group.lessons
        .where((l) => state.lessonDone.contains(l.id))
        .length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 14,
                        backgroundColor: scheme.primaryContainer,
                        child: Text(
                          group.chapterIndex >= 0
                              ? '${group.chapterIndex + 1}'
                              : '?',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${group.language.label} — '
                          '${group.chapterTitle(state.myanmar)}',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      Text(
                        '$done / ${group.lessons.length}',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ProgressBar(done: done, total: group.lessons.length),
                ],
              ),
            ),
            const Divider(height: 1),
            for (int i = 0; i < group.lessons.length; i++) ...[
              _lessonTile(
                context,
                group.lessons[i],
                i + 1 < group.lessons.length
                    ? group.lessons[i + 1]
                    : null,
              ),
              if (i < group.lessons.length - 1)
                const Divider(height: 1, indent: 72),
            ],
          ],
        ),
      ),
    );
  }

  Widget _lessonTile(
      BuildContext context, Lesson lesson, Lesson? nextLesson) {
    final state = AppScope.of(context);
    final done = state.lessonDone.contains(lesson.id);
    final locked = !canOpenLesson(lesson, isPro: state.isPro);
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: CircleAvatar(
        radius: 16,
        backgroundColor:
            done ? scheme.primary : scheme.surfaceContainerHighest,
        child: done
            ? Icon(Icons.check, size: 18, color: scheme.onPrimary)
            : Text(
                '${lesson.order}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                ),
              ),
      ),
      title: Text(
        lesson.title,
        style: TextStyle(
          decoration: done ? TextDecoration.lineThrough : null,
        ),
      ),
      subtitle: Row(
        children: [
          ProBadge(free: lesson.free),
          const SizedBox(width: 8),
          Text(lesson.language.label),
        ],
      ),
      trailing: Icon(locked ? Icons.lock_outline : Icons.chevron_right),
      onTap: () {
        if (locked) {
          showProLockedDialog(context);
          return;
        }
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) =>
                LessonScreen(lesson: lesson, nextLesson: nextLesson),
          ),
        );
      },
    );
  }

  Widget _exercisesBody(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;

    // Section descriptors: (kind, packIndex, chapterIndex).
    // kind: 0 = header (streak/due), 1 = pack header, 2 = chapter card.
    final List<(int, int, int)> sections = <(int, int, int)>[(0, -1, -1)];
    for (int p = 0; p < state.packs.length; p++) {
      sections.add((1, p, -1));
      for (int c = 0; c < state.packs[p].chapters.length; c++) {
        sections.add((2, p, c));
      }
    }

    return ListView.builder(
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: sections.length + (state.packs.isEmpty ? 1 : 0),
        itemBuilder: (BuildContext context, int index) {
          if (index >= sections.length) {
            return Padding(
              padding: const EdgeInsets.all(32),
              child: EmptyState(
                icon: Icons.menu_book_outlined,
                text: s.tr(
                  'လေ့ကျင့်ခန်း pack မရှိသေးပါ',
                  'No exercise packs yet',
                ),
              ),
            );
          }
          final (int kind, int p, int c) = sections[index];
          switch (kind) {
            case 0:
              return _header(context);
            case 1:
              return _packHeader(context, state.packs[p]);
            default:
              return _chapterCard(
                  context, state.packs[p].chapters[c], c);
          }
        },
    );
  }

  Widget _header(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.local_fire_department_outlined,
                          color: scheme.primary),
                      const SizedBox(width: 8),
                      Text(
                        '${s.streak}: ${state.streak}',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      const Spacer(),
                      Text('${s.completed}: '
                          '${state.completedCount}/${state.totalExercises}'),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ProgressBar(
                    done: state.completedCount,
                    total: state.totalExercises,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (state.dueCount > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Card(
              color: scheme.secondaryContainer,
              child: ListTile(
                leading: const Icon(Icons.schedule_outlined),
                title: Text('${s.dueReviews}: ${state.dueCount}'),
                subtitle: Text(s.dueBanner),
                trailing: const Icon(Icons.arrow_forward),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const WrongBookScreen(),
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }

  Widget _packHeader(BuildContext context, ContentPack pack) {
    final state = AppScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          text: '${pack.language.label} — ${pack.title(state.myanmar)}',
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: ProgressBar(
            done: pack.allExercises
                .where((e) => state.progress[e.id]?.completed ?? false)
                .length,
            total: pack.exerciseCount,
          ),
        ),
      ],
    );
  }

  Widget _chapterCard(BuildContext context, Chapter chapter, int index) {
    final state = AppScope.of(context);
    final s = state.s;
    final scheme = Theme.of(context).colorScheme;
    final int done = chapter.exercises
        .where((e) => state.progress[e.id]?.completed ?? false)
        .length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 14,
                        backgroundColor: scheme.primaryContainer,
                        child: Text(
                          '${index + 1}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          chapter.title(state.myanmar),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      Text(
                        '$done / ${chapter.exercises.length}',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ProgressBar(done: done, total: chapter.exercises.length),
                  const SizedBox(height: 2),
                  Text(
                    s.tr(
                      'လေ့ကျင့်ခန်း ${chapter.exercises.length} ခု',
                      '${chapter.exercises.length} exercises',
                    ),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            for (int i = 0; i < chapter.exercises.length; i++) ...[
              _exerciseTile(context, chapter.exercises[i], i + 1),
              if (i < chapter.exercises.length - 1)
                const Divider(height: 1, indent: 72),
            ],
          ],
        ),
      ),
    );
  }

  Widget _exerciseTile(BuildContext context, Exercise exercise, int number) {
    final state = AppScope.of(context);
    final progress = state.progress[exercise.id];
    final done = progress?.completed ?? false;
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: CircleAvatar(
        radius: 16,
        backgroundColor:
            done ? scheme.primary : scheme.surfaceContainerHighest,
        child: done
            ? Icon(Icons.check, size: 18, color: scheme.onPrimary)
            : Text(
                '$number',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                ),
              ),
      ),
      title: Text(
        exercise.title(state.myanmar),
        style: TextStyle(
          decoration: done ? TextDecoration.lineThrough : null,
        ),
      ),
      subtitle: Row(
        children: [
          if (exercise.pro) ...[
            const ProBadge(free: false),
            const SizedBox(width: 8),
          ],
          Text(exercise.type.id),
          const SizedBox(width: 12),
          DifficultyDots(difficulty: exercise.difficulty),
          if ((progress?.wrongCount ?? 0) > 0) ...[
            const SizedBox(width: 12),
            Icon(Icons.bookmark_outline, size: 16, color: scheme.error),
          ],
        ],
      ),
      trailing: Icon(
        canOpenExercise(exercise, isPro: state.isPro)
            ? Icons.chevron_right
            : Icons.lock_outline,
      ),
      onTap: () {
        if (!canOpenExercise(exercise, isPro: state.isPro)) {
          showProLockedDialog(context);
          return;
        }
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ExerciseScreen(exercise: exercise),
          ),
        );
      },
    );
  }
}
