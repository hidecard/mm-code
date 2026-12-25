import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mm_code/domain/terminal.dart';
import 'package:mm_code/domain/vite_create.dart';
import 'package:mm_code/runtime/vite_preview.dart';

void main() {
  group('parseCreateVite (Smith: npm create vite@latest mm)', () {
    test('npm create vite@latest mm defaults to react', () {
      final (request, error) = parseCreateVite('npm', [
        'create',
        'vite@latest',
        'mm',
      ]);
      expect(error, isNull);
      expect(request!.name, 'mm');
      expect(request.template, ViteTemplate.react);
    });

    test('npm create vite / init / yarn / pnpm / npx forms', () {
      for (final (manager, args) in [
        ('npm', ['create', 'vite', 'mm']),
        ('npm', ['init', 'vite@latest', 'mm']),
        ('yarn', ['create', 'vite', 'mm']),
        ('pnpm', ['create', 'vite', 'mm']),
        ('npx', ['create-vite@latest', 'mm']),
        ('npx', ['create-vite', 'mm']),
      ]) {
        final (request, error) = parseCreateVite(manager, args);
        expect(error, isNull, reason: '$manager $args');
        expect(request!.name, 'mm');
      }
    });

    test('-- --template vue / --template=vue-ts / -t vanilla', () {
      expect(
        parseCreateVite('npm', [
          'create',
          'vite@latest',
          'mm',
          '--',
          '--template',
          'vue',
        ]).$1!.template,
        ViteTemplate.vue,
      );
      expect(
        parseCreateVite('npx', [
          'create-vite',
          'mm',
          '--template=vue-ts',
        ]).$1!.template,
        ViteTemplate.vueTs,
      );
      expect(
        parseCreateVite('yarn', [
          'create',
          'vite',
          'mm',
          '-t',
          'vanilla',
        ]).$1!.template,
        ViteTemplate.vanilla,
      );
      expect(
        parseCreateVite('npm', [
          'create',
          'vite',
          'mm',
          '--',
          '--template',
          'react-ts',
        ]).$1!.template,
        ViteTemplate.reactTs,
      );
    });

    test('errors are honest Burmese, not fake success', () {
      expect(
        parseCreateVite('npm', ['create', 'vite@latest']).$2,
        contains('နာမည်'),
      );
      expect(
        parseCreateVite('npm', ['create', 'next-app', 'mm']).$2,
        contains('vite'),
      );
      expect(
        parseCreateVite('npm', [
          'create',
          'vite',
          'mm',
          '--template',
          'svelte',
        ]).$2,
        contains('svelte'),
      );
      expect(
        parseCreateVite('npm', ['create', 'vite', 'My App']).$2,
        isNotNull,
      );
      expect(parseCreateVite('npx', ['eslint', '.']).$2, isNotNull);
    });
  });

  group('viteScaffoldFiles', () {
    test('react: full Vite file set, name in package.json/title', () {
      final files = viteScaffoldFiles('mm', ViteTemplate.react);
      expect(
        files.keys,
        containsAll([
          'package.json',
          'index.html',
          'vite.config.js',
          'src/main.jsx',
          'src/App.jsx',
          'src/index.css',
          'src/App.css',
          'README.md',
          '.gitignore',
        ]),
      );
      final pkg = jsonDecode(files['package.json']!) as Map;
      expect(pkg['name'], 'mm');
      expect(
        (pkg['dependencies'] as Map).keys,
        containsAll(['react', 'react-dom']),
      );
      expect((pkg['scripts'] as Map)['dev'], 'vite');
      expect(files['index.html'], contains('<title>mm</title>'));
      expect(files['index.html'], contains('/src/main.jsx'));
      expect(files['src/App.jsx'], contains('export default App'));
      expect(files['.gitignore'], contains('node_modules'));
    });

    test('vue: App.vue SFC + vue dep + plugin-vue', () {
      final files = viteScaffoldFiles('mm', ViteTemplate.vue);
      expect(
        files.keys,
        containsAll(['src/main.js', 'src/App.vue', 'src/index.css']),
      );
      expect(files['src/App.vue'], contains('<template>'));
      expect(files['src/App.vue'], contains('export default'));
      final (deps, devDeps) = packageJsonDependencies(files['package.json']);
      expect(deps.keys, ['vue']);
      expect(devDeps.keys, containsAll(['@vitejs/plugin-vue', 'vite']));
    });

    test('vanilla: main.js + style.css, no framework deps', () {
      final files = viteScaffoldFiles('mm', ViteTemplate.vanilla);
      expect(files.keys, containsAll(['src/main.js', 'src/style.css']));
      final (deps, devDeps) = packageJsonDependencies(files['package.json']);
      expect(deps, isEmpty);
      expect(devDeps.keys, ['vite']);
    });

    test('react-ts: tsx + tsconfig + typescript devDep', () {
      final files = viteScaffoldFiles('mm', ViteTemplate.reactTs);
      expect(
        files.keys,
        containsAll([
          'src/main.tsx',
          'src/App.tsx',
          'tsconfig.json',
          'vite.config.ts',
          'src/vite-env.d.ts',
        ]),
      );
      final (_, devDeps) = packageJsonDependencies(files['package.json']);
      expect(devDeps.keys, containsAll(['typescript', '@types/react', 'vite']));
      expect(files['README.md'], contains('TypeScript'));
    });

    test('vue-ts: lang=ts SFC + main.ts', () {
      final files = viteScaffoldFiles('mm', ViteTemplate.vueTs);
      expect(files.keys, containsAll(['src/main.ts', 'src/App.vue']));
      expect(files['src/App.vue'], contains('lang="ts"'));
    });
  });

  group('npm install (no args) classification', () {
    test('bundled vs dev-only vs downloadable', () {
      expect(kBundledNpmPackages, containsAll(['react', 'vue']));
      expect(isDevOnlyNpmPackage('vite'), isTrue);
      expect(isDevOnlyNpmPackage('@vitejs/plugin-react'), isTrue);
      expect(isDevOnlyNpmPackage('typescript'), isTrue);
      expect(isDevOnlyNpmPackage('@types/react'), isTrue);
      expect(isDevOnlyNpmPackage('axios'), isFalse);
      expect(isDevOnlyNpmPackage('react'), isFalse);
    });

    test('packageJsonDependencies / scripts parse + garbage safe', () {
      final files = viteScaffoldFiles('mm', ViteTemplate.react);
      final (deps, devDeps) = packageJsonDependencies(files['package.json']);
      expect(deps['react'], '^18.3.1');
      expect(devDeps['vite'], '^5.4.0');
      expect(packageJsonScripts(files['package.json'])['build'], 'vite build');
      expect(packageJsonDependencies('not json').$1, isEmpty);
      expect(packageJsonDependencies(null).$2, isEmpty);
    });
  });

  group('stripSimpleTypeScript', () {
    test('react-ts scaffold App.tsx becomes plain JSX', () {
      final files = viteScaffoldFiles('mm', ViteTemplate.reactTs);
      final stripped = stripSimpleTypeScript(files['src/App.tsx']!);
      expect(stripped, contains('function App() {'));
      expect(stripped, contains('useState(0)'));
      expect(stripped, contains("const label = 'နှိပ်ကြည့်ပါ';"));
      expect(stripped, isNot(contains('JSX.Element')));
      expect(stripped, isNot(contains('<number>')));
    });

    test('vanilla-ts main.ts: generics, annotation, non-null', () {
      final files = viteScaffoldFiles('mm', ViteTemplate.vanillaTs);
      final stripped = stripSimpleTypeScript(files['src/main.ts']!);
      expect(stripped, contains('let count = 0;'));
      expect(stripped, contains("document.querySelector('#root').innerHTML"));
      expect(stripped, isNot(contains('HTMLDivElement')));
      expect(stripped, isNot(contains('!.')));
    });

    test('vue-ts data() object type annotation', () {
      final files = viteScaffoldFiles('mm', ViteTemplate.vueTs);
      final stripped = stripSimpleTypeScript(files['src/App.vue']!);
      expect(stripped, contains('data() {'));
      expect(stripped, isNot(contains('count: number')));
    });

    test('interface / type alias / as cast removed', () {
      const code = '''
interface Props { title: string }
type Id = string | number;
const x = value as string;
function f(a: number, b?: string): void { return; }
''';
      final stripped = stripSimpleTypeScript(code);
      expect(stripped, isNot(contains('interface')));
      expect(stripped, isNot(contains('type Id')));
      expect(stripped, contains('const x = value;'));
      expect(stripped, contains('function f(a, b?) {'));
    });
  });

  group('vite entry detection + helpers', () {
    test('entry kind per template', () {
      expect(
        viteEntryKind(viteScaffoldFiles('mm', ViteTemplate.react)),
        'react',
      );
      expect(
        viteEntryKind(viteScaffoldFiles('mm', ViteTemplate.reactTs)),
        'react',
      );
      expect(viteEntryKind(viteScaffoldFiles('mm', ViteTemplate.vue)), 'vue');
      expect(
        viteEntryKind(viteScaffoldFiles('mm', ViteTemplate.vanilla)),
        'vanilla',
      );
      expect(viteEntryKind({'main.py': 'print(1)'}), isNull);
    });

    test('stripRelativeImports keeps bare package imports', () {
      const code = """
import './style.css';
import App from './App.jsx';
import axios from 'axios';
console.log(axios);
""";
      final stripped = stripRelativeImports(code);
      expect(stripped, isNot(contains('style.css')));
      expect(stripped, contains("import axios from 'axios';"));
    });

    test('htmlBodyFragment drops script tags', () {
      final files = viteScaffoldFiles('mm', ViteTemplate.vanilla);
      final body = htmlBodyFragment(files['index.html']!);
      expect(body, contains('<div id="root"></div>'));
      expect(body, isNot(contains('<script')));
    });

    test('formatBuildSize', () {
      expect(formatBuildSize(456), '456 B');
      expect(formatBuildSize(2048), '2.00 kB');
    });
  });

  group('buildViteDocument (preview + dist bundle)', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    for (final template in ViteTemplate.values) {
      test('${template.id} scaffold builds a document', () async {
        final files = viteScaffoldFiles('mm', template);
        final document = await buildViteDocument(files);
        expect(document, isNotNull);
        expect(document, contains('mm'));
        expect(document, contains('နှိပ်ကြည့်ပါ'));
        // Module syntax must not leak into the classic script.
        expect(document, isNot(contains('export default App')));
        expect(document, isNot(contains("from 'react'")));
        expect(document, isNot(contains('JSX.Element')));
      });
    }

    test('no entry -> null', () async {
      expect(await buildViteDocument({'main.py': 'print(1)'}), isNull);
    });
  });

  test('help lists create/dev/build honestly', () {
    final help = terminalHelpText();
    expect(help, contains('npm create vite@latest'));
    expect(help, contains('npm run dev'));
    expect(help, contains('npm run build'));
    expect(help, contains('dev server မဟုတ်ပါ'));
    for (final name in kTerminalCommands) {
      expect(help, contains(name), reason: name);
    }
  });
}
