import 'dart:convert';

enum CodeLanguage { python, javascript, html, sql }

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
    }
  }
}

/// The editor pages (six tabs: main.py / main.js / index.html /
/// style.css / script.js / query.sql). Unlike [CodeLanguage] (project/exercise
/// kind, where HTML+CSS+JS are one web project), the editor treats
/// HTML, CSS and JavaScript as separate languages with strictly
/// separate syntax highlighting and autocomplete (Smith, 2026-12-24:
/// "Html ဆို Html နဲ့ဆိုင်တာပြပါ css ဆို css နဲ့ဆိုင်တာပြပါ").
enum EditorLanguage { python, javascript, html, css, webJavascript, sql }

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
      return CodeLanguage.sql;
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
  final String titleMm;
  final String titleEn;
  final int version;
  final List<Chapter> chapters;

  const ContentPack({
    required this.packId,
    required this.language,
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
