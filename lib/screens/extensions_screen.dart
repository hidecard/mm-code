/// Extensions view (v1.4.0, VS Code-style).
///
/// Built-in extensions only — there is no marketplace and nothing
/// downloads (stated on screen). Toggles take effect immediately:
/// themes leave the picker, snippet packs stop autocomplete,
/// language support turns highlighting off. See
/// domain/extensions.dart.
library;

import 'package:flutter/material.dart';

import '../app.dart';
import '../domain/extensions.dart';
import '../widgets/common.dart';

class ExtensionsScreen extends StatelessWidget {
  const ExtensionsScreen({super.key});

  IconData _iconFor(ExtensionCategory category) {
    switch (category) {
      case ExtensionCategory.theme:
        return Icons.palette_outlined;
      case ExtensionCategory.snippets:
        return Icons.auto_awesome_outlined;
      case ExtensionCategory.language:
        return Icons.translate_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final sections = <(ExtensionCategory, String)>[
      (
        ExtensionCategory.theme,
        s.tr('Theme များ', 'Themes'),
      ),
      (
        ExtensionCategory.snippets,
        s.tr('Snippet pack များ', 'Snippet packs'),
      ),
      (
        ExtensionCategory.language,
        s.tr('Language support', 'Language support'),
      ),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(s.tr('Extensions', 'Extensions')),
      ),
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
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Text(
              s.tr(
                'App ထဲ ပါပြီးသား extension များသာ — marketplace မရှိပါ၊ download မလုပ်ပါ။ ပိတ်ရင် ချက်ချင်း အကျိုးသက်ရောက်ပါတယ်။',
                'Built-in extensions only — no marketplace, nothing downloads. Toggles take effect immediately.',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          for (final (category, title) in sections) ...[
            SectionHeader(text: title),
            for (final ext in kBuiltInExtensions
                .where((e) => e.category == category))
              SwitchListTile(
                secondary: Icon(_iconFor(category)),
                title: Text(ext.name),
                subtitle: Text(ext.description(state.myanmar)),
                value: state.isExtensionEnabled(ext.id),
                onChanged: (v) =>
                    state.setExtensionEnabled(ext.id, v),
              ),
          ],
        ],
      ),
    );
  }
}
