import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../app.dart';
import '../data/templates.dart';
import '../domain/zip_writer.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import 'playground_screen.dart';

class ProjectsScreen extends StatefulWidget {
  const ProjectsScreen({super.key});

  @override
  State<ProjectsScreen> createState() => _ProjectsScreenState();
}

class _ProjectsScreenState extends State<ProjectsScreen> {
  List<Project> _projects = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
  }

  Future<void> _reload() async {
    final state = AppScope.of(context);
    final projects = await state.repo.listProjects();
    if (!mounted) return;
    setState(() {
      _projects = projects;
      _loading = false;
    });
  }

  Future<void> _open(Project project) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlaygroundScreen(project: project),
      ),
    );
    await _reload();
  }

  /// New blank file/project on one language page (Python /
  /// JavaScript / HTML / CSS / SQL separately), saved and opened.
  Future<void> _newBlank(EditorLanguage page) async {
    final state = AppScope.of(context);
    final s = state.s;
    final name = await nameDialog(
      context,
      s: s,
      title: s.tr('File အသစ်', 'New file'),
      initial: '${page.label} project',
    );
    if (name == null || !mounted) return;
    final project = Project(
      name: name,
      language: page.codeLanguage,
      files: blankFilesFor(page),
      updatedAt: DateTime.now(),
    );
    final id = await state.repo.saveProject(project);
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlaygroundScreen(
          project: project.copyWith(id: id),
          initialPage: page,
        ),
      ),
    );
    await _reload();
  }

  Future<void> _fromTemplate(ProjectTemplate template) async {
    final state = AppScope.of(context);
    final project = Project(
      name: template.name(state.myanmar),
      language: template.language,
      files: Map<String, String>.from(template.files),
      updatedAt: DateTime.now(),
    );
    final id = await state.repo.saveProject(project);
    if (!mounted) return;
    await _open(project.copyWith(id: id));
  }

  Future<void> _import() async {
    final state = AppScope.of(context);
    final s = state.s;
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'Code',
            extensions: ['py', 'js', 'jsx', 'vue', 'html', 'css', 'sql', 'txt'],
          ),
        ],
      );
      if (file == null || !mounted) return;
      final content = await file.readAsString();
      final ext = file.name.contains('.')
          ? file.name.split('.').last.toLowerCase()
          : 'txt';
      final CodeLanguage language;
      final Map<String, String> files;
      switch (ext) {
        case 'py':
          language = CodeLanguage.python;
          files = {'main.py': content};
          break;
        case 'js':
          language = CodeLanguage.javascript;
          files = {'main.js': content};
          break;
        case 'jsx':
          language = CodeLanguage.react;
          files = {'App.jsx': content};
          break;
        case 'vue':
          language = CodeLanguage.vue;
          files = {'App.vue': content};
          break;
        case 'sql':
          language = CodeLanguage.sql;
          files = {'query.sql': content};
          break;
        case 'css':
          language = CodeLanguage.html;
          files = {
            'index.html': kHtmlStarter['index.html']!,
            'style.css': content,
            'script.js': kHtmlStarter['script.js']!,
          };
          break;
        case 'html':
        default:
          language = CodeLanguage.html;
          files = {
            'index.html': content,
            'style.css': '',
            'script.js': '',
          };
          break;
      }
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(s.importWarningTitle),
          content: Text(s.importWarning),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(s.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(s.importFile),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      final baseName = file.name.contains('.')
          ? file.name.substring(0, file.name.lastIndexOf('.'))
          : file.name;
      final project = Project(
        name: baseName.isEmpty ? s.importFile : baseName,
        language: language,
        files: files,
        updatedAt: DateTime.now(),
      );
      final id = await state.repo.saveProject(project);
      if (!mounted) return;
      await _open(project.copyWith(id: id));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(s.importFailed)));
      }
    }
  }

  Future<void> _rename(Project project) async {
    final state = AppScope.of(context);
    final name = await nameDialog(
      context,
      s: state.s,
      title: state.s.rename,
      initial: project.name,
    );
    if (name == null) return;
    await state.repo.saveProject(
      project.copyWith(name: name, updatedAt: DateTime.now()),
    );
    await _reload();
  }

  Future<void> _delete(Project project) async {
    final state = AppScope.of(context);
    final confirmed = await confirmDialog(
      context,
      s: state.s,
      message: '${project.name}\n${state.s.deleteConfirm}',
      confirmLabel: state.s.delete,
    );
    if (!confirmed || project.id == null) return;
    await state.repo.deleteProject(project.id!);
    await _reload();
  }

  Future<void> _export(Project project) async {
    final s = AppScope.of(context).s;
    try {
      final baseName =
          project.name.replaceAll(RegExp(r'[^\w\- ]'), '').trim();
      final safeName = baseName.isEmpty ? 'mm-code' : baseName;
      if (project.language == CodeLanguage.html) {
        final location = await getSaveLocation(
          acceptedTypeGroups: const [
            XTypeGroup(label: 'ZIP', extensions: ['zip']),
          ],
          suggestedName: '$safeName.zip',
        );
        if (location == null) return;
        await File(location.path).writeAsBytes(buildProjectZip(project.files));
      } else {
        final ext = project.language.fileExtension;
        final location = await getSaveLocation(
          acceptedTypeGroups: [
            XTypeGroup(label: project.language.label, extensions: [ext]),
          ],
          suggestedName: '$safeName.$ext',
        );
        if (location == null) return;
        await File(location.path)
            .writeAsBytes(utf8.encode(project.mainCode));
      }
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(s.saved)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(s.exportFailed)));
      }
    }
  }

  Future<void> _share(Project project) async {
    if (project.language == CodeLanguage.html) {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/mm-code-project.zip');
      await file.writeAsBytes(buildProjectZip(project.files));
      await Share.shareXFiles([XFile(file.path)]);
    } else {
      await Share.share(project.mainCode);
    }
  }

  String _formatDate(DateTime date) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${date.year}-${two(date.month)}-${two(date.day)} '
        '${two(date.hour)}:${two(date.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    return Scaffold(
      appBar: AppBar(
        title: Text(s.projects),
        actions: [
          IconButton(
            icon: const Icon(Icons.file_upload_outlined),
            tooltip: s.importFile,
            onPressed: _import,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: EdgeInsets.fromLTRB(
                MediaQuery.sizeOf(context).width > 960
                    ? (MediaQuery.sizeOf(context).width - 960) / 2
                    : 0,
                0,
                MediaQuery.sizeOf(context).width > 960
                    ? (MediaQuery.sizeOf(context).width - 960) / 2
                    : 0,
                96,
              ),
              children: [
                if (_projects.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 48),
                    child: EmptyState(
                      icon: Icons.folder_outlined,
                      text: s.emptyProjects,
                    ),
                  )
                else
                  for (final project in _projects)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: Card(
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 8),
                          leading: CategoryAvatar(
                            categoryId: project.language.id,
                            size: 48,
                          ),
                          title: Text(
                            project.name,
                            style: const TextStyle(
                                fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text(
                            '${project.language.label} • '
                            '${s.tr('File ${project.files.length} ခု', '${project.files.length} files')} • '
                            '${_formatDate(project.updatedAt)}',
                          ),
                      trailing: PopupMenuButton<String>(
                        onSelected: (value) {
                          switch (value) {
                            case 'open':
                              _open(project);
                              break;
                            case 'rename':
                              _rename(project);
                              break;
                            case 'export':
                              _export(project);
                              break;
                            case 'share':
                              _share(project);
                              break;
                            case 'delete':
                              _delete(project);
                              break;
                          }
                        },
                        itemBuilder: (ctx) => [
                          PopupMenuItem(
                            value: 'open',
                            child: Text(s.open),
                          ),
                          PopupMenuItem(
                            value: 'rename',
                            child: Text(s.rename),
                          ),
                          PopupMenuItem(
                            value: 'export',
                            child: Text(s.export),
                          ),
                          PopupMenuItem(
                            value: 'share',
                            child: Text(s.share),
                          ),
                          PopupMenuItem(
                            value: 'delete',
                            child: Text(s.delete),
                          ),
                        ],
                      ),
                          onTap: () => _open(project),
                        ),
                      ),
                    ),
                SectionHeader(text: s.fromTemplate),
                for (final template in kTemplates)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Card(
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 8),
                        leading: CategoryAvatar(
                          categoryId: template.language.id,
                          size: 48,
                        ),
                        title: Text(
                          template.name(state.myanmar),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(
                          '${template.language.label} • ${template.descMm}',
                        ),
                        trailing: const Icon(Icons.add_circle_outline),
                        onTap: () => _fromTemplate(template),
                      ),
                    ),
                  ),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final page = await showModalBottomSheet<EditorLanguage>(
            context: context,
            builder: (ctx) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    title: Text(s.tr('File အသစ် — language ရွေးပါ',
                        'New file — choose language')),
                  ),
                  for (final lang in EditorLanguage.values
                      .where((l) => l != EditorLanguage.webJavascript))
                    ListTile(
                      leading: const Icon(Icons.description_outlined),
                      title: Text('${lang.label} · ${lang.fileName}'),
                      onTap: () => Navigator.of(ctx).pop(lang),
                    ),
                ],
              ),
            ),
          );
          if (page != null && mounted) {
            await _newBlank(page);
          }
        },
        icon: const Icon(Icons.add),
        label: Text(s.newProject),
      ),
    );
  }
}
