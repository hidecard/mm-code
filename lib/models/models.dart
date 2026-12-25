import 'dart:convert';

enum CodeLanguage { python, javascript, html, sql, react, vue, vite }

extension CodeLanguageX on CodeLanguage {
  String get id {
    switch (this) {
      case CodeLanguage.python:
        return 'python';
      case CodeLanguage.javascript:
        return 'javascript';
      case CodeLanguage.html:
        return 'html';
      case CodeLanguage.sql:
        return 'sql';
      case CodeLanguage.react:
        return 'react';
      case CodeLanguage.vue:
        return 'vue';
      case CodeLanguage.vite:
        return 'vite';
    }
  }

  String get label {
    switch (this) {
      case CodeLanguage.python:
        return 'Python';
      case CodeLanguage.javascript:
        return 'JavaScript';
      case CodeLanguage.html:
        return 'HTML/CSS';
      case CodeLanguage.sql:
        return 'SQL';
      case CodeLanguage.react:
        return 'React';
      case CodeLanguage.vue:
        return 'Vue';
      case CodeLanguage.vite:
        return 'Vite';
    }
  }

  String get fileExtension {
    switch (this) {
      case CodeLanguage.python:
        return 'py';
      case CodeLanguage.javascript:
        return 'js';
      case CodeLanguage.html:
        return 'html';
      case CodeLanguage.sql:
        return 'sql';
      case CodeLanguage.react:
      case CodeLanguage.vite:
        return 'jsx';
      case CodeLanguage.vue:
        return 'vue';
    }
  }

  /// Default file name used inside a project for this language.
  String get mainFileName {
    switch (this) {
      case CodeLanguage.python:
        return 'main.py';
      case CodeLanguage.javascript:
        return 'main.js';
      case CodeLanguage.html:
        return 'index.html';
      case CodeLanguage.sql:
        return 'query.sql';
      case CodeLanguage.react:
        return 'src/App.jsx';
      case CodeLanguage.vue:
        return 'src/App.vue';
      case CodeLanguage.vite:
        // Vite template: preview runs src/App.jsx through the React
        // pipeline (no dev server on phone — labelled honestly).
        return 'src/App.jsx';
    }
  }
}

/// The editor pages (six tabs: main.py / main.js / index.html /
/// style.css / script.js / query.sql). Unlike [CodeLanguage] (project/exercise
/// kind, where HTML+CSS+JS are one web project), the editor treats
/// HTML, CSS and JavaScript as separate languages with strictly
/// separate syntax highlighting and autocomplete (Smith, 2026-12-24:
/// "Html ဆို Html နဲ့ဆိုင်တာပြပါ css ဆို css နဲ့ဆိုင်တာပြပါ").
enum EditorLanguage { python, javascript, html, css, webJavascript, sql, react, vue }

extension EditorLanguageX on EditorLanguage {
  String get label {
    switch (this) {
      case EditorLanguage.python:
        return 'Python';
      case EditorLanguage.javascript:
      case EditorLanguage.webJavascript:
        return 'JavaScript';
      case EditorLanguage.html:
        return 'HTML';
      case EditorLanguage.css:
        return 'CSS';
      case EditorLanguage.sql:
        return 'SQL';
      case EditorLanguage.react:
        return 'React';
      case EditorLanguage.vue:
        return 'Vue';
    }
  }

  String get fileExtension {
    switch (this) {
      case EditorLanguage.python:
        return 'py';
      case EditorLanguage.javascript:
      case EditorLanguage.webJavascript:
        return 'js';
      case EditorLanguage.html:
        return 'html';
      case EditorLanguage.css:
        return 'css';
      case EditorLanguage.sql:
        return 'sql';
      case EditorLanguage.react:
        return 'jsx';
      case EditorLanguage.vue:
        return 'vue';
    }
  }

  /// VS Code-style tab file name for this page.
  String get fileName {
    switch (this) {
      case EditorLanguage.python:
        return 'main.py';
      case EditorLanguage.javascript:
        return 'main.js';
      case EditorLanguage.webJavascript:
        return 'script.js';
      case EditorLanguage.html:
        return 'index.html';
      case EditorLanguage.css:
        return 'style.css';
      case EditorLanguage.sql:
        return 'query.sql';
      case EditorLanguage.react:
        return 'App.jsx';
      case EditorLanguage.vue:
        return 'App.vue';
    }
  }

  /// Project kind this page saves as. HTML/CSS/script.js pages are
  /// part of the web (HTML) project; the main.js JavaScript page
  /// runs standalone. They are separate files/controllers: the
  /// main.js starter calls prompt() as a teaching example and must
  /// never leak into the web preview's script.js (Smith,
  /// 2026-12-24: native prompt dialog over a blank HTML project).
  CodeLanguage get codeLanguage {
    switch (this) {
      case EditorLanguage.python:
        return CodeLanguage.python;
      case EditorLanguage.javascript:
        return CodeLanguage.javascript;
      case EditorLanguage.html:
      case EditorLanguage.css:
      case EditorLanguage.webJavascript:
        return CodeLanguage.html;
      case EditorLanguage.sql:
        return CodeLanguage.sql;
      case EditorLanguage.react:
        return CodeLanguage.react;
      case EditorLanguage.vue:
        return CodeLanguage.vue;
    }
  }
}

extension CodeLanguageEditorX on CodeLanguage {
  EditorLanguage get editorLanguage {
    switch (this) {
      case CodeLanguage.python:
        return EditorLanguage.python;
      case CodeLanguage.javascript:
        return EditorLanguage.javascript;
      case CodeLanguage.html:
        return EditorLanguage.html;
      case CodeLanguage.sql:
        return EditorLanguage.sql;
      case CodeLanguage.react:
      case CodeLanguage.vite:
        return EditorLanguage.react;
      case CodeLanguage.vue:
        return EditorLanguage.vue;
    }
  }
}

/// Editor language for a file name, by extension. Unknown -> Python.
EditorLanguage editorLanguageForFile(String fileName) {
  final String ext = fileName.contains('.')
      ? fileName.split('.').last.toLowerCase()
      : '';
  switch (ext) {
    case 'js':
      return EditorLanguage.javascript;
    case 'html':
    case 'htm':
      return EditorLanguage.html;
    case 'css':
      return EditorLanguage.css;
    case 'sql':
      return EditorLanguage.sql;
    case 'jsx':
    case 'tsx':
      return EditorLanguage.react;
    case 'vue':
      return EditorLanguage.vue;
    case 'py':
    default:
      return EditorLanguage.python;
  }
}

CodeLanguage languageFromId(String id) {
  switch (id.trim().toLowerCase()) {
    case 'javascript':
    case 'js':
      return CodeLanguage.javascript;
    case 'html':
    case 'html/css':
    case 'css':
      return CodeLanguage.html;
    case 'sql':
    case 'mysql':
      return CodeLanguage.sql;
    case 'react':
    case 'jsx':
      return CodeLanguage.react;
    case 'vue':
      return CodeLanguage.vue;
    case 'vite':
      return CodeLanguage.vite;
    case 'python':
    case 'py':
    default:
      return CodeLanguage.python;
  }
}

enum ExerciseType { predict, fix, fill, function, project }

ExerciseType exerciseTypeFromId(String id) {
  switch (id.trim().toLowerCase()) {
    case 'predict':
      return ExerciseType.predict;
    case 'fill':
      return ExerciseType.fill;
    case 'function':
      return ExerciseType.function;
    case 'project':
      return ExerciseType.project;
    case 'fix':
    default:
      return ExerciseType.fix;
  }
}

extension ExerciseTypeX on ExerciseType {
  String get id => name;
}

class ExerciseTest {
  final String name;
  final String code;
  final String expectedOutput;
  final List<String> stdin;

  const ExerciseTest({
    required this.name,
    required this.code,
    required this.expectedOutput,
    this.stdin = const [],
  });

  factory ExerciseTest.fromJson(Map<String, dynamic> json) {
    return ExerciseTest(
      name: (json['name'] as String?) ?? '',
      code: (json['code'] as String?) ?? '',
      expectedOutput: (json['expectedOutput'] as String?) ?? '',
      stdin: _stringList(json['stdin']),
    );
  }
}

List<String> _stringList(Object? value) {
  if (value is List) {
    return value.map((e) => e.toString()).toList();
  }
  return const [];
}

class Exercise {
  final String id;
  final ExerciseType type;
  final String titleMm;
  final String titleEn;
  final String promptMm;
  final String promptEn;
  final String starterCode;
  final String solutionCode;
  final String expectedOutput;
  final List<String> stdin;
  final List<ExerciseTest> tests;
  final List<String> hintsMm;
  final String lessonUrl;
  final int difficulty;
  final CodeLanguage language;
  final String packId;
  final String chapterId;

  /// SQL only: sample database id ('shop' | 'students').
  final String? db;

  /// SQL only: verification query run after the learner's statement
  /// (for INSERT/UPDATE/DELETE exercises); its result table is compared
  /// to [expectedOutput].
  final String? verifySql;

  /// HTML only: fragments that must appear in the learner's code.
  final List<String> htmlRequired;

  /// HTML only: fragments that must not appear in the learner's code.
  final List<String> htmlForbidden;

  /// Content-authoring category (e.g. 'predict-output', 'fix-bug').
  final String? contentType;

  /// Pro-gated exercise (content v2: explicit `"pro": true` or
  /// `"free": false` in the pack JSON). Exercises without the flag
  /// stay free — positional gating is NOT applied, so the original
  /// 460 exercises never lock retroactively.
  final bool pro;

  const Exercise({
    required this.id,
    required this.type,
    required this.titleMm,
    required this.titleEn,
    required this.promptMm,
    required this.promptEn,
    required this.starterCode,
    required this.solutionCode,
    required this.expectedOutput,
    required this.stdin,
    required this.tests,
    required this.hintsMm,
    required this.lessonUrl,
    required this.difficulty,
    required this.language,
    required this.packId,
    required this.chapterId,
    this.db,
    this.verifySql,
    this.htmlRequired = const [],
    this.htmlForbidden = const [],
    this.contentType,
    this.pro = false,
  });

  factory Exercise.fromJson(
    Map<String, dynamic> json, {
    required CodeLanguage language,
    required String packId,
    required String chapterId,
  }) {
    final rawTests = json['tests'];
    return Exercise(
      id: (json['id'] as String?) ?? '',
      type: exerciseTypeFromId((json['type'] as String?) ?? 'fix'),
      titleMm: (json['titleMm'] as String?) ?? '',
      titleEn: (json['titleEn'] as String?) ?? '',
      promptMm: (json['promptMm'] as String?) ?? '',
      promptEn: (json['promptEn'] as String?) ?? '',
      starterCode: (json['starterCode'] as String?) ?? '',
      solutionCode: (json['solutionCode'] as String?) ?? '',
      expectedOutput: (json['expectedOutput'] as String?) ?? '',
      stdin: _stringList(json['stdin']),
      tests: rawTests is List
          ? rawTests
              .whereType<Map<String, dynamic>>()
              .map(ExerciseTest.fromJson)
              .toList()
          : const [],
      hintsMm: _stringList(json['hintsMm']),
      lessonUrl: (json['lessonUrl'] as String?) ?? '',
      difficulty: (json['difficulty'] as num?)?.toInt() ?? 1,
      language: language,
      packId: packId,
      chapterId: chapterId,
      db: json['db'] as String?,
      verifySql: json['verifySql'] as String?,
      htmlRequired: _stringList(json['htmlRequired']),
      htmlForbidden: _stringList(json['htmlForbidden']),
      contentType: json['contentType'] as String?,
      pro: json['pro'] == true || json['free'] == false,
    );
  }

  String title(bool mm) =>
      (!mm && titleEn.isNotEmpty) ? titleEn : titleMm;

  String prompt(bool mm) =>
      (!mm && promptEn.isNotEmpty) ? promptEn : promptMm;
}

class Chapter {
  final String id;
  final String titleMm;
  final String titleEn;
  final List<Exercise> exercises;

  const Chapter({
    required this.id,
    required this.titleMm,
    required this.titleEn,
    required this.exercises,
  });

  factory Chapter.fromJson(
    Map<String, dynamic> json, {
    required CodeLanguage language,
    required String packId,
  }) {
    final chapterId = (json['id'] as String?) ?? '';
    final raw = json['exercises'];
    return Chapter(
      id: chapterId,
      titleMm: (json['titleMm'] as String?) ?? '',
      titleEn: (json['titleEn'] as String?) ?? '',
      exercises: raw is List
          ? raw
              .whereType<Map<String, dynamic>>()
              .map((e) => Exercise.fromJson(
                    e,
                    language: language,
                    packId: packId,
                    chapterId: chapterId,
                  ))
              .toList()
          : const [],
    );
  }

  String title(bool mm) =>
      (!mm && titleEn.isNotEmpty) ? titleEn : titleMm;
}

class ContentPack {
  final String packId;
  final CodeLanguage language;

  /// Raw `language` string from the pack JSON. Lets future packs
  /// (react / vue / vite) keep their own category even though
  /// [language] only knows python/javascript/html/sql.
  final String languageRaw;
  final String titleMm;
  final String titleEn;
  final int version;
  final List<Chapter> chapters;

  const ContentPack({
    required this.packId,
    required this.language,
    this.languageRaw = '',
    required this.titleMm,
    required this.titleEn,
    required this.version,
    required this.chapters,
  });

  factory ContentPack.fromJson(Map<String, dynamic> json) {
    final packId = (json['packId'] as String?) ?? '';
    final language = languageFromId((json['language'] as String?) ?? 'python');
    final raw = json['chapters'];
    return ContentPack(
      packId: packId,
      language: language,
      languageRaw: (json['language'] ?? '').toString(),
      titleMm: (json['titleMm'] as String?) ?? '',
      titleEn: (json['titleEn'] as String?) ?? '',
      version: (json['version'] as num?)?.toInt() ?? 1,
      chapters: raw is List
          ? raw
              .whereType<Map<String, dynamic>>()
              .map((c) =>
                  Chapter.fromJson(c, language: language, packId: packId))
              .toList()
          : const [],
    );
  }

  String title(bool mm) =>
      (!mm && titleEn.isNotEmpty) ? titleEn : titleMm;

  int get exerciseCount =>
      chapters.fold(0, (sum, c) => sum + c.exercises.length);

  List<Exercise> get allExercises =>
      chapters.expand((c) => c.exercises).toList();
}

class Project {
  final int? id;
  final String name;
  final CodeLanguage language;

  /// File name -> file content. HTML projects use
  /// index.html / style.css / script.js; others a single main file.
  final Map<String, String> files;
  final DateTime updatedAt;

  const Project({
    this.id,
    required this.name,
    required this.language,
    required this.files,
    required this.updatedAt,
  });

  String get mainCode {
    if (files.isEmpty) return '';
    final main = language.mainFileName;
    if (files.containsKey(main)) return files[main]!;
    return files.values.first;
  }

  Project copyWith({
    int? id,
    String? name,
    CodeLanguage? language,
    Map<String, String>? files,
    DateTime? updatedAt,
  }) {
    return Project(
      id: id ?? this.id,
      name: name ?? this.name,
      language: language ?? this.language,
      files: files ?? this.files,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      if (id != null) 'id': id,
      'name': name,
      'language': language.id,
      'files_json': jsonEncode(files),
      'updated_at': updatedAt.millisecondsSinceEpoch,
    };
  }

  factory Project.fromMap(Map<String, Object?> map) {
    Map<String, String> files = {};
    final raw = map['files_json'];
    if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          files = decoded.map(
            (k, v) => MapEntry(k.toString(), v.toString()),
          );
        }
      } catch (_) {
        files = {};
      }
    }
    return Project(
      id: (map['id'] as num?)?.toInt(),
      name: (map['name'] as String?) ?? '',
      language: languageFromId((map['language'] as String?) ?? 'python'),
      files: files,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        (map['updated_at'] as num?)?.toInt() ?? 0,
      ),
    );
  }
}

class ExerciseProgress {
  final String exerciseId;
  final bool completed;
  final int attempts;
  final int wrongCount;
  final int srsStage;
  final DateTime? nextReview;
  final DateTime? lastAttempt;

  const ExerciseProgress({
    required this.exerciseId,
    this.completed = false,
    this.attempts = 0,
    this.wrongCount = 0,
    this.srsStage = 0,
    this.nextReview,
    this.lastAttempt,
  });

  ExerciseProgress copyWith({
    bool? completed,
    int? attempts,
    int? wrongCount,
    int? srsStage,
    DateTime? nextReview,
    DateTime? lastAttempt,
  }) {
    return ExerciseProgress(
      exerciseId: exerciseId,
      completed: completed ?? this.completed,
      attempts: attempts ?? this.attempts,
      wrongCount: wrongCount ?? this.wrongCount,
      srsStage: srsStage ?? this.srsStage,
      nextReview: nextReview ?? this.nextReview,
      lastAttempt: lastAttempt ?? this.lastAttempt,
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      'exercise_id': exerciseId,
      'completed': completed ? 1 : 0,
      'attempts': attempts,
      'wrong_count': wrongCount,
      'srs_stage': srsStage,
      'next_review': nextReview?.millisecondsSinceEpoch,
      'last_attempt': lastAttempt?.millisecondsSinceEpoch,
    };
  }

  factory ExerciseProgress.fromMap(Map<String, Object?> map) {
    DateTime? parseDate(Object? v) {
      final ms = (v as num?)?.toInt();
      if (ms == null) return null;
      return DateTime.fromMillisecondsSinceEpoch(ms);
    }

    return ExerciseProgress(
      exerciseId: (map['exercise_id'] as String?) ?? '',
      completed: ((map['completed'] as num?)?.toInt() ?? 0) != 0,
      attempts: (map['attempts'] as num?)?.toInt() ?? 0,
      wrongCount: (map['wrong_count'] as num?)?.toInt() ?? 0,
      srsStage: (map['srs_stage'] as num?)?.toInt() ?? 0,
      nextReview: parseDate(map['next_review']),
      lastAttempt: parseDate(map['last_attempt']),
    );
  }
}

// ---------------------------------------------------------------------------
// Lessons (content v2, v1.2.0; gating updated 2026-12-25): the
// first 30 lessons in EACH category are free, the rest are Pro
// (Smith: "Lesson တေက category တစ်ခုစီကို 30 free ပါ").
// The asset free flags are overridden by
// [applyFreeLessonRule] so new lessons slot in automatically. Delivered as assets/content/lessons.json:
// {"lessons":[{"id":"py-ch01-l1","language":"python",
//   "chapterId":"python-01-variables","order":1,"title":"...",
//   "free":true,"sections":[{"heading":"...","body":"..."}],
//   "example":{"code":"...","note":"..."},"mistake":"...",
//   "checkpoint":{"question":"...","answer":"..."}}]}
// The parser is tolerant: bare list or {"lessons":[...]}, title or
// titleMm, section heading/title + body/text, example/checkpoint
// missing or partial — a malformed lesson is skipped, never a crash.
// ---------------------------------------------------------------------------

class LessonSection {
  final String heading;
  final String body;
  const LessonSection({required this.heading, required this.body});

  factory LessonSection.fromJson(Map<String, dynamic> json) {
    return LessonSection(
      heading: (json['heading'] ?? json['title'] ?? '').toString(),
      body: (json['body'] ?? json['text'] ?? '').toString(),
    );
  }
}

class Lesson {
  final String id;
  final CodeLanguage language;

  /// Raw `language` string from lessons.json (react/vue/vite keep
  /// their own category; see [lessonCategoryId]).
  final String languageRaw;
  final String chapterId;

  /// Chapter display title carried by the lesson itself, for
  /// chapters that have no exercise pack chapter (new lesson-only
  /// chapters). Empty when the pack provides the title.
  final String chapterTitleMm;
  final int order;
  final String title;
  final bool free;
  final List<LessonSection> sections;
  final String exampleCode;
  final String exampleNote;
  final String mistake;
  final String checkpointQuestion;
  final String checkpointAnswer;

  const Lesson({
    required this.id,
    required this.language,
    this.languageRaw = '',
    required this.chapterId,
    this.chapterTitleMm = '',
    required this.order,
    required this.title,
    required this.free,
    this.sections = const [],
    this.exampleCode = '',
    this.exampleNote = '',
    this.mistake = '',
    this.checkpointQuestion = '',
    this.checkpointAnswer = '',
  });

  bool get pro => !free;

  Lesson copyWith({bool? free}) {
    return Lesson(
      id: id,
      language: language,
      languageRaw: languageRaw,
      chapterId: chapterId,
      chapterTitleMm: chapterTitleMm,
      order: order,
      title: title,
      free: free ?? this.free,
      sections: sections,
      exampleCode: exampleCode,
      exampleNote: exampleNote,
      mistake: mistake,
      checkpointQuestion: checkpointQuestion,
      checkpointAnswer: checkpointAnswer,
    );
  }

  factory Lesson.fromJson(Map<String, dynamic> json) {
    final order = (json['order'] as num?)?.toInt() ?? 1;
    // Explicit free/pro flag wins; missing flag falls back to the
    // content rule (first lesson of a chapter free, rest Pro).
    final bool free = json['free'] is bool
        ? json['free'] as bool
        : (json['pro'] is bool ? !(json['pro'] as bool) : order <= 1);
    final rawSections = json['sections'];
    final example = json['example'];
    final checkpoint = json['checkpoint'];
    return Lesson(
      id: (json['id'] ?? '').toString(),
      language: languageFromId((json['language'] ?? 'python').toString()),
      languageRaw: (json['language'] ?? '').toString(),
      chapterId: (json['chapterId'] ?? '').toString(),
      chapterTitleMm: (json['chapterTitleMm'] ?? '').toString(),
      order: order,
      title: (json['title'] ?? json['titleMm'] ?? json['titleEn'] ?? '')
          .toString(),
      free: free,
      sections: rawSections is List
          ? rawSections
              .whereType<Map<String, dynamic>>()
              .map(LessonSection.fromJson)
              .toList()
          : const [],
      exampleCode: example is Map
          ? (example['code'] ?? '').toString()
          : (example ?? '').toString(),
      exampleNote:
          example is Map ? (example['note'] ?? '').toString() : '',
      mistake: (json['mistake'] ?? '').toString(),
      checkpointQuestion: checkpoint is Map
          ? (checkpoint['question'] ?? '').toString()
          : '',
      checkpointAnswer:
          checkpoint is Map ? (checkpoint['answer'] ?? '').toString() : '',
    );
  }
}

/// Parse decoded lessons.json (map with 'lessons' or a bare list).
/// Lessons without an id are dropped; duplicates keep the first.
List<Lesson> parseLessons(Object? decoded) {
  final raw = decoded is Map
      ? decoded['lessons']
      : (decoded is List ? decoded : null);
  if (raw is! List) return const [];
  final seen = <String>{};
  final lessons = <Lesson>[];
  for (final item in raw.whereType<Map<String, dynamic>>()) {
    final lesson = Lesson.fromJson(item);
    if (lesson.id.isEmpty || !seen.add(lesson.id)) continue;
    lessons.add(lesson);
  }
  return lessons;
}

/// Pro gating: free content always opens; Pro content needs an
/// active licence. Licence validation stays format-only
/// (domain/licence.dart) — no new licence system.
bool canOpenLesson(Lesson lesson, {required bool isPro}) =>
    lesson.free || isPro;

bool canOpenExercise(Exercise exercise, {required bool isPro}) =>
    !exercise.pro || isPro;

/// How many lessons are free per category (Smith, 2026-12-25):
/// the first 30 lessons of EACH category (python, javascript,
/// html, sql, react, vue, vite) in that category's curriculum
/// order are free; lessons after that in the category are Pro.
/// Categories with 30 or fewer lessons are fully free.
const int kFreeLessonCount = 30;

/// Category ids in curriculum order. Unknown future categories sort
/// after these, alphabetically.
const List<String> kCategoryOrder = [
  'python',
  'javascript',
  'html',
  'sql',
  'react',
  'vue',
  'vite',
];

int categoryRank(String categoryId) {
  final i = kCategoryOrder.indexOf(categoryId);
  return i < 0 ? kCategoryOrder.length : i;
}

/// Normalize a raw language/category string to a category id.
/// Aliases fold into the four built-in categories; react/vue/vite
/// (and anything else) keep their own id so their content gets its
/// own category card when it arrives.
String normalizeCategoryId(String raw, CodeLanguage fallback) {
  switch (raw.trim().toLowerCase()) {
    case '':
      return fallback.id;
    case 'python':
    case 'py':
      return 'python';
    case 'javascript':
    case 'js':
      return 'javascript';
    case 'html':
    case 'html/css':
    case 'css':
      return 'html';
    case 'sql':
    case 'mysql':
      return 'sql';
    default:
      return raw.trim().toLowerCase();
  }
}

String lessonCategoryId(Lesson lesson) {
  // A chapter-id prefix like "react-01-..." also identifies the
  // category, in case a future lesson omits the language field.
  final fromChapter = lesson.chapterId.split('-').first;
  if (kCategoryOrder.contains(fromChapter) &&
      fromChapter != lesson.language.id) {
    return fromChapter;
  }
  return normalizeCategoryId(lesson.languageRaw, lesson.language);
}

String packCategoryId(ContentPack pack) =>
    normalizeCategoryId(pack.languageRaw, pack.language);

String categoryLabel(String categoryId) {
  switch (categoryId) {
    case 'python':
      return 'Python';
    case 'javascript':
      return 'JavaScript';
    case 'html':
      return 'HTML/CSS';
    case 'sql':
      return 'SQL';
    case 'react':
      return 'React';
    case 'vue':
      return 'Vue';
    case 'vite':
      return 'Vite';
    default:
      if (categoryId.isEmpty) return categoryId;
      return categoryId[0].toUpperCase() + categoryId.substring(1);
  }
}

/// Lessons in curriculum order: pack/chapter order (python, then
/// javascript, html, sql, then any new packs in loader order),
/// lessons sorted by order inside each chapter; lessons whose
/// chapter matches no pack chapter come last (grouped by chapter).
List<Lesson> lessonsInCurriculumOrder(
  List<Lesson> lessons,
  List<ContentPack> packs,
) {
  return [
    for (final group in groupLessonsByChapter(lessons, packs))
      ...group.lessons,
  ];
}

/// Apply the free rule: the first [freeCount] lessons of EACH
/// category, in that category's curriculum order (chapter order,
/// then lesson order inside the chapter), are free; the rest of
/// the category is Pro — regardless of the free flags stored in
/// lessons.json. Returns lessons in the original list order with
/// corrected flags, so callers can keep using their existing list.
List<Lesson> applyFreeLessonRule(
  List<Lesson> lessons,
  List<ContentPack> packs, {
  int freeCount = kFreeLessonCount,
}) {
  final ordered = lessonsInCurriculumOrder(lessons, packs);
  final seenPerCategory = <String, int>{};
  final freeIds = <String>{};
  for (final lesson in ordered) {
    final category = lessonCategoryId(lesson);
    final seen = seenPerCategory[category] ?? 0;
    if (seen < freeCount) freeIds.add(lesson.id);
    seenPerCategory[category] = seen + 1;
  }
  return [
    for (final lesson in lessons)
      lesson.copyWith(free: freeIds.contains(lesson.id)),
  ];
}

/// The lesson after [lesson] in curriculum order, or null at the end.
Lesson? nextLessonInCurriculum(
  Lesson lesson,
  List<Lesson> lessons,
  List<ContentPack> packs,
) {
  final ordered = lessonsInCurriculumOrder(lessons, packs);
  final index = ordered.indexWhere((l) => l.id == lesson.id);
  if (index < 0 || index + 1 >= ordered.length) return null;
  return ordered[index + 1];
}

/// One Learn-tab category card's data: a language/framework with
/// its chapter groups, lesson count and free count.
class LessonCategory {
  final String id;
  final List<LessonChapterGroup> groups;

  const LessonCategory({required this.id, required this.groups});

  String get label => categoryLabel(id);
  int get chapterCount => groups.length;
  int get lessonCount =>
      groups.fold(0, (sum, g) => sum + g.lessons.length);
  int get freeCount => groups.fold(
        0,
        (sum, g) => sum + g.lessons.where((l) => l.free).length,
      );
  List<Lesson> get lessons => [for (final g in groups) ...g.lessons];
}

/// Group chapter groups into categories (Python / JavaScript /
/// HTML-CSS / SQL / React / Vue / Vite / ...), in curriculum order.
/// Chapters keep their pack order inside a category.
List<LessonCategory> groupLessonsByCategory(
  List<Lesson> lessons,
  List<ContentPack> packs,
) {
  final byCategory = <String, List<LessonChapterGroup>>{};
  for (final group in groupLessonsByChapter(lessons, packs)) {
    if (group.lessons.isEmpty) continue;
    final id = lessonCategoryId(group.lessons.first);
    byCategory.putIfAbsent(id, () => []).add(group);
  }
  final ids = byCategory.keys.toList()
    ..sort((a, b) {
      final r = categoryRank(a).compareTo(categoryRank(b));
      return r != 0 ? r : a.compareTo(b);
    });
  return [
    for (final id in ids) LessonCategory(id: id, groups: byCategory[id]!),
  ];
}

/// AtuThin course page per language (verified URLs, content v1).
String atuthinUrlFor(CodeLanguage language) {
  switch (language) {
    case CodeLanguage.python:
      return 'https://www.atuthin.com/python';
    case CodeLanguage.javascript:
      return 'https://www.atuthin.com/js';
    case CodeLanguage.html:
      return 'https://www.atuthin.com/html';
    case CodeLanguage.sql:
      return 'https://www.atuthin.com/mysql';
    case CodeLanguage.react:
    case CodeLanguage.vite:
      // Verified 2026-12-24: atuthin.com/react exists (83 lessons,
      // incl. Vite project lessons). atuthin.com/vue is 404, so Vue
      // gets no link rather than a dead one.
      return 'https://www.atuthin.com/react';
    case CodeLanguage.vue:
      return '';
  }
}

class LessonChapterGroup {
  final CodeLanguage language;
  final String chapterId;
  final String chapterTitleMm;
  final String chapterTitleEn;
  final int chapterIndex; // 0-based within its pack, -1 if unknown
  final List<Lesson> lessons;

  const LessonChapterGroup({
    required this.language,
    required this.chapterId,
    required this.chapterTitleMm,
    required this.chapterTitleEn,
    required this.chapterIndex,
    required this.lessons,
  });

  String chapterTitle(bool mm) =>
      (!mm && chapterTitleEn.isNotEmpty) ? chapterTitleEn : chapterTitleMm;
}

/// Group lessons by chapter in curriculum order: category order,
/// then chapterId (chapter ids carry their number, e.g.
/// "react-02-..." before "react-10-..."). Pack chapter order alone
/// is NOT curriculum order — exercise packs only carry some
/// chapters, so sorting by pack position would pull later
/// chapters (react-06..09) ahead of lesson-only ones (react-02..05)
/// and the free-30 rule would free the wrong lessons. Lessons
/// whose chapterId matches no pack chapter are grouped by
/// chapterId with their carried title, never dropped.
List<LessonChapterGroup> groupLessonsByChapter(
  List<Lesson> lessons,
  List<ContentPack> packs,
) {
  final groups = <LessonChapterGroup>[];
  final used = <String>{};
  for (final pack in packs) {
    for (int c = 0; c < pack.chapters.length; c++) {
      final chapter = pack.chapters[c];
      final inChapter = lessons
          .where((l) => l.chapterId == chapter.id)
          .toList()
        ..sort((a, b) => a.order.compareTo(b.order));
      if (inChapter.isEmpty) continue;
      used.addAll(inChapter.map((l) => l.id));
      groups.add(LessonChapterGroup(
        language: pack.language,
        chapterId: chapter.id,
        chapterTitleMm: chapter.titleMm,
        chapterTitleEn: chapter.titleEn,
        chapterIndex: c,
        lessons: inChapter,
      ));
    }
  }
  final rest = lessons.where((l) => !used.contains(l.id)).toList();
  final restByChapter = <String, List<Lesson>>{};
  for (final lesson in rest) {
    restByChapter.putIfAbsent(lesson.chapterId, () => []).add(lesson);
  }
  final restEntries = restByChapter.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  for (final entry in restEntries) {
    final sorted = entry.value
      ..sort((a, b) => a.order.compareTo(b.order));
    final carriedTitle = sorted
        .map((l) => l.chapterTitleMm)
        .firstWhere((t) => t.isNotEmpty, orElse: () => entry.key);
    groups.add(LessonChapterGroup(
      language: sorted.first.language,
      chapterId: entry.key,
      chapterTitleMm: carriedTitle,
      chapterTitleEn: carriedTitle,
      chapterIndex: -1,
      lessons: sorted,
    ));
  }
  groups.sort((a, b) {
    final ra = categoryRank(lessonCategoryId(a.lessons.first));
    final rb = categoryRank(lessonCategoryId(b.lessons.first));
    if (ra != rb) return ra.compareTo(rb);
    return a.chapterId.compareTo(b.chapterId);
  });
  return groups;
}

/// Merge content packs that share a language (content v2 may ship
/// extra pack files next to the original four): chapters merge by
/// id, exercises dedupe by id (first wins), so dropping in an
/// updated or additional pack file just works. Order preserved.
List<ContentPack> mergeContentPacks(List<ContentPack> packs) {
  // Merge by category, not CodeLanguage: a future react/vue/vite
  // pack must not merge into python just because languageFromId
  // falls back to python for unknown ids.
  final byLanguage = <String, List<ContentPack>>{};
  for (final pack in packs) {
    byLanguage.putIfAbsent(packCategoryId(pack), () => []).add(pack);
  }
  final merged = <ContentPack>[];
  for (final entry in byLanguage.entries) {
    final group = entry.value;
    if (group.length == 1) {
      merged.add(group.first);
      continue;
    }
    final chapterOrder = <String>[];
    final exercisesByChapter = <String, Map<String, Exercise>>{};
    final chapterMeta = <String, Chapter>{};
    for (final pack in group) {
      for (final chapter in pack.chapters) {
        if (!exercisesByChapter.containsKey(chapter.id)) {
          chapterOrder.add(chapter.id);
          exercisesByChapter[chapter.id] = {};
          chapterMeta[chapter.id] = chapter;
        }
        for (final exercise in chapter.exercises) {
          exercisesByChapter[chapter.id]!
              .putIfAbsent(exercise.id, () => exercise);
        }
      }
    }
    final first = group.first;
    merged.add(ContentPack(
      packId: first.packId,
      language: first.language,
      languageRaw: first.languageRaw,
      titleMm: first.titleMm,
      titleEn: first.titleEn,
      version: group.fold(0, (m, p) => p.version > m ? p.version : m),
      chapters: [
        for (final id in chapterOrder)
          Chapter(
            id: id,
            titleMm: chapterMeta[id]!.titleMm,
            titleEn: chapterMeta[id]!.titleEn,
            exercises: exercisesByChapter[id]!.values.toList(),
          ),
      ],
    ));
  }
  // Keep the original pack order (python, javascript, html, sql,
  // then new categories in loader order).
  merged.sort((a, b) => packs
      .indexWhere((p) => packCategoryId(p) == packCategoryId(a))
      .compareTo(
          packs.indexWhere((p) => packCategoryId(p) == packCategoryId(b))));
  return merged;
}
