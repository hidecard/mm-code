import 'package:flutter/material.dart';

import '../app.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import 'exercise_screen.dart';

class WrongBookScreen extends StatelessWidget {
  const WrongBookScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final due = state.dueExercises();
    final dueIds = due.map((e) => e.id).toSet();
    final wrong = state
        .wrongExercises()
        .where((e) => !dueIds.contains(e.id))
        .toList();

    return Scaffold(
      appBar: AppBar(title: Text(s.wrongBook)),
      body: (due.isEmpty && wrong.isEmpty)
          ? EmptyState(icon: Icons.menu_book_outlined, text: s.emptyWrongBook)
          : ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                if (due.isNotEmpty) ...[
                  SectionHeader(text: '${s.dueReviews} (${due.length})'),
                  for (final exercise in due)
                    _tile(context, exercise, due: true),
                ],
                if (wrong.isNotEmpty) ...[
                  SectionHeader(
                    text: '${s.wrongExercises} (${wrong.length})',
                  ),
                  for (final exercise in wrong)
                    _tile(context, exercise, due: false),
                ],
              ],
            ),
    );
  }

  Widget _tile(
    BuildContext context,
    Exercise exercise, {
    required bool due,
  }) {
    final state = AppScope.of(context);
    final s = state.s;
    final progress = state.progress[exercise.id];
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: Icon(
        due ? Icons.schedule_outlined : Icons.bookmark_outline,
        color: due ? scheme.primary : scheme.error,
      ),
      title: Text(exercise.title(state.myanmar)),
      subtitle: Text(
        '${exercise.language.label} • ${exercise.type.id} • '
        '${s.tr('မှားခဲ့တာ', 'wrong')} ${progress?.wrongCount ?? 0} '
        '${s.tr('ကြိမ်', 'times')}',
      ),
      trailing: DifficultyDots(difficulty: exercise.difficulty),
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
