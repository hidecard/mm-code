import 'package:flutter_test/flutter_test.dart';
import 'package:mm_code/models/models.dart';

Map<String, dynamic> lessonJson({
  String id = 'py-ch01-l1',
  int order = 1,
  bool? free = true,
}) {
  return {
    'id': id,
    'language': 'python',
    'chapterId': 'python-01-variables',
    'order': order,
    'title': 'Lesson $order',
    if (free != null) 'free': free,
    'sections': [
      {'heading': 'Intro', 'body': 'Body text'},
    ],
    'example': {'code': 'print(1)', 'note': 'prints 1'},
    'mistake': 'forgetting quotes',
    'checkpoint': {'question': 'Q?', 'answer': 'A'},
  };
}

ContentPack pack(String id, CodeLanguage lang, List<Chapter> chapters) {
  return ContentPack(
    packId: id,
    language: lang,
    titleMm: id,
    titleEn: id,
    version: 1,
    chapters: chapters,
  );
}

Exercise exercise(String id, {bool pro = false}) {
  return Exercise.fromJson(
    {
      'id': id,
      'type': 'predict',
      'titleMm': id,
      if (pro) 'pro': true,
    },
    language: CodeLanguage.python,
    packId: 'python-basics',
    chapterId: 'python-01-variables',
  );
}

void main() {
  group('parseLessons', () {
    test('parses the content-v2 schema', () {
      final lessons = parseLessons({
        'lessons': [lessonJson()],
      });
      expect(lessons, hasLength(1));
      final lesson = lessons.single;
      expect(lesson.id, 'py-ch01-l1');
      expect(lesson.language, CodeLanguage.python);
      expect(lesson.free, isTrue);
      expect(lesson.sections.single.heading, 'Intro');
      expect(lesson.exampleCode, 'print(1)');
      expect(lesson.exampleNote, 'prints 1');
      expect(lesson.mistake, 'forgetting quotes');
      expect(lesson.checkpointQuestion, 'Q?');
      expect(lesson.checkpointAnswer, 'A');
    });

    test('accepts a bare list and drops id-less/duplicate lessons', () {
      final lessons = parseLessons([
        lessonJson(),
        lessonJson(),
        {'title': 'no id'},
        'junk',
      ]);
      expect(lessons, hasLength(1));
    });

    test('missing free flag falls back to order (1 free, rest Pro)', () {
      final lessons = parseLessons({
        'lessons': [
          lessonJson(id: 'a', order: 1, free: null),
          lessonJson(id: 'b', order: 2, free: null),
          lessonJson(id: 'c', order: 3, free: null),
        ],
      });
      expect(lessons.map((l) => l.free), [true, false, false]);
    });

    test('garbage input yields empty list, never throws', () {
      expect(parseLessons(null), isEmpty);
      expect(parseLessons('nope'), isEmpty);
      expect(parseLessons({'lessons': 'nope'}), isEmpty);
    });
  });

  group('gating', () {
    test('free lesson opens without Pro, Pro lesson needs licence', () {
      final free = parseLessons({
        'lessons': [lessonJson()],
      }).single;
      final pro = parseLessons({
        'lessons': [lessonJson(id: 'x', order: 2, free: false)],
      }).single;
      expect(canOpenLesson(free, isPro: false), isTrue);
      expect(canOpenLesson(pro, isPro: false), isFalse);
      expect(canOpenLesson(pro, isPro: true), isTrue);
    });

    test('exercises gate only on explicit pro flag', () {
      expect(exercise('a').pro, isFalse);
      expect(canOpenExercise(exercise('a'), isPro: false), isTrue);
      expect(exercise('b', pro: true).pro, isTrue);
      expect(canOpenExercise(exercise('b', pro: true), isPro: false),
          isFalse);
      expect(
          canOpenExercise(exercise('b', pro: true), isPro: true), isTrue);
      final freeFalse = Exercise.fromJson(
        {'id': 'c', 'free': false},
        language: CodeLanguage.python,
        packId: 'p',
        chapterId: 'ch',
      );
      expect(freeFalse.pro, isTrue);
    });
  });

  group('groupLessonsByChapter', () {
    test('orders by pack chapter, sorts lessons, keeps unknown', () {
      final packs = [
        pack('python-basics', CodeLanguage.python, [
          Chapter(
            id: 'python-01-variables',
            titleMm: 'Ch1',
            titleEn: 'Ch1',
            exercises: const [],
          ),
        ]),
      ];
      final lessons = parseLessons({
        'lessons': [
          lessonJson(id: 'l2', order: 2, free: false),
          lessonJson(id: 'l1', order: 1),
          {
            'id': 'zz',
            'language': 'sql',
            'chapterId': 'sql-99-unknown',
            'order': 1,
            'title': 'Unknown chapter lesson',
            'free': true,
          },
        ],
      });
      final groups = groupLessonsByChapter(lessons, packs);
      expect(groups, hasLength(2));
      expect(groups.first.chapterId, 'python-01-variables');
      expect(groups.first.chapterIndex, 0);
      expect(groups.first.lessons.map((l) => l.id), ['l1', 'l2']);
      expect(groups.last.chapterId, 'sql-99-unknown');
      expect(groups.last.chapterIndex, -1);
    });
  });

  group('mergeContentPacks', () {
    test('merges same-language packs, dedupes exercises by id', () {
      final a = pack('python-basics', CodeLanguage.python, [
        Chapter(
          id: 'python-01-variables',
          titleMm: 'Ch1',
          titleEn: 'Ch1',
          exercises: [exercise('py-001'), exercise('py-002')],
        ),
      ]);
      final b = pack('python-v2', CodeLanguage.python, [
        Chapter(
          id: 'python-01-variables',
          titleMm: 'Ch1',
          titleEn: 'Ch1',
          exercises: [exercise('py-002'), exercise('py-101', pro: true)],
        ),
        Chapter(
          id: 'python-13-new',
          titleMm: 'Ch13',
          titleEn: 'Ch13',
          exercises: [exercise('py-201')],
        ),
      ]);
      final merged = mergeContentPacks([a, b]);
      expect(merged, hasLength(1));
      expect(merged.single.chapters, hasLength(2));
      expect(merged.single.exerciseCount, 4);
      expect(
        merged.single.chapters.first.exercises.map((e) => e.id),
        ['py-001', 'py-002', 'py-101'],
      );
    });

    test('different languages stay separate and ordered', () {
      final py = pack('p', CodeLanguage.python, const []);
      final js = pack('j', CodeLanguage.javascript, const []);
      final merged = mergeContentPacks([py, js]);
      expect(merged.map((p) => p.language),
          [CodeLanguage.python, CodeLanguage.javascript]);
    });
  });

  test('atuthinUrlFor maps every language', () {
    expect(atuthinUrlFor(CodeLanguage.python),
        'https://www.atuthin.com/python');
    expect(atuthinUrlFor(CodeLanguage.javascript),
        'https://www.atuthin.com/js');
    expect(atuthinUrlFor(CodeLanguage.html),
        'https://www.atuthin.com/html');
    expect(atuthinUrlFor(CodeLanguage.sql),
        'https://www.atuthin.com/mysql');
  });
}
