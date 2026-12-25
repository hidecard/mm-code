/// `npm create vite@latest <name>` in the terminal (Smith,
/// 2026-12-25: "ဒါရောရချင်တာပါ" — screenshot showed the old
/// "npm create ကို မပံ့ပိုးပါ" error).
///
/// HONESTY: there is no Node on the phone, so this does not run
/// the real create-vite package. It scaffolds the same project
/// file set in-app (package.json / index.html / vite.config /
/// src/* / README / .gitignore), saves it as a real Mm Code
/// project and opens it in the editor. The scaffolded files are
/// a genuine Vite project: export/clone it to a computer and
/// `npm install && npm run dev` works there. In-app,
/// `npm install` downloads non-bundled dependencies as vendor
/// bundles, `npm run dev` opens the in-app Preview (bundled
/// React/Vue pipeline, not a dev server) and `npm run build`
/// writes a single-file `dist/index.html` bundle. The terminal
/// output says all of this instead of faking a Node run.
///
/// TypeScript templates scaffold real .ts/.tsx + tsconfig files.
/// The in-app preview cannot run tsc, so it strips simple type
/// annotations (see [stripSimpleTypeScript]) and labels that;
/// full type checking needs a computer.
library;

import 'dart:convert';

enum ViteTemplate { react, vue, vanilla, reactTs, vueTs, vanillaTs }

extension ViteTemplateX on ViteTemplate {
  String get id => switch (this) {
    ViteTemplate.react => 'react',
    ViteTemplate.vue => 'vue',
    ViteTemplate.vanilla => 'vanilla',
    ViteTemplate.reactTs => 'react-ts',
    ViteTemplate.vueTs => 'vue-ts',
    ViteTemplate.vanillaTs => 'vanilla-ts',
  };

  bool get isTypeScript => id.endsWith('-ts');
  bool get isVue => id.startsWith('vue');
  bool get isReact => id.startsWith('react');

  /// CodeLanguage id for the created project. Vue templates must
  /// be 'vue' so preview routing picks the Vue pipeline; React /
  /// vanilla Vite projects preview through the framework page.
  String get languageId => isVue ? 'vue' : 'vite';
}

const List<String> kViteTemplateIds = [
  'react',
  'vue',
  'vanilla',
  'react-ts',
  'vue-ts',
  'vanilla-ts',
];

ViteTemplate? viteTemplateFromId(String id) {
  for (final t in ViteTemplate.values) {
    if (t.id == id) return t;
  }
  return null;
}

class CreateViteRequest {
  /// Project name, or '.' for "scaffold into the current project".
  final String name;
  final ViteTemplate template;
  const CreateViteRequest(this.name, this.template);
}

/// Parse a create-vite style command. [manager] is the command
/// name (npm/yarn/pnpm/bun/npx), [args] everything after it.
/// Returns (request, null) or (null, burmeseError).
(CreateViteRequest?, String?) parseCreateVite(
  String manager,
  List<String> args,
) {
  final rest = <String>[];
  switch (manager) {
    case 'npm':
      if (args.isEmpty || (args.first != 'create' && args.first != 'init')) {
        return (null, 'npm create vite@latest <name> လို့ ရိုက်ပါ');
      }
      if (args.length < 2 || !_isVitePackage(args[1])) {
        return (
          null,
          'npm ${args.first} ${args.length > 1 ? args[1] : ''} ကို '
              'မပံ့ပိုးပါ — vite ပဲ ရပါတယ် '
              '(npm create vite@latest <name>)',
        );
      }
      rest.addAll(args.skip(2));
    case 'yarn':
    case 'pnpm':
    case 'bun':
      if (args.isEmpty || args.first != 'create') {
        return (null, '$manager create vite <name> လို့ ရိုက်ပါ');
      }
      if (args.length < 2 || !_isVitePackage(args[1])) {
        return (
          null,
          '$manager create ${args.length > 1 ? args[1] : ''} ကို '
              'မပံ့ပိုးပါ — vite ပဲ ရပါတယ် ($manager create vite <name>)',
        );
      }
      rest.addAll(args.skip(2));
    case 'npx':
      if (args.isEmpty || !_isCreateVitePackage(args.first)) {
        return (null, 'npx create-vite@latest <name> လို့ ရိုက်ပါ');
      }
      rest.addAll(args.skip(1));
    default:
      return (null, '"$manager" ကို မပံ့ပိုးပါ');
  }

  String? name;
  var template = ViteTemplate.react;
  for (var i = 0; i < rest.length; i++) {
    final arg = rest[i];
    if (arg == '--') continue; // npm passes flags after --
    if (arg == '--template' || arg == '-t') {
      if (i + 1 >= rest.length) {
        return (
          null,
          '--template နောက် template နာမည် ထည့်ပါ '
              '(${kViteTemplateIds.join(' / ')})',
        );
      }
      final parsed = viteTemplateFromId(rest[++i].toLowerCase());
      if (parsed == null) {
        return (
          null,
          'template "${rest[i]}" မရှိပါ — '
              '${kViteTemplateIds.join(' / ')} ထဲက ရွေးပါ',
        );
      }
      template = parsed;
    } else if (arg.startsWith('--template=')) {
      final value = arg.substring('--template='.length).toLowerCase();
      final parsed = viteTemplateFromId(value);
      if (parsed == null) {
        return (
          null,
          'template "$value" မရှိပါ — '
              '${kViteTemplateIds.join(' / ')} ထဲက ရွေးပါ',
        );
      }
      template = parsed;
    } else if (arg.startsWith('-')) {
      return (
        null,
        '"$arg" flag ကို မပံ့ပိုးပါ — '
            '--template <name> ပဲ ရပါတယ်',
      );
    } else if (name == null) {
      name = arg;
    } else {
      return (null, 'project နာမည် တစ်ခုပဲ ထည့်ပါ (ပိုနေတာ: $arg)');
    }
  }
  if (name == null || name.isEmpty) {
    return (
      null,
      'project နာမည် ထည့်ပါ — '
          'ဥပမာ: npm create vite@latest mm',
    );
  }
  if (name != '.' && !RegExp(r'^[a-z0-9][a-z0-9._-]*$').hasMatch(name)) {
    return (
      null,
      'project နာမည် "$name" မမှန်ပါ — အင်္ဂလိပ် '
          'အက္ခရာအသေး/ဂဏန်း/-/_ ပဲ ရပါတယ် (ဥပမာ: mm-app)',
    );
  }
  return (CreateViteRequest(name, template), null);
}

bool _isVitePackage(String arg) => arg == 'vite' || arg.startsWith('vite@');

bool _isCreateVitePackage(String arg) =>
    arg == 'create-vite' || arg.startsWith('create-vite@');

/// The scaffolded file set for [name] + [template] — the same
/// shape real create-vite writes (minus binary public/ assets).
Map<String, String> viteScaffoldFiles(String name, ViteTemplate template) {
  final ts = template.isTypeScript;
  final files = <String, String>{
    'package.json': _packageJson(name, template),
    'index.html': _indexHtml(name, template),
    'vite.config.${ts ? 'ts' : 'js'}': _viteConfig(template),
    'README.md': _readme(name, template),
    '.gitignore': _gitignore,
  };
  if (ts) {
    files['tsconfig.json'] = _tsconfig(template);
    files['src/vite-env.d.ts'] = '/// <reference types="vite/client" />\n';
  }
  switch (template) {
    case ViteTemplate.react:
    case ViteTemplate.reactTs:
      files['src/main.${ts ? 'tsx' : 'jsx'}'] = _reactMain(ts);
      files['src/App.${ts ? 'tsx' : 'jsx'}'] = _reactApp(name, ts);
      files['src/App.css'] = _appCss;
      files['src/index.css'] = _indexCss;
    case ViteTemplate.vue:
    case ViteTemplate.vueTs:
      files['src/main.${ts ? 'ts' : 'js'}'] = _vueMain;
      files['src/App.vue'] = _vueApp(name, ts);
      files['src/index.css'] = _indexCss;
    case ViteTemplate.vanilla:
    case ViteTemplate.vanillaTs:
      files['src/main.${ts ? 'ts' : 'js'}'] = _vanillaMain(name, ts);
      files['src/style.css'] = _vanillaCss;
  }
  return files;
}

String _packageJson(String name, ViteTemplate template) {
  final deps = switch (template) {
    ViteTemplate.react ||
    ViteTemplate.reactTs => {'react': '^18.3.1', 'react-dom': '^18.3.1'},
    ViteTemplate.vue || ViteTemplate.vueTs => {'vue': '^3.5.13'},
    ViteTemplate.vanilla || ViteTemplate.vanillaTs => <String, String>{},
  };
  final devDeps = <String, String>{
    if (template.isReact) '@vitejs/plugin-react': '^4.3.1',
    if (template.isVue) '@vitejs/plugin-vue': '^5.2.1',
    if (template.isTypeScript) 'typescript': '^5.6.0',
    if (template.isReact && template.isTypeScript) ...{
      '@types/react': '^18.3.0',
      '@types/react-dom': '^18.3.0',
    },
    'vite': '^5.4.0',
  };
  final map = <String, Object?>{
    'name': name,
    'private': true,
    'version': '0.0.0',
    'type': 'module',
    'scripts': {
      'dev': 'vite',
      'build': template.isTypeScript ? 'tsc -b && vite build' : 'vite build',
      'preview': 'vite preview',
    },
    if (deps.isNotEmpty) 'dependencies': deps,
    'devDependencies': devDeps,
  };
  return '${const JsonEncoder.withIndent('  ').convert(map)}\n';
}

String _indexHtml(String name, ViteTemplate template) {
  final rootId = template.isVue ? 'app' : 'root';
  final entry = switch (template) {
    ViteTemplate.react => '/src/main.jsx',
    ViteTemplate.reactTs => '/src/main.tsx',
    ViteTemplate.vue => '/src/main.js',
    ViteTemplate.vueTs => '/src/main.ts',
    ViteTemplate.vanilla => '/src/main.js',
    ViteTemplate.vanillaTs => '/src/main.ts',
  };
  return '''<!doctype html>
<html lang="my">
  <head>
    <meta charset="UTF-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0" />
    <title>$name</title>
  </head>
  <body>
    <div id="$rootId"></div>
    <script type="module" src="$entry"></script>
  </body>
</html>
''';
}

String _viteConfig(ViteTemplate template) {
  final plugin = switch (template) {
    ViteTemplate.react || ViteTemplate.reactTs => (
      "import react from '@vitejs/plugin-react';",
      'react()',
    ),
    ViteTemplate.vue ||
    ViteTemplate.vueTs => ("import vue from '@vitejs/plugin-vue';", 'vue()'),
    ViteTemplate.vanilla || ViteTemplate.vanillaTs => ('', ''),
  };
  return '''import { defineConfig } from 'vite';
${plugin.$1.isEmpty ? '' : '${plugin.$1}\n'}
// Vite config — computer မှာ npm run dev လုပ်ရင် သုံးပါတယ်။
// Mm Code ထဲမှာ Preview / npm run dev က in-app preview ပြပေးပါတယ်
// (real dev server မဟုတ်ပါ — Node မရှိပါ)။
export default defineConfig({
  plugins: [${plugin.$2}],
});
''';
}

String _readme(String name, ViteTemplate template) =>
    '''# $name

Vite + ${template.id} project — Mm Code terminal ကနေ
`npm create vite@latest $name -- --template ${template.id}` နဲ့
ဆောက်ထားတာပါ။

## Mm Code ထဲမှာ

- Editor မှာ file တွေ ပြင်ပြီး **Preview** နှိပ်ပါ
- Terminal: `npm install` (package download), `npm run dev`
  (in-app preview), `npm run build` (dist/index.html single-file)

## Computer မှာ (real Vite)

```bash
npm install
npm run dev
```

${template.isTypeScript ? 'TypeScript template ပါ — Mm Code preview က simple type stripping ပဲ လုပ်ပေးပါတယ်၊ type check အပြည့်က computer မှာ `npm run build` (tsc) နဲ့ စစ်ပါ။\n' : ''}''';

const String _gitignore = '''# Logs
logs
*.log
npm-debug.log*
yarn-debug.log*
yarn-error.log*
pnpm-debug.log*

node_modules
dist
dist-ssr
*.local

# Editor directories and files
.vscode/*
!.vscode/extensions.json
.idea
.DS_Store
*.suo
*.ntvs*
*.njsproj
*.sln
*.sw?
''';

String _tsconfig(ViteTemplate template) {
  final jsx = template.isReact ? ',\n    "jsx": "react-jsx"' : '';
  return '''{
  "compilerOptions": {
    "target": "ES2020",
    "module": "ESNext",
    "moduleResolution": "bundler",
    "strict": true,
    "skipLibCheck": true,
    "isolatedModules": true,
    "noEmit": true$jsx
  },
  "include": ["src", "vite.config.ts"]
}
''';
}

String _reactMain(bool ts) =>
    '''import React from 'react';
import ReactDOM from 'react-dom/client';
import App from './App.${ts ? 'tsx' : 'jsx'}';
import './index.css';

// Computer မှာ Vite dev server က ဒီ file ကနေ စပါတယ်။
// Mm Code Preview က src/App.${ts ? 'tsx' : 'jsx'} ကို တိုက်ရိုက် ပြပေးပါတယ်။
ReactDOM.createRoot(document.getElementById('root')${ts ? '!' : ''}).render(
  <React.StrictMode>
    <App />
  </React.StrictMode>,
);
''';

String _reactApp(String name, bool ts) => ts
    ? '''import { useState } from 'react';
import './App.css';

// $name — ဒီမှာ code ပြင်ပြီး Preview နှိပ်ပါ။
// Mm Code preview က TypeScript type တွေကို simple stripping
// လုပ်ပေးပါတယ် (tsc အပြည့် မဟုတ်ပါ)။
function App(): JSX.Element {
  const [count, setCount] = useState<number>(0);
  const label: string = 'နှိပ်ကြည့်ပါ';

  return (
    <div className="app">
      <h1>$name</h1>
      <p>ခလုတ် နှိပ်တာ {count} ကြိမ် ရှိပါပြီ။</p>
      <button onClick={() => setCount(count + 1)}>{label}</button>
    </div>
  );
}

export default App;
'''
    : '''import { useState } from 'react';
import './App.css';

// $name — ဒီမှာ code ပြင်ပြီး Preview နှိပ်ပါ။
function App() {
  const [count, setCount] = useState(0);

  return (
    <div className="app">
      <h1>$name</h1>
      <p>ခလုတ် နှိပ်တာ {count} ကြိမ် ရှိပါပြီ။</p>
      <button onClick={() => setCount(count + 1)}>နှိပ်ကြည့်ပါ</button>
    </div>
  );
}

export default App;
''';

const String _appCss = '''.app {
  font-family: sans-serif;
  padding: 24px;
  text-align: center;
}

button {
  padding: 10px 20px;
  font-size: 16px;
  border-radius: 8px;
}
''';

const String _indexCss = '''body {
  font-family: sans-serif;
  margin: 0;
}
''';

const String _vueMain = '''import { createApp } from 'vue';
import App from './App.vue';
import './index.css';

createApp(App).mount('#app');
''';

String _vueApp(String name, bool ts) =>
    '''<template>
  <div style="font-family: sans-serif; padding: 24px; text-align: center">
    <h1>$name</h1>
    <p>ခလုတ် နှိပ်တာ {{ count }} ကြိမ် ရှိပါပြီ။</p>
    <button @click="count++">နှိပ်ကြည့်ပါ</button>
  </div>
</template>

<script${ts ? ' lang="ts"' : ''}>
// Mm Code preview က <script setup> မ compile နိုင်လို့ Options API
// ပုံစံ သုံးထားပါတယ် — computer မှာ script setup ပြောင်းလို့ရပါတယ်။
export default {
  data()${ts ? ': { count: number }' : ''} {
    return { count: 0 };
  },
};
</script>

<style>
button {
  padding: 10px 20px;
  font-size: 16px;
  border-radius: 8px;
}
</style>
''';

String _vanillaMain(String name, bool ts) => ts
    ? '''import './style.css';

// $name — vanilla TypeScript. Mm Code preview က simple type
// stripping လုပ်ပေးပါတယ် (tsc အပြည့် မဟုတ်ပါ)။
let count: number = 0;

document.querySelector<HTMLDivElement>('#root')!.innerHTML = `
  <div class="app">
    <h1>$name</h1>
    <p>ခလုတ် နှိပ်တာ <span id="count">0</span> ကြိမ် ရှိပါပြီ။</p>
    <button id="btn">နှိပ်ကြည့်ပါ</button>
  </div>
`;

document.querySelector('#btn')!.addEventListener('click', () => {
  count = count + 1;
  document.querySelector('#count')!.textContent = String(count);
});
'''
    : '''import './style.css';

// $name — ဒီမှာ code ပြင်ပြီး Preview နှိပ်ပါ။
let count = 0;

document.querySelector('#root').innerHTML = `
  <div class="app">
    <h1>$name</h1>
    <p>ခလုတ် နှိပ်တာ <span id="count">0</span> ကြိမ် ရှိပါပြီ။</p>
    <button id="btn">နှိပ်ကြည့်ပါ</button>
  </div>
`;

document.querySelector('#btn').addEventListener('click', () => {
  count = count + 1;
  document.querySelector('#count').textContent = String(count);
});
''';

const String _vanillaCss = '''body {
  font-family: sans-serif;
  margin: 0;
}

.app {
  padding: 24px;
  text-align: center;
}

button {
  padding: 10px 20px;
  font-size: 16px;
  border-radius: 8px;
}
''';

/// Dependencies already bundled offline in the app — `npm
/// install` skips downloading them (preview reads the globals).
const Set<String> kBundledNpmPackages = {'react', 'react-dom', 'vue'};

/// Dev-tool packages that only make sense with Node on a
/// computer — `npm install` skips them with an honest note.
bool isDevOnlyNpmPackage(String name) =>
    name == 'vite' ||
    name == 'typescript' ||
    name.startsWith('@vitejs/') ||
    name.startsWith('@types/');

/// (dependencies, devDependencies) from a package.json text.
/// Empty maps when missing/unparseable.
(Map<String, String>, Map<String, String>) packageJsonDependencies(
  String? packageJson,
) {
  Map<String, String> read(Object? value) => value is Map
      ? value.map((k, v) => MapEntry(k.toString(), v.toString()))
      : {};
  if (packageJson == null) return ({}, {});
  try {
    final decoded = jsonDecode(packageJson);
    if (decoded is! Map) return ({}, {});
    return (read(decoded['dependencies']), read(decoded['devDependencies']));
  } catch (_) {
    return ({}, {});
  }
}

/// Scripts from a package.json text (for `npm run` listing).
Map<String, String> packageJsonScripts(String? packageJson) {
  if (packageJson == null) return {};
  try {
    final decoded = jsonDecode(packageJson);
    if (decoded is! Map || decoded['scripts'] is! Map) return {};
    return (decoded['scripts'] as Map).map(
      (k, v) => MapEntry(k.toString(), v.toString()),
    );
  } catch (_) {
    return {};
  }
}

/// Strip simple TypeScript annotations so .ts/.tsx scaffold code
/// can preview in-app. This is NOT a type checker and does not
/// handle advanced TS (enums, namespaces, decorators, complex
/// generics) — the UI/README label it as simple stripping.
///
/// Handles: `import type`, interface/type alias blocks, generic
/// call arguments (`useState<number>(`), `: Type` annotations
/// before `= , ) ; {`, `as Type` casts and non-null `!` before
/// `.`/`(`/`;`.
String stripSimpleTypeScript(String code) {
  var out = code;
  // import type ... from '...' / import { type X } handled by
  // leaving the import (preview strips framework imports anyway);
  // a bare `type` specifier inside braces is removed below.
  out = out.replaceAll(
    RegExp(r'''^[ \t]*import\s+type\s+[^;]*;?[ \t]*$''', multiLine: true),
    '',
  );
  out = out.replaceAll(RegExp(r'\{\s*type\s+'), '{ ');
  // interface Name { ... } blocks (brace-matched).
  out = _removeBlocks(
    out,
    RegExp(r'\binterface\s+\w+(?:\s+extends\s+[\w,\s]+)?\s*\{'),
  );
  // type Name = ...; aliases (up to the terminating semicolon at
  // brace depth 0 — simple version: first ';').
  out = out.replaceAll(
    RegExp(
      r'^[ \t]*(?:export\s+)?type\s+\w+(?:<[^>]*>)?\s*=[^;]*;[ \t]*$',
      multiLine: true,
    ),
    '',
  );
  // Generic call arguments: useState<number>( -> useState(
  out = out.replaceAllMapped(
    RegExp(r'(\b\w+)<[A-Za-z_][\w<>,\s\[\]|&.]*>(\s*\()'),
    (m) => '${m[1]}${m[2]}',
  );
  // : Type annotations before = , ) ; {
  out = out.replaceAllMapped(
    RegExp(
      r':\s*(?:[A-Za-z_$][\w$]*(?:\.[A-Za-z_$][\w$]*)*(?:<[^>]*>)?(?:\[\])?'
      r'(?:\s*\|\s*[A-Za-z_$][\w$]*(?:\[\])?)*)'
      r'(?=\s*(?:[=,);{]|=>))',
    ),
    (_) => '',
  );
  // Object type annotation: data(): { count: number } {
  out = out.replaceAllMapped(RegExp(r'\)\s*:\s*\{[^{}]*\}\s*\{'), (_) => ') {');
  // as Type casts.
  out = out.replaceAll(
    RegExp(r'\s+as\s+[A-Za-z_$][\w$]*(?:\.[A-Za-z_$][\w$]*)*(?:\[\])?'),
    '',
  );
  // Non-null assertion: expr!. / expr!( / expr!;
  out = out.replaceAllMapped(RegExp(r'([\w\)\]])!(?=[\.\(;])'), (m) => m[1]!);
  return out;
}

/// Remove `keyword ... { ... }` blocks matched by [start]
/// (which must end at the opening brace), brace-counting.
String _removeBlocks(String code, RegExp start) {
  var out = code;
  while (true) {
    final match = start.firstMatch(out);
    if (match == null) return out;
    var depth = 0;
    var end = -1;
    for (var i = match.end - 1; i < out.length; i++) {
      if (out[i] == '{') depth++;
      if (out[i] == '}') {
        depth--;
        if (depth == 0) {
          end = i + 1;
          break;
        }
      }
    }
    if (end < 0) return out;
    out = out.substring(0, match.start) + out.substring(end);
  }
}

/// Remove relative/css import lines (`import './style.css'`,
/// `import App from './App.jsx'`) — the in-app preview inlines
/// CSS itself and has no module loader for project files. Bare
/// package imports stay (npm registry rewrite handles them).
String stripRelativeImports(String code) {
  return code.replaceAll(
    RegExp(
      r'''^[ \t]*import\s+(?:[^'"]*\s+from\s+)?['"](?:\.|/)[^'"]*['"];?[ \t]*$''',
      multiLine: true,
    ),
    '',
  );
}

/// Body fragment of an index.html (script tags removed — the
/// preview/dist builder inlines the entry JS itself).
String htmlBodyFragment(String indexHtml) {
  final body = RegExp(
    r'<body[^>]*>([\s\S]*?)</body>',
    caseSensitive: false,
  ).firstMatch(indexHtml);
  var fragment = body?.group(1) ?? indexHtml;
  fragment = fragment.replaceAll(
    RegExp(r'<script[\s\S]*?</script>', caseSensitive: false),
    '',
  );
  return fragment.trim();
}

/// Human size like real vite build output: 1.23 kB / 456 B.
String formatBuildSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  return '${(bytes / 1024).toStringAsFixed(2)} kB';
}
