/// Source Control / Git panel (v1.4.0, VS Code-style).
///
/// Works on the playground's current project through the same
/// [TerminalHost] the terminal uses: branch + repo display,
/// changed-file list vs GitHub (modified/new/remote-only/binary
/// skipped), per-file line diff, commit message + Commit & Push,
/// and Pull. All operations are the existing GitHub API paths
/// (data/github_service.dart) — internet + token required, and
/// the panel says so when either is missing instead of failing
/// silently. Deletions are not pushed (existing honest limit).
library;

import 'package:flutter/material.dart';

import '../app.dart';
import '../data/github_service.dart';
import '../domain/line_diff.dart';
import 'github_screen.dart';
import 'terminal_screen.dart';

class GitPanelScreen extends StatefulWidget {
  final TerminalHost host;
  const GitPanelScreen({super.key, required this.host});

  @override
  State<GitPanelScreen> createState() => _GitPanelScreenState();
}

class _GitPanelScreenState extends State<GitPanelScreen> {
  final TextEditingController _message = TextEditingController();
  bool _busy = false;
  bool _loading = true;
  String? _error;
  String? _notice;
  GithubStatus? _status;
  bool _hasToken = false;

  TerminalHost get host => widget.host;
  GithubLink? get _link => host.githubLink;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<GithubService?> _service() async {
    final token = await GithubTokenStore().read();
    if (token == null) return null;
    return GithubService(token: token);
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final service = await _service();
      _hasToken = service != null;
      final link = _link;
      if (service == null || link == null) {
        _status = null;
      } else {
        _status = await service.status(link, host.files);
      }
    } catch (e) {
      _error = '$e';
    }
    if (mounted) {
      setState(() => _loading = false);
    }
  }

  Future<void> _commitAndPush() async {
    final s = AppScope.of(context).s;
    final link = _link;
    final message = _message.text.trim();
    if (link == null) return;
    if (message.isEmpty) {
      setState(() => _error = s.tr(
            'Commit message ရေးပါ',
            'Write a commit message first',
          ));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final service = await _service();
      if (service == null) {
        throw Exception(s.tr(
          'GitHub token မချိတ်ရသေးပါ (Settings → GitHub)',
          'No GitHub token connected (Settings → GitHub)',
        ));
      }
      final sha =
          await service.push(link, host.files, message: message);
      _message.clear();
      _notice = s.tr(
        'Push ပြီးပါပြီ ✓ commit ${sha.substring(0, 7)}',
        'Pushed ✓ commit ${sha.substring(0, 7)}',
      );
      await _refresh();
    } catch (e) {
      _error = '$e';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _pull() async {
    final s = AppScope.of(context).s;
    final link = _link;
    if (link == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.tr('Pull လုပ်မလား', 'Pull from GitHub?')),
        content: Text(s.tr(
          'Project file များကို GitHub က file များနဲ့ အစားထိုးပါမယ်။ မသိမ်းရသေးတဲ့ အပြောင်းအလဲများ ပျောက်နိုင်ပါတယ်။',
          'Project files will be replaced with the GitHub version. Unsaved changes may be lost.',
        )),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(s.tr('မလုပ်ပါ', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Pull'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final service = await _service();
      if (service == null) {
        throw Exception(s.tr(
          'GitHub token မချိတ်ရသေးပါ (Settings → GitHub)',
          'No GitHub token connected (Settings → GitHub)',
        ));
      }
      final (files, skipped) = await service.cloneFiles(link);
      await host.replaceFiles(files);
      _notice = s.tr(
        'Pull ပြီးပါပြီ ✓ file ${files.length} ခု${skipped.isEmpty ? '' : ' (ကျော်ခဲ့တာ ${skipped.length} ခု)'}',
        'Pulled ✓ ${files.length} files${skipped.isEmpty ? '' : ' (${skipped.length} skipped)'}',
      );
      await _refresh();
    } catch (e) {
      _error = '$e';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _showDiff(String path, {required bool isNew}) async {
    final link = _link;
    if (link == null) return;
    final local = host.files[path] ?? '';
    String remote = '';
    if (!isNew) {
      setState(() => _busy = true);
      try {
        final service = await _service();
        remote = await service?.fetchFile(link, path) ?? '';
      } catch (e) {
        if (mounted) setState(() => _error = '$e');
        return;
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
    if (!mounted) return;
    final diff = lineDiff(remote, local);
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _DiffScreen(path: path, diff: diff),
      ),
    );
  }

  Widget _fileTile(
    String path, {
    required String badge,
    required Color badgeColor,
    VoidCallback? onTap,
  }) {
    return ListTile(
      dense: true,
      leading: Icon(Icons.description_outlined, color: badgeColor),
      title: Text(
        path,
        style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
      ),
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: badgeColor.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          badge,
          style: TextStyle(
            color: badgeColor,
            fontWeight: FontWeight.bold,
            fontSize: 12,
          ),
        ),
      ),
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final scheme = Theme.of(context).colorScheme;
    final link = _link;
    final status = _status;
    return Scaffold(
      appBar: AppBar(
        title: Text(s.tr('Source Control (Git)', 'Source Control')),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: s.tr('Refresh', 'Refresh'),
            onPressed: _busy || _loading ? null : _refresh,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          ListTile(
            leading: const Icon(Icons.account_tree_outlined),
            title: Text(host.projectName),
            subtitle: Text(
              link == null
                  ? s.tr(
                      'GitHub repo နဲ့ မချိတ်ရသေးပါ',
                      'Not linked to a GitHub repo',
                    )
                  : '${link.fullName} • ${link.branch}',
            ),
          ),
          if (link != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Icon(Icons.call_split, size: 16, color: scheme.primary),
                  const SizedBox(width: 6),
                  Text(
                    link.branch,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const Spacer(),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _pull,
                    icon: const Icon(Icons.arrow_downward, size: 16),
                    label: const Text('Pull'),
                  ),
                ],
              ),
            ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (!_hasToken || link == null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    !_hasToken
                        ? s.tr(
                            'GitHub token ချိတ်မှ status/push/pull ရပါမယ် (internet လိုပါတယ်)။',
                            'Connect a GitHub token for status/push/pull (internet required).',
                          )
                        : s.tr(
                            'ဒီ project က GitHub repo နဲ့ မချိတ်ရသေးပါ။ Terminal မှာ "git clone <owner/repo>" သို့မဟုတ် Settings → GitHub ကနေ clone လုပ်ပါ။',
                            'This project is not linked to a repo. Use "git clone <owner/repo>" in Terminal or clone from Settings → GitHub.',
                          ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const GithubScreen(),
                        ),
                      );
                      if (mounted) _refresh();
                    },
                    icon: const Icon(Icons.code_outlined),
                    label: Text(s.tr('GitHub ချိတ်မယ်', 'Connect GitHub')),
                  ),
                ],
              ),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: TextField(
                controller: _message,
                decoration: InputDecoration(
                  labelText: s.tr('Commit message', 'Commit message'),
                  hintText: s.tr(
                    'ဥပမာ — lesson ၅ ခု ထည့်တယ်',
                    'e.g. add 5 lessons',
                  ),
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: FilledButton.icon(
                onPressed: _busy ? null : _commitAndPush,
                icon: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.arrow_upward),
                label: Text(s.tr('Commit & Push', 'Commit & Push')),
              ),
            ),
            if (_notice != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text(
                  _notice!,
                  style: TextStyle(color: scheme.primary),
                ),
              ),
            if (status != null) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Text(
                  status.clean && status.skippedBinary.isEmpty
                      ? s.tr(
                          '✓ အပြောင်းအလဲ မရှိပါ (working tree clean)',
                          '✓ Working tree clean',
                        )
                      : s.tr(
                          'ပြောင်းလဲထားသော file များ (${status.modified.length + status.added.length})',
                          'Changes (${status.modified.length + status.added.length})',
                        ),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              for (final path in status.modified)
                _fileTile(
                  path,
                  badge: 'M',
                  badgeColor: Colors.orange,
                  onTap: () => _showDiff(path, isNew: false),
                ),
              for (final path in status.added)
                _fileTile(
                  path,
                  badge: 'U',
                  badgeColor: Colors.green,
                  onTap: () => _showDiff(path, isNew: true),
                ),
              for (final path in status.deletedOnRemoteOnly)
                _fileTile(
                  path,
                  badge: 'D',
                  badgeColor: scheme.error,
                ),
              if (status.deletedOnRemoteOnly.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    s.tr(
                      'D = GitHub မှာပဲ ရှိတယ် — push မှာ မဖျက်ပါ (limit)',
                      'D = only on GitHub — deletions are not pushed (limit)',
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              for (final path in status.skippedBinary)
                _fileTile(
                  path,
                  badge: 'binary',
                  badgeColor: scheme.outline,
                ),
            ],
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                _error!,
                style: TextStyle(color: scheme.error),
              ),
            ),
        ],
      ),
    );
  }
}

class _DiffScreen extends StatelessWidget {
  final String path;
  final List<DiffLine> diff;
  const _DiffScreen({required this.path, required this.diff});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    Color bgFor(DiffLineKind kind) {
      switch (kind) {
        case DiffLineKind.added:
          return dark
              ? const Color(0xFF12351F)
              : const Color(0xFFE6FFED);
        case DiffLineKind.removed:
          return dark
              ? const Color(0xFF3D1418)
              : const Color(0xFFFFEBE9);
        case DiffLineKind.context:
          return Colors.transparent;
      }
    }

    String signFor(DiffLineKind kind) {
      switch (kind) {
        case DiffLineKind.added:
          return '+';
        case DiffLineKind.removed:
          return '-';
        case DiffLineKind.context:
          return ' ';
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          path,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 15),
        ),
      ),
      body: diff.isEmpty
          ? const Center(child: Text('(empty file)'))
          : ListView.builder(
              itemCount: diff.length,
              itemBuilder: (context, i) {
                final line = diff[i];
                return Container(
                  color: bgFor(line.kind),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 1,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 64,
                        child: Text(
                          '${line.oldNumber == 0 ? '' : line.oldNumber}'
                          '  '
                          '${line.newNumber == 0 ? '' : line.newNumber}',
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        signFor(line.kind),
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          line.text.isEmpty ? ' ' : line.text,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
