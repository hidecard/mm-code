import 'package:flutter/material.dart';

import '../app.dart';

/// Full-screen run result page (v1.3.0, Smith: "run ကို နှိပ်မှ
/// နောက်တစ် page ပေါ်လာပီးတော့ ပြချင်တာပါ" — pressing Run opens a
/// new page showing the result, instead of an inline panel taking
/// editor space).
///
/// Execution state stays in the playground (warm Python/JS WebView
/// runners, preview inputs, SQL result), so this page is pure
/// presentation: it rebuilds from [listenable] and renders the
/// playground's [bodyBuilder] (preview/console/SQL table + pinned
/// input bar). Back returns to the editor without killing a running
/// program; Stop and Re-run are explicit actions here.
class RunResultScreen extends StatelessWidget {
  final String title;
  final Listenable listenable;
  final WidgetBuilder bodyBuilder;
  final bool Function() isRunning;
  final VoidCallback onRerun;
  final VoidCallback onStop;
  final VoidCallback onCopy;
  final VoidCallback onClear;

  const RunResultScreen({
    super.key,
    required this.title,
    required this.listenable,
    required this.bodyBuilder,
    required this.isRunning,
    required this.onRerun,
    required this.onStop,
    required this.onCopy,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return AnimatedBuilder(
      animation: listenable,
      builder: (context, _) {
        final running = isRunning();
        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.arrow_back),
              tooltip: s.tr('Editor သို့ ပြန်မယ်', 'Back to editor'),
              onPressed: () => Navigator.of(context).pop(),
            ),
            title: Text(
              title,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              if (running)
                IconButton(
                  icon: const Icon(Icons.stop),
                  tooltip: s.stop,
                  onPressed: onStop,
                ),
              IconButton(
                icon: const Icon(Icons.replay),
                tooltip: s.tr('ထပ် Run မယ်', 'Run again'),
                onPressed: running ? null : onRerun,
              ),
              IconButton(
                icon: const Icon(Icons.content_copy_outlined),
                tooltip: s.tr('Output ကူးမယ်', 'Copy output'),
                onPressed: onCopy,
              ),
              IconButton(
                icon: const Icon(Icons.clear_all),
                tooltip: s.clear,
                onPressed: onClear,
              ),
            ],
          ),
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (running) const LinearProgressIndicator(minHeight: 2),
                Expanded(child: bodyBuilder(context)),
              ],
            ),
          ),
        );
      },
    );
  }
}
