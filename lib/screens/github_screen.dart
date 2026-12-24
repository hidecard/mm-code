/// Settings → GitHub: paste a Personal Access Token, verify it,
/// list repos, clone a repo into a project (Smith, 2026-12-25:
/// "GitHub နဲ့လဲ ချိတ်ပြီး သုံးလို့ရချင်တာပါ").
///
/// Token storage: app-private file only (GithubTokenStore) —
/// never in the DB/backup, never logged, never committed.
/// Push/pull/status live in the Terminal (`git push` etc.) for
/// the linked project.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app.dart';
import '../data/github_service.dart';
import '../models/models.dart';
import 'playground_screen.dart';

class GithubScreen extends StatefulWidget {
  const GithubScreen({super.key});

  @override
  State<GithubScreen> createState() => _GithubScreenState();
}

class _GithubScreenState extends State<GithubScreen> {
  final TextEditingController _tokenController = TextEditingController();
  final GithubTokenStore _store = GithubTokenStore();
  String? _login;
  List<GithubRepoInfo> _repos = [];
  bool _busy = false;
  String? _error;
  bool _hasToken = false;

  @override
  void initState() {
    super.initState();
    _loadExisting();
  }

  @override
  void dispose() {
    _tokenController.dispose();
    super.dispose();
  }

  Future<void> _loadExisting() async {
    final token = await _store.read();
    if (token == null || !mounted) return;
    setState(() => _hasToken = true);
    await _verify(token, save: false);
  }

  Future<void> _verify(String token, {bool save = true}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final service = GithubService(token: token);
      final login = await service.verifyUser();
      final repos = await service.listRepos();
      if (save) await _store.write(token);
      if (!mounted) return;
      setState(() {
        _login = login;
        _repos = repos;
        _hasToken = true;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _busy = false;
      });
    }
  }

  Future<void> _disconnect() async {
    await _store.clear();
    if (!mounted) return;
    setState(() {
      _login = null;
      _repos = [];
      _hasToken = false;
      _tokenController.clear();
    });
  }

  Future<void> _clone(GithubRepoInfo repo) async {
    final token = await _store.read();
    if (token == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final service = GithubService(token: token);
      final link = GithubLink(
        owner: repo.owner,
        repo: repo.name,
        branch: repo.defaultBranch,
      );
      final (files, skipped) = await service.cloneFiles(link);
      if (!mounted) return;
      final state = AppScope.of(context);
      final project = Project(
        name: repo.name,
        language: _languageForFiles(files),
        files: files,
        updatedAt: DateTime.now(),
      );
      final id = await state.repo.saveProject(project);
      await state.repo.setSetting(
        'githubLink:$id',
        jsonEncode(link.toJson()),
      );
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('✓ ${repo.fullName}: ${files.length} file'
              '${skipped.isEmpty ? '' : '၊ ကျော် ${skipped.length} (binary/ကြီး)'}'),
        ),
      );
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PlaygroundScreen(project: project.copyWith(id: id)),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _busy = false;
      });
    }
  }

  CodeLanguage _languageForFiles(Map<String, String> files) {
    if (files.keys.any((f) => f.endsWith('.py'))) {
      return CodeLanguage.python;
    }
    if (files.keys.any((f) => f.endsWith('.html'))) {
      return CodeLanguage.html;
    }
    if (files.keys.any((f) => f.endsWith('.sql'))) return CodeLanguage.sql;
    return CodeLanguage.javascript;
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return Scaffold(
      appBar: AppBar(title: const Text('GitHub')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            s.tr(
              'GitHub Personal Access Token ထည့်ပြီး repo တွေကို project အဖြစ် clone လုပ်လို့ရပါတယ်။ Terminal မှာ git status / push / pull သုံးလို့ရပါတယ်။',
              'Paste a GitHub Personal Access Token to clone repos as projects. Use git status / push / pull in the Terminal.',
            ),
          ),
          const SizedBox(height: 8),
          Text(
            s.tr(
              'Token ကို app private storage မှာပဲ သိမ်းပါတယ် — backup/DB ထဲ မပါပါ၊ log မလုပ်ပါ။ Fine-grained token ဆိုရင် repo Contents: Read and write permission ပေးပါ။',
              'The token is stored only in app-private storage — never in backups or logs. For a fine-grained token, grant Contents: Read and write.',
            ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.open_in_new),
            label: Text(s.tr('GitHub မှာ token ထုတ်ရန်',
                'Create a token on GitHub')),
            onPressed: () => launchUrl(
              Uri.parse(
                  'https://github.com/settings/personal-access-tokens/new'),
              mode: LaunchMode.externalApplication,
            ),
          ),
          const SizedBox(height: 16),
          if (_login != null) ...[
            ListTile(
              leading: const Icon(Icons.check_circle, color: Colors.green),
              title: Text('@$_login'),
              subtitle: Text(s.tr('ချိတ်ပြီးပါပြီ', 'Connected')),
              trailing: TextButton(
                onPressed: _busy ? null : _disconnect,
                child: Text(s.tr('ဖြုတ်မယ်', 'Disconnect')),
              ),
            ),
          ] else ...[
            TextField(
              controller: _tokenController,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: 'Personal Access Token (github_pat_… / ghp_…)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.link),
              label: Text(s.tr('ချိတ်မယ် (internet လို)',
                  'Connect (internet required)')),
              onPressed: _busy
                  ? null
                  : () {
                      final token = _tokenController.text.trim();
                      if (token.isEmpty) return;
                      _verify(token);
                    },
            ),
            if (_hasToken && _login == null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TextButton(
                  onPressed: _busy ? null : _disconnect,
                  child: Text(s.tr('သိမ်းထားတဲ့ token ဖျက်မယ်',
                      'Delete saved token')),
                ),
              ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!,
                style: TextStyle(
                    color: Theme.of(context).colorScheme.error)),
          ],
          if (_repos.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text(
              s.tr('Repo များ — နှိပ်ရင် clone လုပ်မယ်',
                  'Repositories — tap to clone'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (final repo in _repos)
              Card(
                child: ListTile(
                  leading: Icon(repo.isPrivate
                      ? Icons.lock_outline
                      : Icons.public),
                  title: Text(repo.fullName),
                  subtitle: Text(
                    [
                      repo.defaultBranch,
                      if (repo.description.isNotEmpty) repo.description,
                    ].join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(Icons.download_outlined),
                  onTap: _busy ? null : () => _clone(repo),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
