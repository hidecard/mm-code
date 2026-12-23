import 'package:flutter/material.dart';

import '../app.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import 'exercise_screen.dart';
import 'wrong_book_screen.dart';

class LearnScreen extends StatelessWidget {
  const LearnScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(s.learn)),
      body: ListView(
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
          for (final pack in state.packs) ...[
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
            for (final chapter in pack.chapters)
              ExpansionTile(
                title: Text(chapter.title(state.myanmar)),
                subtitle: Text(
                  '${chapter.exercises.where((e) => state.progress[e.id]?.completed ?? false).length}'
                  ' / ${chapter.exercises.length}',
                ),
                children: [
                  for (final exercise in chapter.exercises)
                    _exerciseTile(context, exercise),
                ],
              ),
          ],
          if (state.packs.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: EmptyState(
                icon: Icons.menu_book_outlined,
                text: s.tr(
                  'လေ့ကျင့်ခန်း pack မရှိသေးပါ',
                  'No exercise packs yet',
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _exerciseTile(BuildContext context, Exercise exercise) {
    final state = AppScope.of(context);
    final progress = state.progress[exercise.id];
    final done = progress?.completed ?? false;
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: Icon(
        done ? Icons.check_circle : Icons.circle_outlined,
        color: done ? scheme.primary : scheme.onSurfaceVariant,
      ),
      title: Text(exercise.title(state.myanmar)),
      subtitle: Row(
        children: [
          Text(exercise.type.id),
          const SizedBox(width: 12),
          DifficultyDots(difficulty: exercise.difficulty),
          if ((progress?.wrongCount ?? 0) > 0) ...[
            const SizedBox(width: 12),
            Icon(Icons.bookmark_outline,
                size: 16, color: scheme.error),
          ],
        ],
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ExerciseScreen(exercise: exercise),
          ),
        );
      },
    );
  }
}
