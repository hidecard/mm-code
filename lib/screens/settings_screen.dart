import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:url_launcher/url_launcher.dart';

import '../app.dart';
import '../domain/editor_settings.dart';
import '../domain/extensions.dart';
import '../domain/licence.dart';
import '../widgets/common.dart';
import 'diagnostics_screen.dart';
import 'extensions_screen.dart';
import 'github_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

String _themeLabel(EditorThemeId theme) {
  switch (theme) {
    case EditorThemeId.tokyoNight:
      return 'Tokyo Night';
    case EditorThemeId.darkPlus:
      return 'Dark+';
    case EditorThemeId.monokai:
      return 'Monokai';
    case EditorThemeId.githubLight:
      return 'GitHub Light';
  }
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _licenceController = TextEditingController();
  bool _licenceLoaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_licenceLoaded) {
      _licenceLoaded = true;
      _licenceController.text = AppScope.of(context).licenceKey ?? '';
    }
  }

  @override
  void dispose() {
    _licenceController.dispose();
    super.dispose();
  }

  Future<void> _saveLicence() async {
    final state = AppScope.of(context);
    final s = state.s;
    final raw = _licenceController.text.trim();
    if (raw.isEmpty) {
      await state.setLicence(null);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(s.licenceSaved)));
      }
      return;
    }
    final verdict = state.checkLicence(raw);
    if (verdict != LicenceVerdict.valid) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            verdict == LicenceVerdict.wrongDevice
                ? s.licenceWrongDevice
                : s.licenceInvalid,
          ),
        ),
      );
      return;
    }
    final normalized = normalizeLicence(raw);
    _licenceController.text = normalized;
    await state.setLicence(normalized);
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(s.licenceSaved)));
    }
  }

  Future<void> _backup() async {
    final state = AppScope.of(context);
    final s = state.s;
    try {
      final location = await getSaveLocation(
        acceptedTypeGroups: const [
          XTypeGroup(label: 'Mm Code backup', extensions: ['db']),
        ],
        suggestedName: 'mm-code-backup.db',
      );
      if (location == null) return;
      await state.repo.exportBackupTo(location.path);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(s.backupDone)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(s.exportFailed)));
      }
    }
  }

  Future<void> _restore() async {
    final state = AppScope.of(context);
    final s = state.s;
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Mm Code backup', extensions: ['db']),
      ],
    );
    if (file == null || !mounted) return;
    final confirmed = await confirmDialog(
      context,
      s: s,
      message: s.restoreConfirm,
      confirmLabel: s.restore,
    );
    if (!confirmed || !mounted) return;
    final ok = await state.repo.importBackupFrom(file.path);
    if (!mounted) return;
    if (ok) {
      await state.reloadFromDb();
      _licenceController.text = state.licenceKey ?? '';
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(s.restoreDone)));
      }
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(s.restoreFailed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    return Scaffold(
      appBar: AppBar(title: Text(s.settings)),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          MediaQuery.sizeOf(context).width > 900
              ? (MediaQuery.sizeOf(context).width - 900) / 2
              : 0,
          0,
          MediaQuery.sizeOf(context).width > 900
              ? (MediaQuery.sizeOf(context).width - 900) / 2
              : 0,
          24,
        ),
        children: [
          SectionHeader(text: s.language),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('မြန်မာ')),
                ButtonSegment(value: false, label: Text('English')),
              ],
              selected: {state.myanmar},
              onSelectionChanged: (selection) {
                state.setMyanmar(selection.first);
              },
            ),
          ),
          SectionHeader(
            text: s.tr('Editor ဆက်တင်', 'Editor settings'),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  s.tr('Editor theme', 'Editor theme'),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final theme in EditorThemeId.values)
                      if (themeExtensionEnabled(
                          state.disabledExtensions, theme))
                        ChoiceChip(
                          label: Text(_themeLabel(theme)),
                          selected:
                              state.effectiveSettings.theme == theme,
                          onSelected: (_) => state.setEditorSettings(
                            state.editorSettings.copyWith(theme: theme),
                          ),
                        ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  s.fontSize,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                Row(
                  children: [
                    const Text('A', style: TextStyle(fontSize: 12)),
                    Expanded(
                      child: Slider(
                        value: state.editorSettings.fontSize
                            .clamp(12, 22)
                            .toDouble(),
                        min: 12,
                        max: 22,
                        divisions: 10,
                        label: state.editorSettings.fontSize
                            .round()
                            .toString(),
                        onChanged: (v) => state.setEditorSettings(
                          state.editorSettings.copyWith(fontSize: v),
                        ),
                      ),
                    ),
                    const Text('A', style: TextStyle(fontSize: 22)),
                    const SizedBox(width: 12),
                    Text(
                      state.editorSettings.fontSize.round().toString(),
                    ),
                  ],
                ),
              ],
            ),
          ),
          SwitchListTile(
            title: Text(s.tr('Word wrap (စာကြောင်းရှည် ခေါက်ပြမယ်)',
                'Word wrap')),
            value: state.editorSettings.wordWrap,
            onChanged: (v) => state.setEditorSettings(
              state.editorSettings.copyWith(wordWrap: v),
            ),
          ),
          SwitchListTile(
            title: Text(s.tr('Line number ပြမယ်', 'Show line numbers')),
            value: state.editorSettings.showLineNumbers,
            onChanged: (v) => state.setEditorSettings(
              state.editorSettings.copyWith(showLineNumbers: v),
            ),
          ),
          ListTile(
            title: const Text('Minimap'),
            subtitle: Text(s.tr(
              'Code အကျဉ်းချုပ် ညာဘက်မှာ ပြမယ် — Auto ဆို screen ကျယ်မှ ပြမယ်',
              'Code overview on the right — Auto shows it on wide screens',
            )),
            trailing: SegmentedButton<bool?>(
              segments: const [
                ButtonSegment(value: null, label: Text('Auto')),
                ButtonSegment(value: true, label: Text('On')),
                ButtonSegment(value: false, label: Text('Off')),
              ],
              selected: {state.editorSettings.showMinimap},
              onSelectionChanged: (selection) =>
                  state.setEditorSettings(
                selection.first == null
                    ? state.editorSettings
                        .copyWith(clearShowMinimap: true)
                    : state.editorSettings
                        .copyWith(showMinimap: selection.first),
              ),
            ),
          ),
          ListTile(
            title: Text(s.tr('Tab size', 'Tab size')),
            trailing: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 2, label: Text('2')),
                ButtonSegment(value: 4, label: Text('4')),
              ],
              selected: {
                state.editorSettings.tabSize == 4 ? 4 : 2,
              },
              onSelectionChanged: (selection) =>
                  state.setEditorSettings(
                state.editorSettings
                    .copyWith(tabSize: selection.first),
              ),
            ),
          ),
          SwitchListTile(
            title: Text(s.tr('Auto-save (အလိုအလျောက် သိမ်းမယ်)',
                'Auto-save')),
            subtitle: Text(s.tr(
              'Project file များကို ၂ စက္ကန့်အကြာတွင် သိမ်းမယ်',
              'Saves project files 2 seconds after you stop typing',
            )),
            value: state.editorSettings.autoSave,
            onChanged: (v) => state.setEditorSettings(
              state.editorSettings.copyWith(autoSave: v),
            ),
          ),
          SectionHeader(text: s.timeout),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: Slider(
                    value: state.timeoutSeconds.toDouble(),
                    min: 2,
                    max: 30,
                    divisions: 28,
                    label: '${state.timeoutSeconds}',
                    onChanged: (v) => state.setTimeout(v.round()),
                  ),
                ),
                Text('${state.timeoutSeconds} ${s.seconds}'),
              ],
            ),
          ),
          SectionHeader(text: s.proLifetime),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(s.proNote),
                const SizedBox(height: 12),
                if (state.isPro)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.verified_outlined),
                      title: Text(s.licenceActive),
                    ),
                  ),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          s.deviceCode,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 8),
                        SelectableText(
                          state.deviceCode,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.2,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(s.deviceCodeDesc),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: state.deviceCode),
                            );
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(s.copied)),
                              );
                            }
                          },
                          icon: const Icon(Icons.copy_outlined),
                          label: Text(s.copyDeviceCode),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          s.buyProTitle,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 8),
                        Text(s.buyProSteps),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () async {
                                await Clipboard.setData(
                                  const ClipboardData(text: '@hidecard1'),
                                );
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context)
                                      .showSnackBar(
                                    SnackBar(content: Text(s.copied)),
                                  );
                                }
                              },
                              icon: const Icon(Icons.copy_outlined),
                              label: Text(s.copyTelegram),
                            ),
                            FilledButton.icon(
                              onPressed: () async {
                                final ok = await launchUrl(
                                  Uri.parse('https://t.me/hidecard1'),
                                  mode: LaunchMode.externalApplication,
                                );
                                if (!ok && context.mounted) {
                                  ScaffoldMessenger.of(context)
                                      .showSnackBar(
                                    SnackBar(
                                      content: Text(s.lessonLinkFailed),
                                    ),
                                  );
                                }
                              },
                              icon: const Icon(Icons.send_outlined),
                              label: Text(s.openTelegram),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _licenceController,
                  decoration: InputDecoration(
                    labelText: s.licence,
                    hintText: s.licenceHint,
                    border: const OutlineInputBorder(),
                  ),
                  autocorrect: false,
                  textCapitalization: TextCapitalization.characters,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    FilledButton(
                      onPressed: _saveLicence,
                      child: Text(s.save),
                    ),
                    const SizedBox(width: 8),
                    if (state.licenceKey != null &&
                        state.licenceKey!.isNotEmpty)
                      OutlinedButton(
                        onPressed: () async {
                          _licenceController.clear();
                          await state.setLicence(null);
                        },
                        child: Text(s.licenceRemove),
                      ),
                  ],
                ),
              ],
            ),
          ),
          SectionHeader(text: s.backup),
          ListTile(
            leading: const Icon(Icons.file_download_outlined),
            title: Text(s.backup),
            onTap: _backup,
          ),
          ListTile(
            leading: const Icon(Icons.file_upload_outlined),
            title: Text(s.restore),
            onTap: _restore,
          ),
          SectionHeader(text: 'Extensions'),
          ListTile(
            leading: const Icon(Icons.extension_outlined),
            title: const Text('Extensions'),
            subtitle: Text(s.tr(
              'Theme / snippet / language support ဖွင့်-ပိတ် (built-in သာ)',
              'Enable/disable themes, snippets, language support (built-in only)',
            )),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const ExtensionsScreen(),
                ),
              );
            },
          ),
          SectionHeader(text: 'GitHub'),
          ListTile(
            leading: const Icon(Icons.code_outlined),
            title: const Text('GitHub'),
            subtitle: Text(s.tr(
                'Token ချိတ်ပြီး repo clone / git push-pull (Terminal)',
                'Connect a token, clone repos, git push/pull in Terminal')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const GithubScreen()),
              );
            },
          ),
          SectionHeader(text: s.diagnostics),
          ListTile(
            leading: const Icon(Icons.speed_outlined),
            title: Text(s.diagnostics),
            subtitle: Text(s.diagnosticsNote),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const DiagnosticsScreen(),
                ),
              );
            },
          ),
          SectionHeader(text: s.about),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${s.appName} • ${s.version} 1.4.0'),
                const SizedBox(height: 8),
                Text(s.offlineNote),
                const SizedBox(height: 8),
                Text(s.pythonNote),
                const SizedBox(height: 8),
                Text(s.sampleDataNote),
                const SizedBox(height: 8),
                Text(s.themeNote),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () async {
                    final ok = await launchUrl(
                      Uri.parse('https://www.atuthin.com/'),
                      mode: LaunchMode.externalApplication,
                    );
                    if (!ok && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(s.lessonLinkFailed)),
                      );
                    }
                  },
                  icon: const Icon(Icons.menu_book_outlined),
                  label: Text(s.lessonLink),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
