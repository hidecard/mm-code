import 'package:flutter/material.dart';

import '../domain/editor_logic.dart';
import '../domain/highlight.dart';
import '../models/models.dart';

/// In-house code editor for Mm Code.
///
/// Decision note: this is written in-house instead of using the
/// `re_editor` package because this build environment has no
/// pub.dev access to verify re_editor's API against, and an
/// unverified third-party API is a bigger risk than a small editor
/// built on Flutter's own [TextField] + [TextEditingController]
/// highlighting. Revisit if/when pub.dev access is available and
/// editor needs outgrow this (find/replace, code folding, etc.).
///
/// Known V1 limitations (documented honestly):
/// * Highlighting is regex/scanner-based (see domain/highlight.dart),
///   not a real parser; JS template-literal `${...}` interpolation
///   is coloured as string.
/// * Auto-pairing does not know whether the cursor is inside a
///   string or comment, so typing `(` inside a comment still adds
///   the closing `)`. Quote pairing is suppressed right after a word
///   character so apostrophes like `don't` stay single.
/// * Undo history is snapshot-based per change (capped at 100);
///   typing a bracket and its auto-closed pair is one undo step,
///   but fast typing is not coalesced into word-sized steps.
/// * Horizontal scrolling uses an estimated content width
///   (longest line x character width); very wide glyphs (some
///   Burmese text in comments) may need a small extra scroll.
/// * No find/replace, folding, minimap or multi-cursor in V1.

/// Text controller that colourises code via [tokenize] and keeps its
/// own undo/redo snapshot stacks.
class CodeEditingController extends TextEditingController {
  CodeLanguage language;

  /// Whether to use the dark colour palette. [CodeEditor] sets this
  /// from the theme brightness on every build; screens using the
  /// controller without [CodeEditor] should set it themselves.
  bool dark;

  CodeEditingController({
    String? text,
    this.language = CodeLanguage.python,
    this.dark = false,
  }) : super(text: text);

  static const int _maxHistory = 100;
  final List<TextEditingValue> _undoStack = <TextEditingValue>[];
  final List<TextEditingValue> _redoStack = <TextEditingValue>[];
  bool _applyingHistory = false;
  bool _suppressAutoTransform = false;

  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;

  @override
  set value(TextEditingValue newValue) {
    if (!_applyingHistory && newValue.text != value.text) {
      _undoStack.add(value);
      if (_undoStack.length > _maxHistory) {
        _undoStack.removeAt(0);
      }
      _redoStack.clear();
    }
    super.value = newValue;
  }

  void undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(value);
    final TextEditingValue target = _undoStack.removeLast();
    _applyingHistory = true;
    _suppressAutoTransform = true;
    value = target;
    _applyingHistory = false;
  }

  void redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(value);
    final TextEditingValue target = _redoStack.removeLast();
    _applyingHistory = true;
    _suppressAutoTransform = true;
    value = target;
    _applyingHistory = false;
  }

  /// Marks the next value change as programmatic (undo/redo, loading
  /// a file, applying a template) so [CodeEditor] does not treat a
  /// single inserted bracket/newline in it as user typing and
  /// auto-pair/auto-indent it. Undo/redo set this themselves.
  void markProgrammaticEdit() {
    _suppressAutoTransform = true;
  }

  /// Returns and clears the programmatic-edit flag. Used by
  /// [CodeEditor]; screens normally do not need this.
  bool consumeSuppressAutoTransform() {
    final bool v = _suppressAutoTransform;
    _suppressAutoTransform = false;
    return v;
  }

  Color _colorFor(TokenKind kind) {
    if (dark) {
      switch (kind) {
        case TokenKind.keyword:
          return const Color(0xFFC792EA);
        case TokenKind.string:
          return const Color(0xFFC3E88D);
        case TokenKind.number:
          return const Color(0xFFF78C6C);
        case TokenKind.comment:
          return const Color(0xFF7A7E9B);
        case TokenKind.builtin:
          return const Color(0xFF82AAFF);
        case TokenKind.plain:
          return const Color(0xFFD6DEEB);
      }
    }
    switch (kind) {
      case TokenKind.keyword:
        return const Color(0xFF7C3AED);
      case TokenKind.string:
        return const Color(0xFF15803D);
      case TokenKind.number:
        return const Color(0xFFC2410C);
      case TokenKind.comment:
        return const Color(0xFF6B7280);
      case TokenKind.builtin:
        return const Color(0xFF1D4ED8);
      case TokenKind.plain:
        return const Color(0xFF1F2937);
    }
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final String text = value.text;
    if (text.isEmpty) {
      return TextSpan(style: style, text: '');
    }
    final List<CodeToken> tokens = tokenize(text, language);
    final TextRange composing = value.composing;
    final bool hasComposing =
        withComposing && composing.isValid && !composing.isCollapsed;

    final List<TextSpan> children = <TextSpan>[];
    int offset = 0;
    for (final CodeToken token in tokens) {
      final TextStyle tokenStyle = TextStyle(
        color: _colorFor(token.kind),
        fontStyle:
            token.kind == TokenKind.comment ? FontStyle.italic : null,
      );
      if (!hasComposing) {
        children.add(TextSpan(text: token.text, style: tokenStyle));
      } else {
        // Split the token around the IME composing range and
        // underline that part, matching default TextField behaviour.
        final int tokenStart = offset;
        final int tokenEnd = offset + token.text.length;
        int cursor = tokenStart;
        void addPart(int from, int to, bool composingPart) {
          if (to <= from) return;
          children.add(TextSpan(
            text: text.substring(from, to),
            style: composingPart
                ? tokenStyle.copyWith(
                    decoration: TextDecoration.underline,
                  )
                : tokenStyle,
          ));
        }

        if (composing.start > cursor && composing.start < tokenEnd) {
          addPart(cursor, composing.start, false);
          cursor = composing.start;
        }
        final int compFrom =
            composing.start > cursor ? composing.start : cursor;
        final int compTo =
            composing.end < tokenEnd ? composing.end : tokenEnd;
        if (compTo > compFrom && compFrom < tokenEnd) {
          addPart(compFrom, compTo, true);
          cursor = compTo;
        }
        if (cursor < tokenEnd) {
          addPart(cursor, tokenEnd, false);
        }
      }
      offset += token.text.length;
    }
    return TextSpan(style: style, children: children);
  }
}

/// Code editor with line-number gutter, syntax highlighting,
/// auto-indent and bracket auto-close.
///
/// Give it a bounded height (e.g. inside [Expanded] or a [SizedBox]);
/// with unbounded height it falls back to 300 logical pixels.
class CodeEditor extends StatefulWidget {
  final CodeEditingController controller;
  final double fontSize;
  final bool readOnly;
  final ValueChanged<String>? onChanged;

  const CodeEditor({
    super.key,
    required this.controller,
    this.fontSize = 15,
    this.readOnly = false,
    this.onChanged,
  });

  @override
  State<CodeEditor> createState() => _CodeEditorState();
}

class _CodeEditorState extends State<CodeEditor> {
  final ScrollController _editorScroll = ScrollController();
  final ScrollController _gutterScroll = ScrollController();
  final FocusNode _focusNode = FocusNode();
  late TextEditingValue _lastValue;
  bool _applyingTransform = false;

  static const double _lineHeightFactor = 1.4;
  static const double _padding = 12;

  @override
  void initState() {
    super.initState();
    _lastValue = widget.controller.value;
    widget.controller.addListener(_onControllerChanged);
    _editorScroll.addListener(_syncGutter);
  }

  @override
  void didUpdateWidget(CodeEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
      _lastValue = widget.controller.value;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _editorScroll.removeListener(_syncGutter);
    _editorScroll.dispose();
    _gutterScroll.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _syncGutter() {
    if (!_gutterScroll.hasClients || !_editorScroll.hasClients) return;
    final double target = _editorScroll.offset
        .clamp(
          _gutterScroll.position.minScrollExtent,
          _gutterScroll.position.maxScrollExtent,
        )
        .toDouble();
    if ((target - _gutterScroll.offset).abs() > 0.5) {
      _gutterScroll.jumpTo(target);
    }
  }

  void _onControllerChanged() {
    if (_applyingTransform) return;
    final TextEditingValue newValue = widget.controller.value;
    final TextEditingValue oldValue = _lastValue;
    if (newValue.text == oldValue.text) {
      _lastValue = newValue;
      return;
    }

    TextEditingValue finalValue = newValue;
    final bool programmatic =
        widget.controller.consumeSuppressAutoTransform();
    if (!programmatic && !widget.readOnly) {
      final TextEditingValue? transformed =
          _autoTransform(oldValue, newValue);
      if (transformed != null &&
          (transformed.text != newValue.text ||
              transformed.selection != newValue.selection)) {
        _applyingTransform = true;
        widget.controller.value = transformed;
        _applyingTransform = false;
        finalValue = transformed;
      }
    }

    _lastValue = finalValue;
    if (lineCountOf(finalValue.text) != lineCountOf(oldValue.text)) {
      // Rebuild the gutter. Deferred to after the frame because a
      // controller change can arrive during a parent's build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }
    widget.onChanged?.call(finalValue.text);
  }

  /// Detects a single-character insertion replacing the old
  /// selection and applies auto-indent / auto-pair / skip-over.
  /// Returns null for pastes, deletions and anything else.
  TextEditingValue? _autoTransform(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final TextSelection oldSel = oldValue.selection;
    if (!oldSel.isValid) return null;
    if (newValue.text.length !=
        oldValue.text.length - (oldSel.end - oldSel.start) + 1) {
      return null;
    }
    if (!newValue.selection.isCollapsed ||
        newValue.selection.start != oldSel.start + 1) {
      return null;
    }
    final String inserted = newValue.text[oldSel.start];
    final String reconstructed = oldValue.text.substring(0, oldSel.start) +
        inserted +
        oldValue.text.substring(oldSel.end);
    if (reconstructed != newValue.text) return null;

    if (inserted == '\n') {
      return handleNewline(oldValue);
    }
    const String openers = '([{"\'';
    if (openers.contains(inserted)) {
      // Don't pair a quote right after a word character (don't,
      // it's) — that is an apostrophe, not a string start.
      if ((inserted == '"' || inserted == "'") &&
          oldSel.start > 0 &&
          _isWordChar(oldValue.text[oldSel.start - 1])) {
        return null;
      }
      return insertSymbol(oldValue, inserted);
    }
    // Typing a closing bracket that auto-close already placed:
    // step over it instead of duplicating it.
    const String closers = ')]}';
    if (closers.contains(inserted) &&
        oldSel.isCollapsed &&
        oldSel.start < oldValue.text.length &&
        oldValue.text[oldSel.start] == inserted) {
      return TextEditingValue(
        text: oldValue.text,
        selection: TextSelection.collapsed(offset: oldSel.start + 1),
      );
    }
    return null;
  }

  bool _isWordChar(String c) {
    final int u = c.codeUnitAt(0);
    return (u >= 0x41 && u <= 0x5A) ||
        (u >= 0x61 && u <= 0x7A) ||
        (u >= 0x30 && u <= 0x39) ||
        u == 0x5F ||
        u >= 0x80;
  }

  double _estimatedContentWidth(double availableWidth) {
    int longest = 0;
    for (final String line in widget.controller.text.split('\n')) {
      if (line.length > longest) longest = line.length;
    }
    // Monospace advance is roughly 0.6em; 0.62 gives a little slack.
    final double estimated =
        longest * widget.fontSize * 0.62 + _padding * 2 + 24;
    return estimated > availableWidth ? estimated : availableWidth;
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool dark = theme.brightness == Brightness.dark;
    widget.controller.dark = dark;

    final double lineHeight = widget.fontSize * _lineHeightFactor;
    final int lines = lineCountOf(widget.controller.text);
    final Color background =
        dark ? const Color(0xFF1A1B26) : const Color(0xFFFAFAFA);
    final Color gutterBackground =
        dark ? const Color(0xFF16161E) : const Color(0xFFF0F0F0);
    final Color gutterText =
        dark ? const Color(0xFF565F89) : const Color(0xFF9CA3AF);
    final Color divider =
        dark ? const Color(0xFF2A2B3D) : const Color(0xFFE5E7EB);

    final TextStyle codeStyle = TextStyle(
      fontFamily: 'monospace',
      fontFamilyFallback: const <String>['NotoSansMyanmar'],
      fontSize: widget.fontSize,
      height: _lineHeightFactor,
      color: dark ? const Color(0xFFD6DEEB) : const Color(0xFF1F2937),
    );
    final StrutStyle strut = StrutStyle(
      fontFamily: 'monospace',
      fontFamilyFallback: const <String>['NotoSansMyanmar'],
      fontSize: widget.fontSize,
      height: _lineHeightFactor,
      forceStrutHeight: true,
    );

    return Container(
      color: background,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double height =
              constraints.maxHeight.isFinite ? constraints.maxHeight : 300;
          // Gutter width grows with the number of digits.
          final int digits = lines.toString().length;
          final double gutterWidth =
              (digits < 2 ? 2 : digits) * widget.fontSize * 0.62 + 20;
          final double editorAreaWidth =
              (constraints.maxWidth.isFinite
                      ? constraints.maxWidth
                      : 400) -
                  gutterWidth;

          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Container(
                width: gutterWidth,
                color: gutterBackground,
                child: SingleChildScrollView(
                  controller: _gutterScroll,
                  physics: const NeverScrollableScrollPhysics(),
                  child: Padding(
                    padding: const EdgeInsets.only(
                      top: _padding,
                      bottom: _padding,
                      right: 8,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        for (int n = 1; n <= lines; n++)
                          SizedBox(
                            height: lineHeight,
                            child: Text(
                              '$n',
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: widget.fontSize * 0.85,
                                height: _lineHeightFactor,
                                color: gutterText,
                              ),
                              strutStyle: strut,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              Container(width: 1, color: divider),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: _estimatedContentWidth(editorAreaWidth),
                    height: height,
                    child: TextField(
                      controller: widget.controller,
                      focusNode: _focusNode,
                      scrollController: _editorScroll,
                      readOnly: widget.readOnly,
                      maxLines: null,
                      expands: true,
                      textAlignVertical: TextAlignVertical.top,
                      keyboardType: TextInputType.multiline,
                      textInputAction: TextInputAction.newline,
                      autocorrect: false,
                      enableSuggestions: false,
                      smartDashesType: SmartDashesType.disabled,
                      smartQuotesType: SmartQuotesType.disabled,
                      style: codeStyle,
                      strutStyle: strut,
                      cursorColor: theme.colorScheme.primary,
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.all(_padding),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
