/// Starter/new-project consistency: the main.js prompt() teaching
/// starter must never leak into a web project's script.js, where
/// the preview would run it on load (Smith, 2026-12-24: native
/// prompt dialog over a blank HTML project).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mm_code/models/models.dart';
import 'package:mm_code/screens/playground_screen.dart';

void main() {
  group('web starter / blank trio never call dialogs on load', () {
    test('kHtmlStarter script.js has no prompt/alert/confirm', () {
      final script = kHtmlStarter['script.js']!;
      expect(script, isNot(contains('prompt(')));
      expect(script, isNot(contains('alert(')));
      expect(script, isNot(contains('confirm(')));
    });

    test('blank HTML trio is consistent and dialog-free', () {
      final files = blankFilesFor(EditorLanguage.html);
      expect(files.keys, containsAll(['index.html', 'style.css', 'script.js']));
      expect(files['script.js'], isNot(contains('prompt(')));
      expect(files['index.html'], isEmpty);
    });

    test('blank script.js page gives blank web trio', () {
      final files = blankFilesFor(EditorLanguage.webJavascript);
      expect(files['script.js'], isEmpty);
      expect(files['index.html'], isEmpty);
    });

    test('main.js starter keeps prompt example for JS Run page', () {
      expect(kJsStarter, contains('prompt('));
      expect(starterFiles(CodeLanguage.javascript)['main.js'], kJsStarter);
      expect(starterFiles(CodeLanguage.html)['script.js'],
          isNot(contains('prompt(')));
    });
  });

  group('main.js and script.js are separate pages', () {
    test('file names and project kinds differ', () {
      expect(EditorLanguage.javascript.fileName, 'main.js');
      expect(EditorLanguage.webJavascript.fileName, 'script.js');
      expect(EditorLanguage.javascript.codeLanguage,
          CodeLanguage.javascript);
      expect(EditorLanguage.webJavascript.codeLanguage, CodeLanguage.html);
    });
  });
}
