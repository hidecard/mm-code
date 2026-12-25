import 'package:flutter_test/flutter_test.dart';
import 'package:mm_code/models/models.dart';

Lesson lesson(String id, String chapter, int order) {
  return Lesson(
    id: id,
    language: languageFromId('react'),
    languageRaw: 'react',
    chapterId: chapter,
    order: order,
    title: id,
    free: false,
  );
}

void main() {
  group('content v5 curriculum order', () {
    test(
        'chapters sort by number, not pack position, so free 30 '
        'are the earliest chapters', () {
      // Exercise pack carries only some chapters, out of numeric
      // order relative to the lesson-only chapters (the real
      // react pack shape: 01, 06..09, 10, 11, 13, 15).
      final packs = [
        ContentPack(
          packId: 'react',
          language: languageFromId('react'),
          languageRaw: 'react',
          titleMm: 'react',
          titleEn: 'react',
          version: 1,
          chapters: [
            for (final id in [
              'react-01-components',
              'react-06-state-advanced',
              'react-10-data-patterns',
              'react-15-capstone-pos',
            ])
              Chapter(id: id, titleMm: id, titleEn: id, exercises: const []),
          ],
        ),
      ];
      // 6 lessons in each of ch01..ch05 (30 free), then ch06/10/15.
      final lessons = <Lesson>[
        for (var ch = 1; ch <= 5; ch++)
          for (var i = 1; i <= 6; i++)
            lesson('react-ch0$ch-l$i',
                'react-0$ch-${ch == 1 ? 'components' : 'lesson-only'}', i),
        for (final ch in ['06-state-advanced', '10-data-patterns', '15-capstone-pos'])
          for (var i = 1; i <= 5; i++) lesson('react-$ch-l$i', 'react-$ch', i),
      ];

      final groups = groupLessonsByChapter(lessons, packs);
      expect(
        groups.map((g) => g.chapterId).toList(),
        [
          'react-01-components',
          'react-02-lesson-only',
          'react-03-lesson-only',
          'react-04-lesson-only',
          'react-05-lesson-only',
          'react-06-state-advanced',
          'react-10-data-patterns',
          'react-15-capstone-pos',
        ],
      );

      final ruled = applyFreeLessonRule(lessons, packs);
      final freeIds = ruled.where((l) => l.free).map((l) => l.id).toSet();
      expect(freeIds, hasLength(30));
      expect(freeIds, contains('react-ch05-l6'));
      expect(freeIds, isNot(contains('react-06-state-advanced-l1')));
      expect(freeIds, isNot(contains('react-10-data-patterns-l1')));
      expect(freeIds, isNot(contains('react-15-capstone-pos-l5')));
    });
  });
}
