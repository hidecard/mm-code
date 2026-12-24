/// npm package support — pure logic (Smith, 2026-12-25:
/// "npm package တွေ ထပ် download လုပ်လို့ရချင်တာပါ terminal ကနေ").
///
/// Mechanism (honest, no fake Node):
///  * `npm install <pkg>` DOWNLOADS a browser ESM bundle of the
///    package from a CDN (jsDelivr `+esm`, esm.sh fallback) — this
///    needs INTERNET, and the UI/terminal must say so.
///  * The bundle is stored in the project as `vendor/<name>.js`
///    and recorded in `package.json` dependencies, so it persists
///    with the project and works offline afterwards.
///  * At preview/run time the vendor code is inlined into a small
///    registry (`__mmNpm['name']`) and learner imports are
///    rewritten to read from it:
///      import def from 'pkg'        -> const def = __mmNpm['pkg'].default ?? __mmNpm['pkg'];
///      import {a, b as c} from 'pkg' -> const {a, b: c} = __mmNpm['pkg'];
///      import * as ns from 'pkg'    -> const ns = __mmNpm['pkg'];
///      import 'pkg'                 -> (side effect: registry load only)
///    Vendor ESM `export` statements are transformed to registry
///    assignments; vendor imports of react/react-dom/vue read the
///    bundled globals, imports of other installed packages read
///    the registry (dependencies are installed recursively).
///  * Limits: packages needing Node APIs (fs, net, child_process)
///    or native code will not work in the browser sandbox — the
///    real error is shown, never hidden. Subpath imports
///    (`pkg/sub`) are not resolved; import the package root.
library;

import 'dart:convert';

/// Parsed `npm install` argument: `dayjs`, `dayjs@1.11.13`,
/// `@scope/name`, `@scope/name@2.0.0`.
class NpmSpec {
  final String name;
  final String? version;
  const NpmSpec(this.name, [this.version]);

  String get display => version == null ? name : '$name@$version';

  /// Project file the bundle is stored in.
  String get vendorPath => vendorPathFor(name);

  @override
  String toString() => display;
}

String vendorPathFor(String name) => 'vendor/$name.js';

final RegExp _npmNamePattern =
    RegExp(r'^(@[a-z0-9][a-z0-9._-]*/)?[a-z0-9][a-z0-9._-]*$');

/// Parse one install argument. Returns null for anything that is
/// not a single package name with an optional exact/range version
/// (URLs, paths, shell text are rejected — only validated specs
/// ever reach the CDN URL).
NpmSpec? parseNpmSpec(String raw) {
  final text = raw.trim().toLowerCase();
  if (text.isEmpty || text.length > 214) return null;
  String name = text;
  String? version;
  final at = text.lastIndexOf('@');
  if (at > 0) {
    name = text.substring(0, at);
    version = text.substring(at + 1);
    if (version.isEmpty ||
        !RegExp(r'^[\^~>=<]*[0-9][0-9a-zA-Z.+-]*$').hasMatch(version)) {
      return null;
    }
  }
  if (!_npmNamePattern.hasMatch(name)) return null;
  return NpmSpec(name, version);
}

/// CDN bundle URLs to try, in order. jsDelivr `+esm` returns a
/// single bundled ESM file; esm.sh `?bundle` is the fallback
/// (its entry may re-export — the service follows that).
List<String> npmBundleUrls(NpmSpec spec) {
  final pinned = spec.version == null
      ? spec.name
      : '${spec.name}@${spec.version!.replaceAll(RegExp(r'^[\^~]'), '')}';
  return [
    'https://cdn.jsdelivr.net/npm/$pinned/+esm',
    'https://esm.sh/$pinned?bundle&target=es2022',
  ];
}

/// Installed packages recorded in a project's files: package.json
/// dependencies that actually have a vendor bundle present.
/// Returns name -> version range from package.json.
Map<String, String> installedNpmPackages(Map<String, String> files) {
  final raw = files['package.json'];
  if (raw == null) return const {};
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return const {};
    final deps = decoded['dependencies'];
    if (deps is! Map) return const {};
    return {
      for (final e in deps.entries)
        if (files.containsKey(vendorPathFor('${e.key}')))
          '${e.key}': '${e.value}',
    };
  } catch (_) {
    return const {};
  }
}

/// Vendor bundles present in project files: name -> bundle code,
/// ordered so dependencies that other bundles import come first
/// (simple topological order; cycles keep file order).
Map<String, String> npmVendorBundles(Map<String, String> files) {
  final bundles = <String, String>{};
  for (final entry in files.entries) {
    final path = entry.key;
    if (path.startsWith('vendor/') && path.endsWith('.js')) {
      final name = path.substring(7, path.length - 3);
      if (_npmNamePattern.hasMatch(name)) bundles[name] = entry.value;
    }
  }
  // Topological sort by import references between bundles.
  final ordered = <String, String>{};
  final visiting = <String>{};
  void visit(String name) {
    if (ordered.containsKey(name) || !visiting.add(name)) return;
    for (final dep in vendorImportSpecifiers(bundles[name]!)) {
      if (bundles.containsKey(dep)) visit(dep);
    }
    visiting.remove(name);
    ordered[name] = bundles[name]!;
  }

  for (final name in bundles.keys) {
    visit(name);
  }
  return ordered;
}

/// Bare import specifiers referenced by a vendor bundle (used to
/// install dependencies recursively and to order the registry).
List<String> vendorImportSpecifiers(String code) {
  final specs = <String>{};
  final patterns = [
    RegExp(r'''\bfrom\s*["']([^"']+)["']'''),
    RegExp(r'''\bimport\s*["']([^"']+)["']'''),
    RegExp(r'''\bimport\s*\(\s*["']([^"']+)["']\s*\)'''),
  ];
  for (final pattern in patterns) {
    for (final match in pattern.allMatches(code)) {
      final spec = match.group(1)!;
      if (!spec.startsWith('.') && !spec.startsWith('/')) specs.add(spec);
    }
  }
  return specs.toList();
}

/// Root package name of a specifier (`@scope/name/sub` ->
/// `@scope/name`, `lodash/fp` -> `lodash`).
String npmRootName(String specifier) {
  final parts = specifier.split('/');
  if (specifier.startsWith('@') && parts.length >= 2) {
    return '${parts[0]}/${parts[1]}';
  }
  return parts.first;
}

/// Actual version inside a downloaded bundle, from the jsDelivr
/// header (`Original file: /npm/axios@1.23.0/index.js`) or an
/// esm.sh banner. Null when the bundle carries no version.
String? resolvedBundleVersion(String bundleCode, String packageName) {
  final header = bundleCode.length > 2000
      ? bundleCode.substring(0, 2000)
      : bundleCode;
  final match = RegExp(
    r'Original file: /npm/' +
        RegExp.escape(packageName) +
        r'@([0-9][0-9A-Za-z.+-]*)/',
  ).firstMatch(header);
  return match?.group(1);
}

/// package.json content with [spec] recorded in dependencies,
/// preserving other fields of an existing package.json.
/// [resolvedVersion] (from the downloaded bundle) wins over the
/// requested spec, so `npm install axios` records `^1.23.0`,
/// not `*` (Smith v1.3.1).
String mergePackageJson(String? existing, NpmSpec spec, String projectName,
    {String? resolvedVersion}) {
  Map<String, dynamic> root = {};
  if (existing != null && existing.trim().isNotEmpty) {
    try {
      final decoded = jsonDecode(existing);
      if (decoded is Map) {
        root = decoded.map((k, v) => MapEntry('$k', v));
      }
    } catch (_) {
      root = {};
    }
  }
  root.putIfAbsent('name', () => projectName);
  root.putIfAbsent('private', () => true);
  final deps = <String, dynamic>{};
  final old = root['dependencies'];
  if (old is Map) {
    for (final e in old.entries) {
      deps['${e.key}'] = e.value;
    }
  }
  final version = resolvedVersion ?? spec.version;
  deps[spec.name] = version == null ? '*' : '^$version';
  final sortedKeys = deps.keys.toList()..sort();
  root['dependencies'] = {for (final k in sortedKeys) k: deps[k]};
  return '${const JsonEncoder.withIndent('  ').convert(root)}\n';
}

/// package.json with [name] removed from dependencies.
String removeFromPackageJson(String? existing, String name) {
  if (existing == null) return '';
  try {
    final decoded = jsonDecode(existing);
    if (decoded is! Map) return existing;
    final root = decoded.map((k, v) => MapEntry('$k', v));
    final deps = root['dependencies'];
    if (deps is Map) {
      final copy = <String, dynamic>{
        for (final e in deps.entries)
          if ('${e.key}' != name) '${e.key}': e.value,
      };
      root['dependencies'] = copy;
    }
    return '${const JsonEncoder.withIndent('  ').convert(root)}\n';
  } catch (_) {
    return existing;
  }
}

// ---------------------------------------------------------------------------
// Import/export rewriting
// ---------------------------------------------------------------------------

String _registryRef(String name) => '__mmNpm[${jsonEncode(name)}]';

/// JS expression for an imported module: bundled framework globals
/// for react/react-dom/vue, registry entry otherwise. Throws a
/// clear runtime error when the package was not installed, so the
/// learner sees "npm install x" guidance instead of undefined.
String _moduleExpr(String specifier) {
  switch (specifier) {
    case 'react':
      return 'React';
    case 'react-dom':
    case 'react-dom/client':
      return 'ReactDOM';
    case 'vue':
      return 'Vue';
    default:
      final root = npmRootName(specifier);
      return '(__mmNpm[${jsonEncode(root)}] ?? '
          '(()=>{throw new Error(${jsonEncode('Package "$root" is not installed. Run: npm install $root (Terminal) / Terminal မှာ npm install $root လုပ်ပါ')})})())';
  }
}

/// Convert one import clause (`def`, `{a, b as c}`, `* as ns`,
/// `def, {a}`, `def, * as ns`) into const declarations reading
/// from [expr].
String _importClauseToJs(String clause, String expr) {
  final out = StringBuffer();
  var rest = clause.trim();
  // Namespace part.
  final nsMatch = RegExp(r'\*\s+as\s+([A-Za-z_$][\w$]*)').firstMatch(rest);
  String? nsName;
  if (nsMatch != null) {
    nsName = nsMatch.group(1);
    rest = rest.replaceRange(nsMatch.start, nsMatch.end, '').trim();
    rest = rest.replaceAll(RegExp(r'^,|,$'), '').trim();
  }
  // Named part.
  String? named;
  final braceStart = rest.indexOf('{');
  if (braceStart >= 0) {
    final braceEnd = rest.lastIndexOf('}');
    named = rest.substring(braceStart + 1, braceEnd).trim();
    rest = (rest.substring(0, braceStart) + rest.substring(braceEnd + 1))
        .replaceAll(RegExp(r'^[\s,]+|[\s,]+$'), '')
        .trim();
  }
  final defaultName = rest.isEmpty ? null : rest;
  if (defaultName != null &&
      RegExp(r'^[A-Za-z_$][\w$]*$').hasMatch(defaultName)) {
    out.writeln(
        'const $defaultName = ($expr).default ?? ($expr);');
  }
  if (nsName != null) {
    out.writeln('const $nsName = $expr;');
  }
  if (named != null && named.isNotEmpty) {
    final parts = named
        .split(',')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .map((p) {
      final m = RegExp(r'^([A-Za-z_$][\w$]*)\s+as\s+([A-Za-z_$][\w$]*)$')
          .firstMatch(p);
      return m == null ? p : '${m.group(1)}: ${m.group(2)}';
    }).join(', ');
    out.writeln('const {$parts} = $expr;');
  }
  return out.toString();
}

final RegExp _importFromPattern = RegExp(
  r'''^[ \t]*import[ \t]+([\w\s{},*]+?)[ \t]+from[ \t]*["']([^"']+)["'];?[ \t]*$''',
  multiLine: true,
);
final RegExp _importSideEffectPattern = RegExp(
  r'''^[ \t]*import[ \t]*["']([^"']+)["'];?[ \t]*$''',
  multiLine: true,
);

/// Rewrite learner/vendor `import ... from 'pkg'` lines to
/// registry reads. Relative imports (`./x`) are left untouched
/// (they error visibly — multi-file module graphs are not
/// resolved; import installed packages or use one file).
String rewriteNpmImports(String code) {
  var out = code.replaceAllMapped(_importFromPattern, (match) {
    final specifier = match.group(2)!;
    if (specifier.startsWith('.') || specifier.startsWith('/')) {
      // Relative import (./App.jsx, ../components/X): the preview
      // runs the entry file in one classic script, so the import
      // declaration itself must go (it is a SyntaxError there).
      // Components defined in the same file keep working; a truly
      // external component surfaces as a visible ReferenceError.
      return '// (relative import stripped for preview: $specifier)';
    }
    return _importClauseToJs(match.group(1)!, _moduleExpr(specifier));
  });
  out = out.replaceAllMapped(_importSideEffectPattern, (match) {
    final specifier = match.group(1)!;
    if (specifier.startsWith('.') || specifier.startsWith('/')) {
      // e.g. import './index.css' — CSS is inlined by the caller.
      return '// (relative import stripped for preview: $specifier)';
    }
    // Evaluating the expression loads (and validates) the package.
    return 'void (${_moduleExpr(specifier)});';
  });
  return out;
}

/// Transform a vendor ESM bundle into a registry assignment:
/// imports rewritten, exports collected into `__exports`.
String wrapVendorBundle(String name, String code) {
  var js = rewriteNpmImports(code);
  final exportedNames = <String>[];

  // export default <expr>;  (also `export default function/class`)
  js = js.replaceAllMapped(
    RegExp(r'\bexport\s+default\s+(function|class)\s+([A-Za-z_$][\w$]*)'),
    (m) {
      exportedNames.add('default:${m.group(2)}');
      return '${m.group(1)} ${m.group(2)}';
    },
  );
  js = js.replaceAllMapped(
    RegExp(r'\bexport\s+default\s+'),
    (_) => '__exports.default = ',
  );
  // export { a, b as c } from 'pkg'  (re-export; before plain {})
  js = js.replaceAllMapped(
    RegExp(r'''\bexport\s*\{([^}]*)\}\s*from\s*["']([^"']+)["'];?'''),
    (m) {
      final expr = _moduleExpr(m.group(2)!);
      final parts = m.group(1)!.split(',').map((e) => e.trim()).where(
            (e) => e.isNotEmpty,
          );
      return parts.map((part) {
        final as =
            RegExp(r'^([A-Za-z_$][\w$]*)\s+as\s+([A-Za-z_$][\w$]*)$')
                .firstMatch(part);
        if (as != null) {
          return '__exports.${as.group(2)} = ($expr).${as.group(1)};';
        }
        return '__exports.$part = ($expr).$part;';
      }).join('\n');
    },
  );
  // export { a, b as c, d as default };
  js = js.replaceAllMapped(
    RegExp(r'\bexport\s*\{([^}]*)\}\s*;?'),
    (m) {
      final parts = m.group(1)!.split(',').map((p) => p.trim()).where(
            (p) => p.isNotEmpty,
          );
      return parts.map((p) {
        final as = RegExp(r'^([A-Za-z_$][\w$]*)\s+as\s+([A-Za-z_$][\w$]*)$')
            .firstMatch(p);
        if (as != null) return '__exports.${as.group(2)} = ${as.group(1)};';
        return '__exports.$p = $p;';
      }).join('\n');
    },
  );
  // export * from 'pkg'  /  export * as ns from 'pkg'
  js = js.replaceAllMapped(
    RegExp(r'''\bexport\s+\*(?:\s+as\s+([A-Za-z_$][\w$]*))?\s+from\s*["']([^"']+)["'];?'''),
    (m) {
      final expr = _moduleExpr(m.group(2)!);
      final ns = m.group(1);
      return ns == null
          ? 'Object.assign(__exports, $expr);'
          : '__exports.$ns = $expr;';
    },
  );
  // export const/let/var/function/class NAME
  js = js.replaceAllMapped(
    RegExp(
        r'\bexport\s+(const|let|var|function|class|async\s+function)\s+([A-Za-z_$][\w$]*)'),
    (m) {
      exportedNames.add(m.group(2)!);
      return '${m.group(1)} ${m.group(2)}';
    },
  );

  final tail = exportedNames.map((n) {
    if (n.startsWith('default:')) {
      return '__exports.default = ${n.substring(8)};';
    }
    return '__exports.$n = $n;';
  }).join('\n');

  return '''
${_registryRef(name)} = (function () {
  const __exports = {};
  const module = { exports: __exports };
  const exports = __exports;
$js
$tail
  return module.exports !== __exports ? module.exports : __exports;
})();''';
}

/// Registry bootstrap + all vendor bundles, in dependency order.
/// Prepend to learner code (after framework globals exist).
String buildNpmRegistryJs(Map<String, String> bundles) {
  if (bundles.isEmpty) return '';
  final buffer = StringBuffer('const __mmNpm = {};\n');
  for (final entry in bundles.entries) {
    buffer.writeln(wrapVendorBundle(entry.key, entry.value));
  }
  return buffer.toString();
}

/// Full transform for learner JS/React/Vue code that may import
/// installed npm packages: registry first, then rewritten code.
/// Returns [code] unchanged when there are no bundles and no
/// bare imports to rewrite... imports of missing packages still
/// rewrite to the clear "not installed" error.
String applyNpmImports(String code, Map<String, String> bundles) {
  final stripped = stripModuleExports(code);
  final hasBareImport = _importFromPattern.hasMatch(stripped) ||
      _importSideEffectPattern.hasMatch(stripped);
  if (bundles.isEmpty && !hasBareImport) return stripped;
  final registry = bundles.isEmpty
      ? 'const __mmNpm = {};\n'
      : buildNpmRegistryJs(bundles);
  return '$registry${rewriteNpmImports(stripped)}';
}

/// Strip ES-module `export` syntax from learner entry/component
/// code so it can run in the preview's classic script (Smith
/// phone v1.3.2: src/App.jsx with `export default App` ->
/// SyntaxError: Unexpected token 'export').
///
///  * `export default function App() {}` -> declaration kept,
///    `__mmDefaultExport` alias appended
///  * `export default <expr>;` -> `const __mmDefaultExport = <expr>;`
///  * `export const/function/class NAME` -> declaration kept
///  * `export { a, b as default };` -> removed / alias
///  * `export { a } from 'pkg'` -> const read from the registry
///  * `export * from 'pkg'` -> side-effect load only
String stripModuleExports(String code) {
  var js = code;
  String? defaultName;

  // export { a, b as c } from 'pkg'
  js = js.replaceAllMapped(
    RegExp(r'''^[ \t]*export[ \t]*\{([^}]*)\}[ \t]*from[ \t]*["']([^"']+)["'];?[ \t]*$''',
        multiLine: true),
    (m) {
      final specifier = m.group(2)!;
      if (specifier.startsWith('.') || specifier.startsWith('/')) {
        return '// (re-export stripped for preview: $specifier)';
      }
      return _importClauseToJs('{${m.group(1)}}', _moduleExpr(specifier));
    },
  );
  // export * as ns from 'pkg' / export * from 'pkg'
  js = js.replaceAllMapped(
    RegExp(r'''^[ \t]*export[ \t]+\*(?:[ \t]+as[ \t]+([A-Za-z_$][\w$]*))?[ \t]+from[ \t]*["']([^"']+)["'];?[ \t]*$''',
        multiLine: true),
    (m) {
      final specifier = m.group(2)!;
      if (specifier.startsWith('.') || specifier.startsWith('/')) {
        return '// (re-export stripped for preview: $specifier)';
      }
      final expr = _moduleExpr(specifier);
      final ns = m.group(1);
      return ns == null ? 'void ($expr);' : 'const $ns = $expr;';
    },
  );
  // export default function/class/async function NAME
  js = js.replaceAllMapped(
    RegExp(r'^[ \t]*export[ \t]+default[ \t]+(async[ \t]+function|function|class)[ \t]+([A-Za-z_$][\w$]*)',
        multiLine: true),
    (m) {
      defaultName = m.group(2);
      return '${m.group(1)} ${m.group(2)}';
    },
  );
  // export default function/class (anonymous) -> const App =
  js = js.replaceAllMapped(
    RegExp(r'^[ \t]*export[ \t]+default[ \t]+(async[ \t]+function|function|class)(?=[ \t]*[(<{])',
        multiLine: true),
    (m) => 'const App = ${m.group(1)}',
  );
  // export default <expr>
  js = js.replaceAllMapped(
    RegExp(r'^[ \t]*export[ \t]+default[ \t]+', multiLine: true),
    (_) => 'const __mmDefaultExport = ',
  );
  // export { a, b as c, d as default };
  js = js.replaceAllMapped(
    RegExp(r'^[ \t]*export[ \t]*\{([^}]*)\}[ \t]*;?[ \t]*$', multiLine: true),
    (m) {
      final out = <String>[];
      for (final part in m.group(1)!.split(',').map((e) => e.trim())) {
        if (part.isEmpty) continue;
        final as =
            RegExp(r'^([A-Za-z_$][\w$]*)\s+as\s+([A-Za-z_$][\w$]*)$')
                .firstMatch(part);
        if (as != null && as.group(2) == 'default') {
          out.add('const __mmDefaultExport = ${as.group(1)};');
        }
        // Named local exports need no code in a classic script.
      }
      return out.join('\n');
    },
  );
  // export const/let/var/function/class/async function NAME
  js = js.replaceAllMapped(
    RegExp(r'^[ \t]*export[ \t]+(?=(?:const|let|var|function|class|async[ \t]+function)\b)',
        multiLine: true),
    (_) => '',
  );
  if (defaultName != null) {
    js = '$js\nconst __mmDefaultExport = $defaultName;\n';
  }
  return js;
}

/// Registry prelude to place BEFORE learner code: vendor bundles,
/// or an empty registry when learner code imports a package that
/// is not installed (so the clear not-installed error can throw).
String npmRegistryPrelude(String learnerCode, Map<String, String> bundles) {
  if (bundles.isNotEmpty) return buildNpmRegistryJs(bundles);
  final hasBareImport = _importFromPattern.hasMatch(learnerCode) ||
      _importSideEffectPattern.hasMatch(learnerCode);
  return hasBareImport ? 'const __mmNpm = {};\n' : '';
}

/// Burmese explanation for a real npm download error, or ''.
String explainNpmError(String error) {
  final e = error.toLowerCase();
  if (e.contains('socket') ||
      e.contains('failed host lookup') ||
      e.contains('connection') ||
      e.contains('network') ||
      e.contains('timed out') ||
      e.contains('timeout')) {
    return 'Internet မရှိလို့ download မရပါ။ npm install လုပ်ဖို့ '
        'internet လိုပါတယ် — connection စစ်ပြီး ထပ်ကြိုးစားပါ။ '
        '(No internet: npm install downloads the package.)';
  }
  if (e.contains('404')) {
    return 'Package ကို ရှာမတွေ့ပါ (404)။ နာမည်/ဗားရှင်း စာလုံးပေါင်း '
        'စစ်ပါ။ (Package or version not found.)';
  }
  if (e.contains('too large')) {
    return 'Package bundle က ကြီးလွန်းလို့ မသိမ်းပါ (limit ကျော်နေတယ်)။ '
        '(Bundle too large for the in-app limit.)';
  }
  return '';
}
