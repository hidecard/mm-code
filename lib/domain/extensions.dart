/// Built-in extensions (v1.4.0, VS Code-style Extensions view).
///
/// HONEST SCOPE: there is no marketplace and nothing downloads.
/// These are features already inside the app, grouped as
/// extensions so they can be switched off like VS Code:
/// * theme extensions — disabling one removes it from the theme
///   picker; if it is the active theme the editor falls back to
///   Tokyo Night (dark) / GitHub Light (light).
/// * snippet packs — disabling one stops autocomplete suggestions
///   for that language.
/// * language support — disabling one turns syntax highlighting
///   off for that language (plain text; Run still works).
/// State persists as the set of DISABLED ids in settings, so new
/// extensions default to enabled.
library;

import '../models/models.dart';
import 'editor_settings.dart';

enum ExtensionCategory { theme, snippets, language }

class BuiltInExtension {
  final String id;
  final String name;
  final String descriptionMm;
  final String descriptionEn;
  final ExtensionCategory category;

  /// Set for theme extensions.
  final EditorThemeId? theme;

  /// Set for snippet/language extensions (webJavascript shares
  /// the JavaScript extension).
  final EditorLanguage? language;

  const BuiltInExtension({
    required this.id,
    required this.name,
    required this.descriptionMm,
    required this.descriptionEn,
    required this.category,
    this.theme,
    this.language,
  });

  String description(bool myanmar) =>
      myanmar ? descriptionMm : descriptionEn;
}

String _langId(EditorLanguage language) =>
    language == EditorLanguage.webJavascript
        ? 'javascript'
        : language.name;

const List<EditorLanguage> _extensionLanguages = [
  EditorLanguage.python,
  EditorLanguage.javascript,
  EditorLanguage.html,
  EditorLanguage.css,
  EditorLanguage.sql,
  EditorLanguage.react,
  EditorLanguage.vue,
];

final List<BuiltInExtension> kBuiltInExtensions = [
  for (final theme in EditorThemeId.values)
    BuiltInExtension(
      id: 'theme.${theme.name}',
      name: '${theme.label} Theme',
      descriptionMm: 'Editor အရောင် theme — ပိတ်ရင် theme ရွေးစရာထဲက ပျောက်မယ်',
      descriptionEn:
          'Editor colour theme — disabling removes it from the theme picker',
      category: ExtensionCategory.theme,
      theme: theme,
    ),
  for (final language in _extensionLanguages)
    BuiltInExtension(
      id: 'snippets.${_langId(language)}',
      name: '${language.label} Snippets',
      descriptionMm:
          '${language.label} autocomplete အကြံပြုချက်များ — ပိတ်ရင် မပြတော့ပါ',
      descriptionEn:
          '${language.label} autocomplete suggestions — disabling hides them',
      category: ExtensionCategory.snippets,
      language: language,
    ),
  for (final language in _extensionLanguages)
    BuiltInExtension(
      id: 'language.${_langId(language)}',
      name: '${language.label} Language Support',
      descriptionMm:
          '${language.label} syntax အရောင်ခြယ်ခြင်း — ပိတ်ရင် စာသားအဖြူပဲ ပြမယ် (Run ရတုန်းပဲ)',
      descriptionEn:
          '${language.label} syntax highlighting — disabling shows plain text (Run still works)',
      category: ExtensionCategory.language,
      language: language,
    ),
];

bool extensionEnabled(Set<String> disabled, String id) =>
    !disabled.contains(id);

bool themeExtensionEnabled(
        Set<String> disabled, EditorThemeId theme) =>
    extensionEnabled(disabled, 'theme.${theme.name}');

bool snippetsEnabled(Set<String> disabled, EditorLanguage language) =>
    extensionEnabled(disabled, 'snippets.${_langId(language)}');

bool languageSupportEnabled(
        Set<String> disabled, EditorLanguage language) =>
    extensionEnabled(disabled, 'language.${_langId(language)}');

/// [settings] with the theme replaced by a fallback when the
/// chosen theme's extension is disabled. Tokyo Night is the dark
/// fallback, GitHub Light the light one; if the fallback itself
/// is disabled the first enabled theme wins, and if every theme
/// is disabled the original settings pass through (the editor
/// must always have some palette).
EditorSettings effectiveEditorSettings(
  EditorSettings settings,
  Set<String> disabled,
) {
  if (themeExtensionEnabled(disabled, settings.theme)) return settings;
  final preferred = settings.theme.isDark
      ? EditorThemeId.tokyoNight
      : EditorThemeId.githubLight;
  if (themeExtensionEnabled(disabled, preferred)) {
    return settings.copyWith(theme: preferred);
  }
  for (final theme in EditorThemeId.values) {
    if (themeExtensionEnabled(disabled, theme)) {
      return settings.copyWith(theme: theme);
    }
  }
  return settings;
}
