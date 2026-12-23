import 'package:flutter/material.dart';

class ConsoleLine {
  final String text;
  final bool isError;
  final bool isInfo;

  const ConsoleLine(this.text, {this.isError = false, this.isInfo = false});

  const ConsoleLine.error(this.text)
      : isError = true,
        isInfo = false;

  const ConsoleLine.info(this.text)
      : isError = false,
        isInfo = true;
}

/// Monospace, selectable console output that follows the bottom.
class ConsoleView extends StatefulWidget {
  final List<ConsoleLine> lines;
  final double fontSize;

  const ConsoleView({
    super.key,
    required this.lines,
    this.fontSize = 14,
  });

  @override
  State<ConsoleView> createState() => _ConsoleViewState();
}

class _ConsoleViewState extends State<ConsoleView> {
  final ScrollController _scroll = ScrollController();

  @override
  void didUpdateWidget(ConsoleView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.lines.length != oldWidget.lines.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF121212) : const Color(0xFFF5F5F5),
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: SingleChildScrollView(
        controller: _scroll,
        padding: const EdgeInsets.all(12),
        child: SelectableText.rich(
          TextSpan(
            children: [
              for (final line in widget.lines)
                TextSpan(
                  text: '${line.text}\n',
                  style: TextStyle(
                    color: line.isError
                        ? (dark
                            ? const Color(0xFFEF9A9A)
                            : const Color(0xFFB71C1C))
                        : line.isInfo
                            ? scheme.onSurfaceVariant
                            : (dark ? Colors.white : Colors.black87),
                    fontStyle:
                        line.isInfo ? FontStyle.italic : FontStyle.normal,
                  ),
                ),
            ],
          ),
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: widget.fontSize,
            height: 1.4,
          ),
        ),
      ),
    );
  }
}
