/// Python package (pip) support via Pyodide micropip — pure logic.
///
/// Honesty rules (Smith, 2026-12-24: "Pip install လဲ လုပ်လို့ရချင်တာပါ"):
///  * Installing needs INTERNET. Pyodide's micropip downloads wheels
///    from the Pyodide CDN / PyPI at install time; nothing is bundled
///    and nothing is faked. The UI must say so before installing.
///  * Only pure-Python wheels and packages Pyodide has built for
///    WebAssembly can install. Native packages without a Pyodide
///    build (e.g. many C-extension packages) fail with a real
///    micropip error, explained in Burmese by [explainPipError].
///  * Installed packages live in the Python worker's memory. They
///    vanish when the worker restarts, so the app persists the list
///    ([encodePackageList]) and re-installs on Python start — which
///    needs internet again. Offline re-install fails honestly.
///  * `requests`/`httpx` install, but real HTTP from the browser
///    sandbox is limited by CORS: most sites will block it. The
///    quick-pick note says so instead of promising it works.
library;

import 'dart:convert';

/// One installed package as reported by micropip.list().
class PipPackage {
  final String name;
  final String version;
  const PipPackage(this.name, this.version);

  @override
  bool operator ==(Object other) =>
      other is PipPackage && other.name == name && other.version == version;

  @override
  int get hashCode => Object.hash(name, version);

  @override
  String toString() => version.isEmpty ? name : '$name $version';
}

/// Result of one micropip.install call. [error] is the real
/// micropip/Pyodide error text when [ok] is false — never invented.
class PipInstallResult {
  final String spec;
  final bool ok;
  final String error;
  final List<PipPackage> installed;
  const PipInstallResult({
    required this.spec,
    required this.ok,
    this.error = '',
    this.installed = const [],
  });
}

/// A quick-pick package shown in the Packages UI.
class PipQuickPick {
  final String name;
  final String noteMm;
  final String noteEn;
  const PipQuickPick(this.name, this.noteMm, this.noteEn);
}

/// Packages verified present in the bundled pyodide-lock.json
/// (Pyodide 314.0.8): numpy, pandas, matplotlib, requests,
/// beautifulsoup4, sympy, pillow. They still download on install.
const List<PipQuickPick> kPipQuickPicks = [
  PipQuickPick('numpy', 'ကိန်းဂဏန်း array တွက်ချက်မှု', 'Numeric arrays'),
  PipQuickPick('pandas', 'ဇယား data analysis', 'Table data analysis'),
  PipQuickPick(
      'matplotlib', 'graph ဆွဲရန် (ပုံ file သိမ်းလို့ရ)', 'Charts (save as image file)'),
  PipQuickPick('beautifulsoup4', 'HTML parse လုပ်ရန်', 'Parse HTML'),
  PipQuickPick('sympy', 'သင်္ချာ symbolic တွက်ချက်မှု', 'Symbolic maths'),
  PipQuickPick('pillow', 'ပုံ ပြင်ဆင်ရန်', 'Image processing'),
  PipQuickPick(
    'requests',
    'HTTP တောင်းဆိုရန် — browser CORS ကြောင့် site အများစု ပိတ်ထားနိုင်တယ်',
    'HTTP requests — most sites block browser CORS, may fail',
  ),
];

final RegExp _specPattern = RegExp(
  r'^[A-Za-z0-9][A-Za-z0-9._-]*(\[[A-Za-z0-9,._-]+\])?'
  r'\s*((==|>=|<=|~=|!=|>|<)\s*[A-Za-z0-9][A-Za-z0-9.!+_-]*)?$',
);

/// Normalizes a learner-typed package spec (" NumPy " -> "numpy",
/// "pandas == 3.0.2" kept). Returns null when the text is not a
/// plausible single package spec (URLs, paths, shell text, multiple
/// packages) — micropip only ever receives validated specs.
String? normalizePackageSpec(String raw) {
  final text = raw.trim();
  if (text.isEmpty || text.length > 100) return null;
  if (!_specPattern.hasMatch(text)) return null;
  // Name part lowercased, extras/specifier preserved.
  final match = RegExp(r'^([A-Za-z0-9][A-Za-z0-9._-]*)').firstMatch(text)!;
  final name = match.group(1)!.toLowerCase().replaceAll('_', '-');
  final rest = text.substring(match.end).trim();
  return rest.isEmpty ? name : '$name$rest';
}

/// Package name part of a normalized spec ("numpy==2.4" -> "numpy").
String packageNameOf(String spec) {
  final match = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*').firstMatch(spec.trim());
  return (match?.group(0) ?? spec).toLowerCase().replaceAll('_', '-');
}

/// Persisted installed-spec list (settings table, JSON array).
String encodePackageList(List<String> specs) =>
    jsonEncode(specs.map(normalizePackageSpec).whereType<String>().toList());

List<String> decodePackageList(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const [];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    final seen = <String>{};
    return [
      for (final item in decoded)
        if (normalizePackageSpec('$item') case final spec?)
          if (seen.add(packageNameOf(spec))) spec,
    ];
  } catch (_) {
    return const [];
  }
}

/// Add/replace a spec in the persisted list (one entry per package).
List<String> upsertPackageSpec(List<String> specs, String spec) {
  final normalized = normalizePackageSpec(spec);
  if (normalized == null) return specs;
  final name = packageNameOf(normalized);
  return [
    for (final s in specs)
      if (packageNameOf(s) != name) s,
    normalized,
  ];
}

List<String> removePackageSpec(List<String> specs, String name) => [
      for (final s in specs)
        if (packageNameOf(s) != packageNameOf(name)) s,
    ];

/// Parse micropip.list() output forwarded from the worker:
/// [{"name":"numpy","version":"2.4.6"}, ...]. Tolerant: garbage
/// entries are skipped, never a crash.
List<PipPackage> parseInstalledPackages(Object? decoded) {
  if (decoded is! List) return const [];
  final out = <PipPackage>[];
  for (final item in decoded) {
    if (item is Map) {
      final name = '${item['name'] ?? ''}'.trim();
      if (name.isEmpty) continue;
      out.add(PipPackage(name, '${item['version'] ?? ''}'.trim()));
    } else if (item is String && item.trim().isNotEmpty) {
      out.add(PipPackage(item.trim(), ''));
    }
  }
  out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return out;
}

/// Burmese explanation for a real micropip error, or '' when the
/// error is not recognized (UI then shows the raw error only).
String explainPipError(String error) {
  final e = error.toLowerCase();
  if (e.contains('failed to fetch') ||
      e.contains('networkerror') ||
      e.contains('load failed') ||
      e.contains('err_internet') ||
      e.contains('err_name_not_resolved')) {
    return 'Internet မရှိလို့ download မရပါ။ Package install လုပ်ဖို့ '
        'internet လိုပါတယ် — connection စစ်ပြီး ထပ်ကြိုးစားပါ။ '
        '(No internet: installing packages downloads them, '
        'check your connection and try again.)';
  }
  if (e.contains('no matching distribution') ||
      e.contains('could not find a version') ||
      e.contains('no such package') ||
      e.contains('not found') ||
      e.contains('pure python')) {
    return 'ဒီ package ကို ရှာမတွေ့ပါ။ နာမည် စာလုံးပေါင်း စစ်ပါ။ '
        'C extension ပါတဲ့ package တချို့က Pyodide (WebAssembly) '
        'အတွက် build မရှိရင် install လုပ်လို့ မရပါ — pure-Python '
        'package နဲ့ Pyodide built-in package တွေပဲ ရပါတယ်။ '
        '(Package not found, or no WebAssembly build exists for it.)';
  }
  if (e.contains('cors') || e.contains('cross-origin')) {
    return 'Browser ရဲ့ CORS စည်းမျဉ်းကြောင့် ပိတ်ခံရပါတယ်။ '
        'Package install/download ကို site က ခွင့်မပြုတာပါ။ '
        '(Blocked by browser CORS rules.)';
  }
  if (e.contains('already installed') || e.contains('already satisfied')) {
    return 'ဒီ package က install လုပ်ပြီးသားပါ။ '
        '(Already installed.)';
  }
  if (e.contains('wheel') && e.contains('not supported')) {
    return 'ဒီ package ရဲ့ wheel က ဒီ platform (WebAssembly) နဲ့ '
        'မကိုက်ပါ။ (Wheel not supported on this platform.)';
  }
  return '';
}
