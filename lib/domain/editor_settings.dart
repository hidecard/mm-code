/// Editor appearance/behaviour settings for the Mm Code editor.
///
/// Pure Dart on purpose: no Flutter imports, so settings can be
/// persisted (toMap/fromMap), unit-tested and shared between the
/// playground, exercise screen and settings screen without pulling
/// in widgets. Colours are ARGB ints (0xAARRGGBB); the widget layer
/// turns them into `Color`s.
library;

/// Built-in editor colour themes.
enum EditorThemeId { tokyoNight, darkPlus, monokai, githubLight }

extension EditorThemeIdX on EditorThemeId {
  /// Human-readable theme name for settings UI.
  String get label {
    switch (this) {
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

  bool get isDark => this != EditorThemeId.githubLight;
}

/// Immutable editor settings.
///
/// Defaults: Tokyo Night, 15pt, word wrap off, line numbers on,
/// tab size 4, auto-save on.
class EditorSettings {
  final EditorThemeId theme;
  final double fontSize;
  final bool wordWrap;
  final bool showLineNumbers;
  final int tabSize;

  /// Whether the host screen should auto-save edits. The editor
  /// widget itself does not save; this is carried here so one
  /// settings object drives the whole playground.
  final bool autoSave;

  /// Minimap visibility (v1.4.0): null = auto (on when the editor
  /// is wide, i.e. desktop/tablet; off on a phone), true/false =
  /// the user's explicit choice in Settings.
  final bool? showMinimap;

  const EditorSettings({
    this.theme = EditorThemeId.tokyoNight,
    this.fontSize = 15,
    this.wordWrap = false,
    this.showLineNumbers = true,
    this.tabSize = 4,
    this.autoSave = true,
    this.showMinimap,
  });

  /// Whether the minimap shows at [editorWidth] logical pixels.
  bool minimapVisible(double editorWidth) =>
      showMinimap ?? editorWidth >= 700;

  EditorSettings copyWith({
    EditorThemeId? theme,
    double? fontSize,
    bool? wordWrap,
    bool? showLineNumbers,
    int? tabSize,
    bool? autoSave,
    bool? showMinimap,
    bool clearShowMinimap = false,
  }) {
    return EditorSettings(
      theme: theme ?? this.theme,
      fontSize: fontSize ?? this.fontSize,
      wordWrap: wordWrap ?? this.wordWrap,
      showLineNumbers: showLineNumbers ?? this.showLineNumbers,
      tabSize: tabSize ?? this.tabSize,
      autoSave: autoSave ?? this.autoSave,
      showMinimap:
          clearShowMinimap ? null : (showMinimap ?? this.showMinimap),
    );
  }

  /// Serialises to plain JSON/SQLite-friendly values. Booleans stay
  /// booleans (JSON-friendly); [fromMap] also accepts 1/0 ints so
  /// the same map shape works coming back from SQLite.
  Map<String, Object?> toMap() {
    return <String, Object?>{
      'theme': theme.name,
      'fontSize': fontSize,
      'wordWrap': wordWrap,
      'showLineNumbers': showLineNumbers,
      'tabSize': tabSize,
      'autoSave': autoSave,
      if (showMinimap != null) 'showMinimap': showMinimap,
    };
  }

  /// Defensive parse: unknown theme names, wrong types and missing
  /// keys fall back to the defaults; fontSize/tabSize are clamped
  /// to sane editor ranges (10–28pt, 1–8 spaces).
  factory EditorSettings.fromMap(Map<dynamic, dynamic> map) {
    const EditorSettings defaults = EditorSettings();

    EditorThemeId theme = defaults.theme;
    final Object? rawTheme = map['theme'];
    if (rawTheme is String) {
      for (final EditorThemeId id in EditorThemeId.values) {
        if (id.name == rawTheme) {
          theme = id;
          break;
        }
      }
    }

    double fontSize = defaults.fontSize;
    final Object? rawFontSize = map['fontSize'];
    if (rawFontSize is num) {
      fontSize = rawFontSize.toDouble().clamp(10.0, 28.0).toDouble();
    }

    int tabSize = defaults.tabSize;
    final Object? rawTabSize = map['tabSize'];
    if (rawTabSize is num) {
      tabSize = rawTabSize.toInt().clamp(1, 8).toInt();
    }

    bool readBool(String key, bool fallback) {
      final Object? v = map[key];
      if (v is bool) return v;
      if (v is num) return v != 0;
      if (v is String) {
        if (v == 'true' || v == '1') return true;
        if (v == 'false' || v == '0') return false;
      }
      return fallback;
    }

    return EditorSettings(
      theme: theme,
      fontSize: fontSize,
      wordWrap: readBool('wordWrap', defaults.wordWrap),
      showLineNumbers:
          readBool('showLineNumbers', defaults.showLineNumbers),
      tabSize: tabSize,
      autoSave: readBool('autoSave', defaults.autoSave),
      showMinimap: map.containsKey('showMinimap')
          ? readBool('showMinimap', false)
          : null,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is EditorSettings &&
        other.theme == theme &&
        other.fontSize == fontSize &&
        other.wordWrap == wordWrap &&
        other.showLineNumbers == showLineNumbers &&
        other.tabSize == tabSize &&
        other.autoSave == autoSave &&
        other.showMinimap == showMinimap;
  }

  @override
  int get hashCode => Object.hash(
        theme,
        fontSize,
        wordWrap,
        showLineNumbers,
        tabSize,
        autoSave,
        showMinimap,
      );

  @override
  String toString() {
    return 'EditorSettings(theme: ${theme.name}, fontSize: $fontSize, '
        'wordWrap: $wordWrap, showLineNumbers: $showLineNumbers, '
        'tabSize: $tabSize, autoSave: $autoSave, '
        'showMinimap: $showMinimap)';
  }
}

/// Colour palette for one editor theme. All values are ARGB ints.
class EditorPalette {
  final int bg;
  final int gutterBg;
  final int gutterText;
  final int divider;
  final int plain;
  final int keyword;
  final int string;
  final int number;
  final int comment;
  final int builtin;

  /// Background band behind the cursor's line.
  final int currentLine;

  /// Background painted behind a matched bracket pair.
  final int bracketMatch;

  /// Vertical indent-guide lines.
  final int indentGuide;

  /// Text selection colour.
  final int selection;

  const EditorPalette({
    required this.bg,
    required this.gutterBg,
    required this.gutterText,
    required this.divider,
    required this.plain,
    required this.keyword,
    required this.string,
    required this.number,
    required this.comment,
    required this.builtin,
    required this.currentLine,
    required this.bracketMatch,
    required this.indentGuide,
    required this.selection,
  });

  @override
  bool operator ==(Object other) {
    return other is EditorPalette &&
        other.bg == bg &&
        other.gutterBg == gutterBg &&
        other.gutterText == gutterText &&
        other.divider == divider &&
        other.plain == plain &&
        other.keyword == keyword &&
        other.string == string &&
        other.number == number &&
        other.comment == comment &&
        other.builtin == builtin &&
        other.currentLine == currentLine &&
        other.bracketMatch == bracketMatch &&
        other.indentGuide == indentGuide &&
        other.selection == selection;
  }

  @override
  int get hashCode => Object.hash(
        bg,
        gutterBg,
        gutterText,
        divider,
        plain,
        keyword,
        string,
        number,
        comment,
        builtin,
        currentLine,
        bracketMatch,
        indentGuide,
        selection,
      );
}

/// The palette for [theme]. Tokyo Night matches the colours the
/// editor shipped with in V1 (dark) so existing users see no change
/// until they pick another theme.
EditorPalette paletteFor(EditorThemeId theme) {
  switch (theme) {
    case EditorThemeId.tokyoNight:
      return const EditorPalette(
        bg: 0xFF1A1B26,
        gutterBg: 0xFF16161E,
        gutterText: 0xFF565F89,
        divider: 0xFF2A2B3D,
        plain: 0xFFD6DEEB,
        keyword: 0xFFC792EA,
        string: 0xFFC3E88D,
        number: 0xFFF78C6C,
        comment: 0xFF7A7E9B,
        builtin: 0xFF82AAFF,
        currentLine: 0xFF1F2335,
        bracketMatch: 0xFF3B4261,
        indentGuide: 0xFF2A2B3D,
        selection: 0xFF33467C,
      );
    case EditorThemeId.darkPlus:
      // VS Code "Dark+" defaults.
      return const EditorPalette(
        bg: 0xFF1E1E1E,
        gutterBg: 0xFF1E1E1E,
        gutterText: 0xFF858585,
        divider: 0xFF333333,
        plain: 0xFFD4D4D4,
        keyword: 0xFF569CD6,
        string: 0xFFCE9178,
        number: 0xFFB5CEA8,
        comment: 0xFF6A9955,
        builtin: 0xFF4EC9B0,
        currentLine: 0xFF2A2D2E,
        bracketMatch: 0xFF3A3D41,
        indentGuide: 0xFF404040,
        selection: 0xFF264F78,
      );
    case EditorThemeId.monokai:
      return const EditorPalette(
        bg: 0xFF272822,
        gutterBg: 0xFF272822,
        gutterText: 0xFF90908A,
        divider: 0xFF3E3D32,
        plain: 0xFFF8F8F2,
        keyword: 0xFFF92672,
        string: 0xFFE6DB74,
        number: 0xFFAE81FF,
        comment: 0xFF75715E,
        builtin: 0xFF66D9EF,
        currentLine: 0xFF3E3D32,
        bracketMatch: 0xFF49483E,
        indentGuide: 0xFF3B3A32,
        selection: 0xFF49483E,
      );
    case EditorThemeId.githubLight:
      return const EditorPalette(
        bg: 0xFFFFFFFF,
        gutterBg: 0xFFF6F8FA,
        gutterText: 0xFF6E7781,
        divider: 0xFFD0D7DE,
        plain: 0xFF1F2328,
        keyword: 0xFFCF222E,
        string: 0xFF0A3069,
        number: 0xFF0550AE,
        comment: 0xFF6E7781,
        builtin: 0xFF8250DF,
        currentLine: 0xFFF6F8FA,
        bracketMatch: 0xFFDDEBF7,
        indentGuide: 0xFFD8DEE4,
        selection: 0xFFB6E3FF,
      );
  }
}
