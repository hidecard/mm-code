import 'package:flutter/material.dart';

import '../domain/editor_logic.dart';
import 'code_editor.dart';

/// Symbol keyboard row shown above the on-screen keyboard.
///
/// Phone keyboards bury `( ) { } :` etc. behind layers; beginners
/// should not have to hunt for them. Every button is at least
/// 48x48 logical pixels, applies the pure functions from
/// domain/editor_logic.dart (or the tab-size-aware wrappers in
/// code_editor.dart) to the controller, and does not steal focus
/// from the editor (so the keyboard stays up and the cursor stays
/// where it was).
///
/// The comment/duplicate/delete-line buttons call the optional
/// [onComment]/[onDuplicateLine]/[onDeleteLine] callbacks when the
/// host provides them (so the playground can route them through
/// the same command handling as keyboard shortcuts); otherwise
/// they apply the editor's built-in implementations directly.
class SymbolRow extends StatelessWidget {
  final CodeEditingController controller;

  /// Indent width for the Tab/Dedent/Enter buttons. Pass the same
  /// value as `EditorSettings.tabSize` given to the [CodeEditor].
  final int tabSize;

  /// Optional host handlers; see class doc.
  final VoidCallback? onComment;
  final VoidCallback? onDuplicateLine;
  final VoidCallback? onDeleteLine;

  const SymbolRow({
    super.key,
    required this.controller,
    this.tabSize = 4,
    this.onComment,
    this.onDuplicateLine,
    this.onDeleteLine,
  });

  static const List<String> _symbols = <String>[
    '(', ')', '[', ']', '{', '}', ':', ';', '=', '+', '-', '*', '/',
    '_', '"', "'", '<', '>', ',', '.',
  ];

  void _apply(TextEditingValue Function(TextEditingValue) fn) {
    controller.value = fn(controller.value);
  }

  /// Like [_apply] but marked programmatic so the editor does not
  /// re-run auto-pair/auto-indent detection on the result.
  void _applyProgrammatic(
    TextEditingValue Function(TextEditingValue) fn,
  ) {
    controller.markProgrammaticEdit();
    controller.value = fn(controller.value);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool dark = theme.brightness == Brightness.dark;
    final Color background =
        dark ? const Color(0xFF16161E) : const Color(0xFFF3F4F6);
    final Color foreground =
        dark ? const Color(0xFFD6DEEB) : const Color(0xFF1F2937);

    return Material(
      color: background,
      child: SizedBox(
        height: 52,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          children: <Widget>[
            _SymbolButton(
              tooltip: 'Enter — new line (စာကြောင်းအသစ်)',
              onTap: () => _applyProgrammatic(
                (TextEditingValue v) => editorHandleNewline(v, tabSize),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(Icons.keyboard_return, size: 20, color: foreground),
                  const SizedBox(width: 2),
                  Text('Enter',
                      style: TextStyle(fontSize: 13, color: foreground)),
                ],
              ),
            ),
            for (final String symbol in _symbols)
              _SymbolButton(
                tooltip: symbol,
                onTap: () =>
                    _apply((TextEditingValue v) => insertSymbol(v, symbol)),
                child: Text(
                  symbol,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 18,
                    color: foreground,
                  ),
                ),
              ),
            _SymbolButton(
              tooltip: 'Tab — indent (နေရာလွတ် ထည့်ရန်)',
              onTap: () => _applyProgrammatic(
                (TextEditingValue v) =>
                    editorIndentSelection(v, tabSize),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    Icons.format_indent_increase,
                    size: 20,
                    color: foreground,
                  ),
                  const SizedBox(width: 2),
                  Text(
                    'Tab',
                    style: TextStyle(fontSize: 13, color: foreground),
                  ),
                ],
              ),
            ),
            _SymbolButton(
              tooltip: 'Dedent (နေရာလွတ် လျှော့ရန်)',
              onTap: () => _applyProgrammatic(
                (TextEditingValue v) =>
                    editorDedentSelection(v, tabSize),
              ),
              child: Icon(
                Icons.format_indent_decrease,
                size: 22,
                color: foreground,
              ),
            ),
            _SymbolButton(
              tooltip: 'Comment / uncomment (မှတ်ချက် ထည့်/ဖြုတ်)',
              onTap: onComment ??
                  () => _applyProgrammatic(
                        (TextEditingValue v) =>
                            toggleCommentValue(v, controller.language),
                      ),
              child: Icon(
                Icons.mode_comment_outlined,
                size: 22,
                color: foreground,
              ),
            ),
            _SymbolButton(
              tooltip: 'Duplicate line (စာကြောင်း ပွားရန်)',
              onTap: onDuplicateLine ??
                  () => _applyProgrammatic(duplicateLineValue),
              child: Icon(
                Icons.content_copy,
                size: 22,
                color: foreground,
              ),
            ),
            _SymbolButton(
              tooltip: 'Delete line (စာကြောင်း ဖျက်ရန်)',
              onTap: onDeleteLine ??
                  () => _applyProgrammatic(deleteLineValue),
              child: Icon(
                Icons.delete_outline,
                size: 22,
                color: foreground,
              ),
            ),
            _SymbolButton(
              tooltip: 'Undo (နောက်ပြန်)',
              onTap: controller.undo,
              child: Icon(Icons.undo, size: 22, color: foreground),
            ),
            _SymbolButton(
              tooltip: 'Redo (ရှေ့ပြန်)',
              onTap: controller.redo,
              child: Icon(Icons.redo, size: 22, color: foreground),
            ),
          ],
        ),
      ),
    );
  }
}

class _SymbolButton extends StatelessWidget {
  final String tooltip;
  final VoidCallback onTap;
  final Widget child;

  const _SymbolButton({
    required this.tooltip,
    required this.onTap,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        // Keep focus (and the on-screen keyboard) on the editor.
        canRequestFocus: false,
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: child,
        ),
      ),
    );
  }
}
