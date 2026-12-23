import 'package:flutter_test/flutter_test.dart';
import 'package:mm_code/models/models.dart';

void main() {
  group('languageFromId', () {
    test('maps known ids', () {
      expect(languageFromId('python'), CodeLanguage.python);
      expect(languageFromId('javascript'), CodeLanguage.javascript);
      expect(languageFromId('html'), CodeLanguage.html);
      expect(languageFromId('sql'), CodeLanguage.sql);
    });

    test('falls back to python for unknown ids', () {
      expect(languageFromId('cobol'), CodeLanguage.python);
      expect(languageFromId(''), CodeLanguage.python);
    });

    test('id/label/extension round-trip', () {
      for (final language in CodeLanguage.values) {
        expect(languageFromId(language.id), language);
        expect(language.label, isNotEmpty);
        expect(language.fileExtension, isNotEmpty);
      }
      expect(CodeLanguage.python.fileExtension, 'py');
      expect(CodeLanguage.javascript.label, 'JavaScript');
      expect(CodeLanguage.html.label, 'HTML/CSS');
    });
  });

  group('Project', () {
    test('toMap/fromMap round-trip (single file)', () {
      final updated = DateTime.fromMillisecondsSinceEpoch(1700000000000);
      final project = Project(
        id: 7,
        name: 'ဈေးတွက်စက်',
        language: CodeLanguage.python,
        files: const {'main.py': 'print("မင်္ဂလာပါ")'},
        updatedAt: updated,
      );
      final restored = Project.fromMap(project.toMap());
      expect(restored.id, 7);
      expect(restored.name, 'ဈေးတွက်စက်');
      expect(restored.language, CodeLanguage.python);
      expect(restored.files, {'main.py': 'print("မင်္ဂလာပါ")'});
      expect(restored.updatedAt, updated);
      expect(restored.mainCode, 'print("မင်္ဂလာပါ")');
    });

    test('toMap/fromMap round-trip (html three files, no id)', () {
      final project = Project(
        name: 'Page',
        language: CodeLanguage.html,
        files: const {
          'index.html': '<h1>မင်္ဂလာပါ</h1>',
          'style.css': 'h1 { color: teal; }',
          'script.js': 'console.log("hi");',
        },
        updatedAt: DateTime.fromMillisecondsSinceEpoch(1700000000000),
      );
      final map = project.toMap();
      expect(map.containsKey('id'), isFalse);
      final restored = Project.fromMap(map);
      expect(restored.id, isNull);
      expect(restored.files.length, 3);
      expect(restored.mainCode, '<h1>မင်္ဂလာပါ</h1>');
    });
  });

  group('ExerciseProgress', () {
    test('toMap/fromMap round-trip', () {
      final next = DateTime.fromMillisecondsSinceEpoch(1700100000000);
      final last = DateTime.fromMillisecondsSinceEpoch(1700000000000);
      final progress = ExerciseProgress(
        exerciseId: 'py-001',
        completed: true,
        attempts: 3,
        wrongCount: 1,
        srsStage: 2,
        nextReview: next,
        lastAttempt: last,
      );
      final restored = ExerciseProgress.fromMap(progress.toMap());
      expect(restored.exerciseId, 'py-001');
      expect(restored.completed, isTrue);
      expect(restored.attempts, 3);
      expect(restored.wrongCount, 1);
      expect(restored.srsStage, 2);
      expect(restored.nextReview, next);
      expect(restored.lastAttempt, last);
    });

    test('null dates round-trip', () {
      const progress = ExerciseProgress(exerciseId: 'js-001');
      final restored = ExerciseProgress.fromMap(progress.toMap());
      expect(restored.completed, isFalse);
      expect(restored.nextReview, isNull);
      expect(restored.lastAttempt, isNull);
    });
  });

  group('ContentPack.fromJson', () {
    test('parses a small inline pack', () {
      final pack = ContentPack.fromJson({
        'packId': 'python-basics',
        'language': 'python',
        'titleMm': 'Python အခြေခံ',
        'titleEn': 'Python Basics',
        'version': 1,
        'chapters': [
          {
            'id': 'py-ch1',
            'titleMm': 'Variable များ',
            'titleEn': 'Variables',
            'exercises': [
              {
                'id': 'py-001',
                'type': 'predict',
                'titleMm': 'Output ခန့်မှန်းပါ',
                'titleEn': 'Predict the output',
                'promptMm': 'ဒီ code run ရင် ဘာထွက်မလဲ?',
                'promptEn': 'What does this code print?',
                'starterCode': 'x = 3\nprint(x * 2)',
                'solutionCode': 'x = 3\nprint(x * 2)',
                'expectedOutput': '6',
                'stdin': <String>[],
                'tests': <Object>[],
                'hintsMm': ['x ရဲ့ တန်ဖိုးကို ကြည့်ပါ'],
                'lessonUrl': 'https://www.atuthin.com/',
                'difficulty': 1,
              },
              {
                'id': 'py-002',
                'type': 'function',
                'titleMm': 'နှစ်ဆ function',
                'titleEn': '',
                'promptMm': 'double(n) ရေးပါ',
                'promptEn': '',
                'starterCode': 'def double(n):\n    pass',
                'solutionCode': 'def double(n):\n    return n * 2',
                'expectedOutput': '',
                'stdin': <String>[],
                'tests': [
                  {
                    'name': 'double 3',
                    'code': 'print(double(3))',
                    'expectedOutput': '6',
                  },
                ],
                'hintsMm': ['n * 2 ကို return ပြန်ပါ'],
                'lessonUrl': 'https://www.atuthin.com/',
                'difficulty': 2,
              },
            ],
          },
        ],
      });

      expect(pack.packId, 'python-basics');
      expect(pack.language, CodeLanguage.python);
      expect(pack.exerciseCount, 2);
      expect(pack.title(true), 'Python အခြေခံ');
      expect(pack.title(false), 'Python Basics');

      final first = pack.chapters.first.exercises.first;
      expect(first.type, ExerciseType.predict);
      expect(first.packId, 'python-basics');
      expect(first.chapterId, 'py-ch1');
      expect(first.language, CodeLanguage.python);
      expect(first.expectedOutput, '6');

      final second = pack.chapters.first.exercises[1];
      expect(second.type, ExerciseType.function);
      expect(second.tests.length, 1);
      expect(second.tests.first.expectedOutput, '6');
      expect(second.tests.first.stdin, isEmpty);
      // Empty English falls back to Burmese.
      expect(second.title(false), 'နှစ်ဆ function');
      expect(second.prompt(false), 'double(n) ရေးပါ');
    });
  });
}
