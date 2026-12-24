import 'package:flutter/material.dart';

import '../domain/editor_logic.dart';
import 'code_editor.dart';

/// Symbol keyboard row shown above the on-screen keyboard.
///
/// Phone keyboards bury `( ) { } :` etc. behind layers; beginners
/// should not have to hunt for them. Every button is at least
/// 48x48 logical pixels, applies the pure functions from
/// domain/editor_logic.dart to the controller, and does not steal
/// focus from the editor (so the keyboard stays up and the cursor
/// stays where it was).
class SymbolRow extends StatelessWidget {
  final CodeEditingController controller;

  const SymbolRow({super.key, required this.controller});

  static const List<String> _symbols = <String>[
    '(', ')', '[', ']', '{', '}', ':', ';', '=', '+', '-', '*', '/',
    '_', '"', "'", '<', '>', ',', '.',
  ];

  void _apply(TextEditingValue Function(TextEditingValue) fn) {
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
              onTap: () =>
                  _apply((TextEditingValue v) => handleNewline(v)),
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
              onTap: () => _apply(indentSelection),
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
              onTap: () => _apply(dedentSelection),
              child: Icon(
                Icons.format_indent_decrease,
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
