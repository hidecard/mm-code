import 'package:flutter/material.dart';

import '../app.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import 'exercise_screen.dart';
import 'lesson_screen.dart';
import 'wrong_book_screen.dart';

/// Learn tab with two sub-tabs. Lessons and Exercises both start
/// with category cards (Python / JavaScript / HTML-CSS / SQL, plus
/// React/Vue/Vite when their content arrives); tapping a category
/// shows its chapters/lessons, back returns to the cards (Smith,
/// 2026-12-24: "lesson မာ သက်ဆိုင်ရာ category နှိပ်မှ ပေါ်ချင်တာပါ
/// Card category နက်လုပ်ပါ"). First 30 lessons of EACH category
/// are free, the rest of the category Pro. Counts are dynamic.
class LearnScreen extends StatefulWidget {
  const LearnScreen({super.key});

  @override
  State<LearnScreen> createState() => _LearnScreenState();
}

class _LearnScreenState extends State<LearnScreen> {
  int _tab = 0; // 0 = lessons, 1 = exercises
  String? _lessonCategoryId;
  String? _exerciseCategoryId;

  bool get _inCategory =>
      _tab == 0 ? _lessonCategoryId != null : _exerciseCategoryId != null;

  void _backToCategories() {
    setState(() {
      if (_tab == 0) {
        _lessonCategoryId = null;
      } else {
        _exerciseCategoryId = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final width = MediaQuery.sizeOf(context).width;
    final hPad = width > 960 ? (width - 960) / 2 : 0.0;
    return Scaffold(
      appBar: AppBar(title: Text(s.learn)),
      body: PopScope(
        canPop: !_inCategory,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _inCategory) _backToCategories();
        },
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: hPad),
          child: Column(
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
        ),
      ),
    );
  }

  /// Back row shown inside a category.
  Widget _categoryBackHeader(
    BuildContext context, {
    required String categoryId,
    required String subtitle,
  }) {
    final s = AppScope.of(context).s;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 16, 0),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back),
            tooltip: s.tr('Category များသို့ ပြန်မယ်', 'Back to categories'),
            onPressed: _backToCategories,
          ),
          CategoryAvatar(categoryId: categoryId, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  categoryLabel(categoryId),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context)
                            .colorScheme
                            .onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Responsive category card grid: 1 column on phones, 2 on wide.
  Widget _categoryGrid(List<Widget> cards) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 720 ? 2 : 1;
        if (columns == 1) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: cards,
          );
        }
        final rows = <Widget>[];
        for (int i = 0; i < cards.length; i += 2) {
          rows.add(Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: cards[i]),
              if (i + 1 < cards.length)
                Expanded(child: cards[i + 1])
              else
                const Expanded(child: SizedBox()),
            ],
          ));
        }
        return Column(children: rows);
      },
    );
  }

  Widget _categoryCard(
    BuildContext context, {
    required String categoryId,
    required String subtitle,
    required int done,
    required int total,
    required int freeCount,
    required VoidCallback onTap,
  }) {
    final s = AppScope.of(context).s;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CategoryAvatar(categoryId: categoryId),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            categoryLabel(categoryId),
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 18,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right),
                  ],
                ),
                const SizedBox(height: 14),
                ProgressBar(
                  done: done,
                  total: total,
                  color: categoryColor(categoryId),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    ProBadge(free: true),
                    const SizedBox(width: 8),
                    Text(
                      s.tr('အခမဲ့ $freeCount ခု', '$freeCount free'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const Spacer(),
                    Text(
                      '$done / $total',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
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
    final categories =
        groupLessonsByCategory(state.lessons, state.packs);
    final selected = _lessonCategoryId == null
        ? null
        : categories.where((c) => c.id == _lessonCategoryId).firstOrNull;

    if (selected == null) {
      // Category cards first (Smith: tap a category to see lessons).
      return ListView(
        padding: const EdgeInsets.only(bottom: 24),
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
                        Icon(Icons.menu_book_outlined,
                            color:
                                Theme.of(context).colorScheme.primary),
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
                          'category တစ်ခုစီ ၃၀ ခု အခမဲ့၊ ကျန်တာ Pro ပါ',
                          'First 30 lessons of each category are free, the rest are Pro',
                        ),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          _categoryGrid([
            for (final category in categories)
              _categoryCard(
                context,
                categoryId: category.id,
                subtitle: s.tr(
                  'Chapter ${category.chapterCount} ခု · '
                      'သင်ခန်းစာ ${category.lessonCount} ခု',
                  '${category.chapterCount} chapters · '
                      '${category.lessonCount} lessons',
                ),
                done: category.lessons
                    .where((l) => state.lessonDone.contains(l.id))
                    .length,
                total: category.lessonCount,
                freeCount: category.freeCount,
                onTap: () =>
                    setState(() => _lessonCategoryId = category.id),
              ),
          ]),
        ],
      );
    }

    final done = selected.lessons
        .where((l) => state.lessonDone.contains(l.id))
        .length;
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: selected.groups.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return _categoryBackHeader(
            context,
            categoryId: selected.id,
            subtitle: s.tr(
              'သင်ခန်းစာ ${selected.lessonCount} ခု · '
                  'အခမဲ့ ${selected.freeCount} ခု · ပြီးတာ $done ခု',
              '${selected.lessonCount} lessons · '
                  '${selected.freeCount} free · $done done',
            ),
          );
        }
        return _lessonChapterCard(context, selected.groups[index - 1]);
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
                        backgroundColor: categoryColor(
                            lessonCategoryId(group.lessons.first)),
                        child: Text(
                          group.chapterIndex >= 0
                              ? '${group.chapterIndex + 1}'
                              : '?',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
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
                nextLessonInCurriculum(
                  group.lessons[i],
                  state.lessons,
                  state.packs,
                ),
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
    if (state.packs.isEmpty) {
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
    // Category cards first, same as lessons; packs are categories
    // (merged per category by the loader).
    final packs = [...state.packs]..sort((a, b) {
        final r = categoryRank(packCategoryId(a))
            .compareTo(categoryRank(packCategoryId(b)));
        return r != 0
            ? r
            : packCategoryId(a).compareTo(packCategoryId(b));
      });
    final selected = _exerciseCategoryId == null
        ? null
        : packs
            .where((p) => packCategoryId(p) == _exerciseCategoryId)
            .firstOrNull;

    if (selected == null) {
      return ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _header(context),
          _categoryGrid([
            for (final pack in packs)
              _categoryCard(
                context,
                categoryId: packCategoryId(pack),
                subtitle: s.tr(
                  'Chapter ${pack.chapters.length} ခု · '
                      'လေ့ကျင့်ခန်း ${pack.exerciseCount} ခု',
                  '${pack.chapters.length} chapters · '
                      '${pack.exerciseCount} exercises',
                ),
                done: pack.allExercises
                    .where(
                        (e) => state.progress[e.id]?.completed ?? false)
                    .length,
                total: pack.exerciseCount,
                freeCount:
                    pack.allExercises.where((e) => !e.pro).length,
                onTap: () => setState(
                    () => _exerciseCategoryId = packCategoryId(pack)),
              ),
          ]),
        ],
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: selected.chapters.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          final done = selected.allExercises
              .where((e) => state.progress[e.id]?.completed ?? false)
              .length;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _categoryBackHeader(
                context,
                categoryId: packCategoryId(selected),
                subtitle:
                    '${selected.title(state.myanmar)} · $done/${selected.exerciseCount}',
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: ProgressBar(
                  done: done,
                  total: selected.exerciseCount,
                  color: categoryColor(packCategoryId(selected)),
                ),
              ),
            ],
          );
        }
        return _chapterCard(
          context,
          selected.chapters[index - 1],
          index - 1,
          packCategoryId(selected),
        );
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

  Widget _chapterCard(BuildContext context, Chapter chapter, int index,
      String categoryId) {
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
                        backgroundColor: categoryColor(categoryId),
                        child: Text(
                          '${index + 1}',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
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
