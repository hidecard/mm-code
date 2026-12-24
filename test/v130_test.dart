import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mm_code/domain/file_tree.dart';
import 'package:mm_code/domain/project_assets.dart';
import 'package:mm_code/domain/tab_logic.dart';
import 'package:mm_code/domain/zip_writer.dart';
import 'package:mm_code/models/models.dart';

Lesson lesson(String id, String lang, String chapter, int order,
    {bool free = false}) {
  return Lesson(
    id: id,
    language: languageFromId(lang),
    languageRaw: lang,
    chapterId: chapter,
    order: order,
    title: id,
    free: free,
  );
}

ContentPack pack(String lang, List<String> chapterIds) {
  return ContentPack(
    packId: lang,
    language: languageFromId(lang),
    languageRaw: lang,
    titleMm: lang,
    titleEn: lang,
    version: 1,
    chapters: [
      for (final id in chapterIds)
        Chapter(id: id, titleMm: id, titleEn: id, exercises: const []),
    ],
  );
}

void main() {
  group('tab close logic', () {
    test('project mode shows no starter tabs', () {
      expect(
        visibleStarterPages(
          projectMode: true,
          openStarterPages: EditorLanguage.values.toSet(),
        ),
        isEmpty,
      );
      expect(
        visibleStarterPages(
          projectMode: false,
          openStarterPages: {EditorLanguage.python},
        ),
        [EditorLanguage.python],
      );
    });

    test('template tabs are only its own files', () {
      expect(projectTabFileNames({'main.py': 'x'}), ['main.py']);
      expect(
        projectTabFileNames({
          'script.js': '',
          'index.html': '',
          'style.css': '',
          'images/cat.png': 'data:image/png;base64,AA==',
          'docs/.keep': '',
        }),
        ['index.html', 'style.css', 'script.js'],
      );
      expect(
        projectTabFileNames({'src/App.jsx': '', 'src/index.css': ''}),
        ['src/App.jsx', 'src/index.css'],
      );
    });

    test('closing active tab picks next, then previous, then none', () {
      final tabs = ['a', 'b', 'c'];
      expect(activeTabAfterClose(tabs, 'b', 'b'), 'c');
      expect(activeTabAfterClose(tabs, 'c', 'c'), 'b');
      expect(activeTabAfterClose(tabs, 'a', 'b'), 'a');
      expect(activeTabAfterClose(['a'], 'a', 'a'), isNull);
      expect(activeTabAfterClose(tabs, null, 'a'), isNull);
    });
  });

  group('free 30 lessons per category', () {
    test('first 30 of each category free, rest of category Pro', () {
      final packs = [
        pack('python', ['python-01', 'python-02']),
        pack('javascript', ['javascript-01']),
        pack('html', ['html-01']),
        pack('sql', ['sql-01']),
        pack('react', ['react-01']),
      ];
      final lessons = <Lesson>[
        // Asset flags deliberately wrong: all marked free.
        for (int i = 1; i <= 35; i++)
          lesson('py$i', 'python', i <= 20 ? 'python-01' : 'python-02',
              i <= 20 ? i : i - 20,
              free: true),
        for (int i = 1; i <= 10; i++)
          lesson('js$i', 'javascript', 'javascript-01', i, free: true),
        for (int i = 1; i <= 5; i++)
          lesson('html$i', 'html', 'html-01', i, free: true),
        for (int i = 1; i <= 5; i++)
          lesson('sql$i', 'sql', 'sql-01', i, free: true),
        // React has exactly 30: fully free.
        for (int i = 1; i <= 30; i++)
          lesson('react$i', 'react', 'react-01', i, free: false),
      ];
      final ruled = applyFreeLessonRule(lessons, packs);
      final freeIds = ruled.where((l) => l.free).map((l) => l.id).toSet();
      // 30 python + 10 js + 5 html + 5 sql + 30 react.
      expect(freeIds, hasLength(80));
      expect(freeIds, containsAll(['py1', 'py30', 'js10', 'html1', 'sql1']));
      expect(freeIds, contains('react30'));
      expect(freeIds, isNot(contains('py31')));
      expect(freeIds, isNot(contains('py35')));
      // Original list order preserved.
      expect(ruled.map((l) => l.id), lessons.map((l) => l.id));
    });

    test('category with fewer than 30 lessons is fully free', () {
      final ruled = applyFreeLessonRule(
        [lesson('a', 'python', 'python-01', 1)],
        [pack('python', ['python-01'])],
      );
      expect(ruled.single.free, isTrue);
    });
  });

  group('lesson categories', () {
    test('groups by category in curriculum order incl. react/vue', () {
      final packs = [
        pack('python', ['python-01']),
        pack('sql', ['sql-01']),
        pack('react', ['react-01']),
        pack('vue', ['vue-01']),
      ];
      final lessons = [
        lesson('v1', 'vue', 'vue-01', 1, free: true),
        lesson('p1', 'python', 'python-01', 1, free: true),
        lesson('r1', 'react', 'react-01', 1),
        lesson('s1', 'sql', 'sql-01', 1),
      ];
      final categories = groupLessonsByCategory(lessons, packs);
      expect(categories.map((c) => c.id),
          ['python', 'sql', 'react', 'vue']);
      expect(categories.first.label, 'Python');
      expect(categories.first.freeCount, 1);
      expect(categories.last.lessonCount, 1);
    });

    test('react pack does not merge into python pack', () {
      final merged = mergeContentPacks([
        pack('python', ['python-01']),
        pack('react', ['react-01']),
      ]);
      expect(merged, hasLength(2));
      expect(merged.map(packCategoryId), ['python', 'react']);
    });
  });

  group('project assets', () {
    final png = [137, 80, 78, 71, 1, 2, 3];
    final files = {
      'index.html': '<img src="images/cat.png"><img src="cat.png">'
          '<img src="https://example.com/cat.png">',
      'style.css': "@font-face { src: url('fonts/My.ttf'); } "
          'body { background: url(images/cat.png); }',
      'images/cat.png': assetDataUri('images/cat.png', png),
      'fonts/My.ttf': assetDataUri('fonts/My.ttf', [0, 1, 0, 0]),
    };

    test('data uri round trip and size', () {
      final uri = assetDataUri('images/cat.png', png);
      expect(uri, startsWith('data:image/png;base64,'));
      expect(assetBytes(uri), png);
      expect(assetByteSize(uri), png.length);
      expect(totalAssetBytes(files), png.length + 4);
    });

    test('inline references in html/css, external untouched', () {
      final html = inlineAssetReferences(files['index.html']!, files);
      expect(html, contains('src="data:image/png;base64,'));
      expect(html, contains('src="https://example.com/cat.png"'));
      expect(html, isNot(contains('src="cat.png"')));
      final css = inlineAssetReferences(files['style.css']!, files);
      expect(css, contains('url("data:font/ttf;base64,'));
      expect(css, contains('url("data:image/png;base64,'));
    });

    test('project zip decodes assets and skips .keep', () {
      final zip = buildProjectZip({
        ...files,
        'docs/.keep': '',
      });
      final text = latin1.decode(zip);
      expect(text, contains('images/cat.png'));
      expect(text, isNot(contains('.keep')));
      // PNG bytes present verbatim in the stored zip.
      expect(text, contains(latin1.decode(png)));
    });
  });

  group('file tree', () {
    test('builds folders first, hides .keep', () {
      final tree = buildFileTree([
        'main.py',
        'src/App.jsx',
        'src/index.css',
        'images/.keep',
        'README.md',
      ]);
      expect(tree.map((n) => n.name),
          ['images', 'src', 'README.md', 'main.py']);
      final src = tree.firstWhere((n) => n.name == 'src');
      expect(src.isFolder, isTrue);
      expect(src.children.map((n) => n.path),
          ['src/App.jsx', 'src/index.css']);
      final images = tree.firstWhere((n) => n.name == 'images');
      expect(images.children, isEmpty);
    });

    test('validate, create folder, rename, delete', () {
      var files = {'main.py': 'x', 'src/a.js': 'y'};
      expect(validateProjectPath('', files), 'empty');
      expect(validateProjectPath('../x.js', files), 'invalid');
      expect(validateProjectPath('main.py', files), 'exists');
      expect(validateProjectPath('src/util.js', files), isNull);
      files = createFolder(files, 'images');
      expect(files.containsKey('images/.keep'), isTrue);
      final renamed = renamePath(files, 'src', 'app', folder: true)!;
      expect(renamed.containsKey('app/a.js'), isTrue);
      expect(renamePath(files, 'main.py', 'src/a.js', folder: false),
          isNull);
      final deleted = deletePath(renamed, 'app', folder: true);
      expect(deleted.keys, containsAll(['main.py', 'images/.keep']));
      expect(pathsUnder(renamed, 'app', folder: true), ['app/a.js']);
    });
  });
}
