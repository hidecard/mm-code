/// Python Packages (pip) screen: micropip.install via Pyodide.
///
/// Honesty: installing downloads wheels from the internet (Pyodide
/// CDN / PyPI) — the screen says so up front, shows the real
/// micropip result/error with a Burmese explanation, and never
/// claims success it did not get. Installed specs persist in the
/// settings table (`pipPackages`) and are re-installed when Python
/// restarts (also needs internet; see PythonRunner.packagesToRestore).
library;

import 'package:flutter/material.dart';

import '../app.dart';
import '../domain/pip_packages.dart';
import '../runtime/python_runner.dart';

const String kPipPackagesSettingKey = 'pipPackages';

class PackagesScreen extends StatefulWidget {
  final PythonRunner runner;
  const PackagesScreen({super.key, required this.runner});

  @override
  State<PackagesScreen> createState() => _PackagesScreenState();
}

class _PackagesScreenState extends State<PackagesScreen> {
  final TextEditingController _nameController = TextEditingController();
  List<String> _savedSpecs = const [];
  List<PipPackage> _installed = const [];
  String? _busySpec;
  String _log = '';
  bool _loadingList = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final state = AppScope.of(context);
    final saved = decodePackageList(
        await state.repo.getSetting(kPipPackagesSettingKey));
    if (!mounted) return;
    setState(() => _savedSpecs = saved);
    final installed = await widget.runner.listPackages();
    if (!mounted) return;
    setState(() {
      _installed = installed;
      _loadingList = false;
    });
  }

  Future<void> _persist(List<String> specs) async {
    final state = AppScope.of(context);
    await state.repo
        .setSetting(kPipPackagesSettingKey, encodePackageList(specs));
    widget.runner.packagesToRestore = specs;
    if (mounted) setState(() => _savedSpecs = specs);
  }

  Future<void> _install(String rawSpec) async {
    final s = AppScope.of(context).s;
    final spec = normalizePackageSpec(rawSpec);
    if (spec == null) {
      setState(() => _log = s.tr(
            'Package နာမည် မမှန်ပါ။ ဥပမာ — numpy, pandas, requests',
            'Invalid package name. Example: numpy, pandas, requests',
          ));
      return;
    }
    setState(() {
      _busySpec = spec;
      _log = s.tr(
        '$spec ကို download လုပ်ပြီး install လုပ်နေပါသည်… (internet လိုပါတယ်)',
        'Downloading and installing $spec… (internet required)',
      );
    });
    final result = await widget.runner.installPackage(spec);
    if (!mounted) return;
    if (result.ok) {
      await _persist(upsertPackageSpec(_savedSpecs, spec));
      if (!mounted) return;
      setState(() {
        _installed = result.installed;
        _busySpec = null;
        _log = s.tr(
          '$spec install ပြီးပါပြီ။ Python code မှာ import ${packageNameOf(spec).replaceAll('-', '_')} လို့ သုံးနိုင်ပါပြီ။',
          '$spec installed. Use it with: import ${packageNameOf(spec).replaceAll('-', '_')}',
        );
      });
    } else {
      final explain = explainPipError(result.error);
      setState(() {
        if (result.installed.isNotEmpty) _installed = result.installed;
        _busySpec = null;
        _log = [
          s.tr('$spec install မရပါ။', 'Could not install $spec.'),
          if (explain.isNotEmpty) explain,
          result.error,
        ].join('\n\n');
      });
    }
  }

  Future<void> _forget(String spec) async {
    // micropip has no uninstall; forgetting only stops the
    // re-install on Python restart. Say so honestly.
    await _persist(removePackageSpec(_savedSpecs, spec));
    if (!mounted) return;
    final s = AppScope.of(context).s;
    setState(() => _log = s.tr(
          '$spec ကို စာရင်းက ဖျက်လိုက်ပါပြီ။ အခု session မှာ ဆက်ရှိနေပြီး Python restart လုပ်မှ ပျောက်မယ် (micropip မှာ uninstall မရှိပါ)။',
          '$spec removed from the saved list. It stays for this session and disappears on Python restart (micropip has no uninstall).',
        ));
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final busy = _busySpec != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(s.tr('Python Packages (pip)', 'Python Packages (pip)')),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(s.tr(
                'Package install လုပ်ဖို့ internet လိုပါတယ် — wheel တွေကို download လုပ်ရတာပါ။ '
                'Pure-Python package နဲ့ Pyodide အတွက် build လုပ်ထားတဲ့ package (numpy, pandas စသည်) ပဲ ရပါတယ်။ '
                'Install လုပ်ထားတာတွေကို မှတ်ထားပြီး Python ပြန်စတိုင်း ပြန် install လုပ်ပေးမယ် (internet ထပ်လိုပါတယ်)။',
                'Installing downloads wheels, so internet is required. '
                    'Only pure-Python packages and Pyodide-built packages '
                    '(numpy, pandas, …) can install. Installed packages are '
                    'remembered and re-installed when Python restarts '
                    '(internet needed again).',
              )),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _nameController,
                  enabled: !busy,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: s.tr('Package နာမည်', 'Package name'),
                    hintText: 'numpy',
                    border: const OutlineInputBorder(),
                  ),
                  onSubmitted: (v) {
                    if (!busy) _install(v);
                  },
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: busy ? null : () => _install(_nameController.text),
                icon: busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.download_outlined),
                label: Text(s.tr('Install', 'Install')),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            s.tr('အသုံးများသော package များ', 'Popular packages'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          for (final pick in kPipQuickPicks)
            ListTile(
              dense: true,
              title: Text(pick.name,
                  style: const TextStyle(fontFamily: 'monospace')),
              subtitle: Text(state.myanmar ? pick.noteMm : pick.noteEn),
              trailing: _busySpec == pick.name
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : IconButton(
                      icon: const Icon(Icons.download_outlined),
                      tooltip: 'pip install ${pick.name}',
                      onPressed: busy ? null : () => _install(pick.name),
                    ),
            ),
          const SizedBox(height: 16),
          Text(
            s.tr('မှတ်ထားသော package များ', 'Saved packages'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (_savedSpecs.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(s.tr(
                'မရှိသေးပါ။ အပေါ်ကနေ install လုပ်ပါ။',
                'None yet. Install one above.',
              )),
            ),
          for (final spec in _savedSpecs)
            ListTile(
              dense: true,
              leading: const Icon(Icons.inventory_2_outlined),
              title: Text(spec,
                  style: const TextStyle(fontFamily: 'monospace')),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: s.tr('စာရင်းက ဖျက်မယ်', 'Remove from saved list'),
                onPressed: busy ? null : () => _forget(spec),
              ),
            ),
          const SizedBox(height: 16),
          Text(
            s.tr('အခု Python မှာ ရှိနေသော package များ',
                'Installed in Python now'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (_loadingList)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_installed.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(s.tr(
                'မတွေ့ပါ (micropip download မရရင် internet စစ်ပါ)။',
                'None found (if micropip could not download, check internet).',
              )),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final pkg in _installed)
                  Chip(label: Text(pkg.toString())),
              ],
            ),
          if (_log.isNotEmpty) ...[
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: SelectableText(_log),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
