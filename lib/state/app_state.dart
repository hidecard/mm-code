import 'dart:convert';
import 'dart:math' show Random;

import 'package:flutter/foundation.dart';

import '../data/content_loader.dart';
import '../data/repository.dart';
import '../domain/editor_settings.dart';
import '../domain/extensions.dart';
import '../domain/licence.dart';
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

  /// Disabled built-in extension ids (v1.4.0 Extensions view).
  /// Persisted as a JSON list under 'disabledExtensions'; empty
  /// means everything enabled. See domain/extensions.dart.
  Set<String> disabledExtensions = {};

  /// Editor settings with a disabled theme swapped for a fallback.
  EditorSettings get effectiveSettings =>
      effectiveEditorSettings(editorSettings, disabledExtensions);

  bool isExtensionEnabled(String id) =>
      extensionEnabled(disabledExtensions, id);

  Future<void> setExtensionEnabled(String id, bool enabled) async {
    if (enabled) {
      disabledExtensions.remove(id);
    } else {
      disabledExtensions.add(id);
    }
    notifyListeners();
    await repo.setSetting(
      'disabledExtensions',
      jsonEncode(disabledExtensions.toList()),
    );
  }
  int timeoutSeconds = 10;
  String? licenceKey;

  /// Stable per-install Device code (persisted random ID). Pro licence
  /// keys are bound to it (1 device = 1 key). Reinstalling generates a
  /// new code, so a key must be re-issued after reinstall.
  String deviceCode = '';
  int streak = 0;
  List<ContentPack> packs = [];

  /// Lessons (content v2); empty when lessons.json is not bundled.
  List<Lesson> lessons = [];

  /// Completed lesson ids, persisted as a JSON list in settings.
  Set<String> lessonDone = {};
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
      final de = await repo.getSetting('disabledExtensions');
      if (de != null && de.isNotEmpty) {
        try {
          final decoded = jsonDecode(de);
          if (decoded is List) {
            disabledExtensions =
                decoded.map((e) => e.toString()).toSet();
          }
        } catch (e) {
          debugPrint('Mm Code: bad disabledExtensions: $e');
        }
      }
      final to = await repo.getSetting('timeoutSeconds');
      if (to != null) timeoutSeconds = int.tryParse(to) ?? timeoutSeconds;
      licenceKey = await repo.getSetting('licenceKey');
      final savedDevice = await repo.getSetting('deviceCode');
      if (savedDevice != null && isValidDeviceCode(savedDevice)) {
        deviceCode = savedDevice;
      } else {
        final random = Random.secure();
        deviceCode = formatDeviceCode(
          List<int>.generate(10, (_) => random.nextInt(256)),
        );
        await repo.setSetting('deviceCode', deviceCode);
      }
      final st = await repo.getSetting('streak');
      if (st != null) streak = int.tryParse(st) ?? 0;
      progress = await repo.allProgress();
      final ld = await repo.getSetting('lessonDone');
      if (ld != null && ld.isNotEmpty) {
        try {
          final decoded = jsonDecode(ld);
          if (decoded is List) {
            lessonDone = decoded.map((e) => e.toString()).toSet();
          }
        } catch (e) {
          debugPrint('Mm Code: bad lessonDone setting: $e');
        }
      }
    } catch (e) {
      debugPrint('Mm Code: could not load settings/progress: $e');
    }
    packs = await loadContentPacks();
    // Free rule (2026-12-25): first 30 lessons of EACH category
    // are free, the rest of the category Pro — overrides the
    // asset free flags so new content slots in automatically.
    lessons = applyFreeLessonRule(await loadLessons(), packs);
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

  String? _proCacheKey;
  bool _proCacheValue = false;

  /// Verdict for the saved key on this device (valid / invalid /
  /// wrongDevice). Old format-only keys are invalid.
  LicenceVerdict get licenceVerdict {
    final key = licenceKey;
    if (key == null || key.isEmpty || deviceCode.isEmpty) {
      return LicenceVerdict.invalid;
    }
    return checkLicenceKey(key, deviceCode: deviceCode);
  }

  /// Pro is active only when the saved key's Ed25519 signature verifies
  /// for this device's Device code (1 device = 1 key). Cached — the
  /// verify runs once per key/device pair, not per build.
  bool get isPro {
    final cacheKey = '${licenceKey ?? ''}|$deviceCode';
    if (_proCacheKey != cacheKey) {
      _proCacheKey = cacheKey;
      _proCacheValue = licenceVerdict == LicenceVerdict.valid;
    }
    return _proCacheValue;
  }

  /// Check a candidate key for this device without saving it.
  LicenceVerdict checkLicence(String key) =>
      checkLicenceKey(key, deviceCode: deviceCode);

  int get lessonsDoneCount =>
      lessons.where((l) => lessonDone.contains(l.id)).length;

  Future<void> setLessonDone(String lessonId, bool done) async {
    if (done) {
      lessonDone.add(lessonId);
    } else {
      lessonDone.remove(lessonId);
    }
    notifyListeners();
    await repo.setSetting('lessonDone', jsonEncode(lessonDone.toList()));
    if (done) await _touchStreak(DateTime.now());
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
