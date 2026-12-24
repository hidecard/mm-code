import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../data/content_loader.dart';
import '../data/repository.dart';
import '../domain/editor_settings.dart';
import '../domain/srs.dart';
import '../l10n/strings.dart';
import '../models/models.dart';

/// Whole-app state: settings, content packs, exercise progress, streak.
class AppState extends ChangeNotifier {
  AppState(this.repo);

  final Repository repo;

  bool myanmar = true;

  /// Legacy editor font size, kept in sync with
  /// [editorSettings.fontSize] (console/exercise text still read
  /// this field).
  double fontSize = 15;

  /// Editor appearance/behaviour (theme, wrap, line numbers, tab
  /// size, auto-save). Persisted as JSON in the settings table
  /// under 'editorSettings'.
  EditorSettings editorSettings = const EditorSettings();
  int timeoutSeconds = 5;
  String? licenceKey;
  int streak = 0;
  List<ContentPack> packs = [];
  Map<String, ExerciseProgress> progress = {};
  bool loaded = false;

  S get s => S(myanmar);

  Future<void> init() async {
    try {
      final mm = await repo.getSetting('myanmar');
      if (mm != null) myanmar = mm != '0';
      final fs = await repo.getSetting('fontSize');
      if (fs != null) fontSize = double.tryParse(fs) ?? fontSize;
      final es = await repo.getSetting('editorSettings');
      if (es != null && es.isNotEmpty) {
        try {
          final decoded = jsonDecode(es);
          if (decoded is Map) {
            editorSettings = EditorSettings.fromMap(
              decoded.map((k, v) => MapEntry(k.toString(), v)),
            );
            // Editor settings are the source of truth once saved.
            fontSize = editorSettings.fontSize;
          }
        } catch (e) {
          debugPrint('Mm Code: bad editorSettings, using defaults: $e');
          editorSettings =
              const EditorSettings().copyWith(fontSize: fontSize);
        }
      } else {
        editorSettings =
            const EditorSettings().copyWith(fontSize: fontSize);
      }
      final to = await repo.getSetting('timeoutSeconds');
      if (to != null) timeoutSeconds = int.tryParse(to) ?? timeoutSeconds;
      licenceKey = await repo.getSetting('licenceKey');
      final st = await repo.getSetting('streak');
      if (st != null) streak = int.tryParse(st) ?? 0;
      progress = await repo.allProgress();
    } catch (e) {
      debugPrint('Mm Code: could not load settings/progress: $e');
    }
    packs = await loadContentPacks();
    loaded = true;
    notifyListeners();
  }

  /// Reload progress/settings after a backup restore.
  Future<void> reloadFromDb() async {
    loaded = false;
    notifyListeners();
    await init();
  }

  Future<void> setMyanmar(bool value) async {
    myanmar = value;
    notifyListeners();
    await repo.setSetting('myanmar', value ? '1' : '0');
  }

  Future<void> setFontSize(double value) async {
    fontSize = value;
    editorSettings = editorSettings.copyWith(fontSize: value);
    notifyListeners();
    await repo.setSetting('fontSize', value.toString());
    await repo.setSetting(
      'editorSettings',
      jsonEncode(editorSettings.toMap()),
    );
  }

  /// Replace the whole editor-settings value (settings screen
  /// passes `state.editorSettings.copyWith(...)`). Keeps the legacy
  /// [fontSize] field in sync.
  Future<void> setEditorSettings(EditorSettings value) async {
    editorSettings = value;
    fontSize = value.fontSize;
    notifyListeners();
    await repo.setSetting(
      'editorSettings',
      jsonEncode(value.toMap()),
    );
    await repo.setSetting('fontSize', value.fontSize.toString());
  }

  Future<void> setTimeout(int seconds) async {
    timeoutSeconds = seconds;
    notifyListeners();
    await repo.setSetting('timeoutSeconds', seconds.toString());
  }

  Future<void> setLicence(String? key) async {
    licenceKey = (key == null || key.isEmpty) ? null : key;
    notifyListeners();
    await repo.setSetting('licenceKey', licenceKey ?? '');
  }

  Exercise? findExercise(String id) {
    for (final pack in packs) {
      for (final chapter in pack.chapters) {
        for (final exercise in chapter.exercises) {
          if (exercise.id == id) return exercise;
        }
      }
    }
    return null;
  }

  /// The exercise after [exercise] in its pack, if any.
  Exercise? nextExercise(Exercise exercise) {
    for (final pack in packs) {
      if (pack.packId != exercise.packId) continue;
      final all = pack.allExercises;
      final index = all.indexWhere((e) => e.id == exercise.id);
      if (index >= 0 && index + 1 < all.length) return all[index + 1];
      return null;
    }
    return null;
  }

  List<Exercise> dueExercises() {
    final now = DateTime.now();
    final due = <Exercise>[];
    for (final entry in progress.entries) {
      final p = entry.value;
      if (p.wrongCount == 0 && p.completed) continue;
      if (!isDue(p.nextReview, now)) continue;
      final exercise = findExercise(entry.key);
      if (exercise != null) due.add(exercise);
    }
    return due;
  }

  int get dueCount => dueExercises().length;

  /// Exercises the learner has got wrong and not yet graduated from SRS.
  List<Exercise> wrongExercises() {
    final result = <Exercise>[];
    for (final entry in progress.entries) {
      final p = entry.value;
      if (p.wrongCount == 0) continue;
      final graduated =
          p.completed && p.srsStage >= kSrsIntervalsDays.length;
      if (graduated) continue;
      final exercise = findExercise(entry.key);
      if (exercise != null) result.add(exercise);
    }
    return result;
  }

  int get completedCount =>
      progress.values.where((p) => p.completed).length;

  int get totalExercises =>
      packs.fold(0, (sum, pack) => sum + pack.exerciseCount);

  Future<void> recordAttempt(Exercise ex, bool correct) async {
    final now = DateTime.now();
    final prev = progress[ex.id] ?? ExerciseProgress(exerciseId: ex.id);
    final ExerciseProgress updated;
    if (correct) {
      final srs = srsAfterCorrect(prev.srsStage, now);
      updated = prev.copyWith(
        completed: true,
        attempts: prev.attempts + 1,
        srsStage: srs.stage,
        nextReview: srs.nextReview,
        lastAttempt: now,
      );
    } else {
      final srs = srsAfterWrong(now);
      updated = prev.copyWith(
        attempts: prev.attempts + 1,
        wrongCount: prev.wrongCount + 1,
        srsStage: srs.stage,
        nextReview: srs.nextReview,
        lastAttempt: now,
      );
    }
    progress[ex.id] = updated;
    await repo.upsertProgress(updated);
    await _touchStreak(now);
    notifyListeners();
  }

  Future<void> _touchStreak(DateTime now) async {
    String dayKey(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final today = dayKey(now);
    final last = await repo.getSetting('lastStudyDate');
    if (last == today) return;
    final yesterday = dayKey(now.subtract(const Duration(days: 1)));
    streak = (last == yesterday) ? streak + 1 : 1;
    await repo.setSetting('lastStudyDate', today);
    await repo.setSetting('streak', streak.toString());
  }
}
