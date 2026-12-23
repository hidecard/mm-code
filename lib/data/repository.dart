import 'dart:io';

import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';
import '../models/models.dart';

class Repository {
  Repository(this._db);

  final AppDatabase _db;

  // ---- Projects -----------------------------------------------------------

  Future<List<Project>> listProjects() async {
    final db = await _db.db;
    final rows = await db.query('projects', orderBy: 'updated_at DESC');
    return rows.map(Project.fromMap).toList();
  }

  /// Insert (id == null) or update. Returns the project id.
  Future<int> saveProject(Project project) async {
    final db = await _db.db;
    final map = project.toMap();
    if (project.id == null) {
      return db.insert('projects', map);
    }
    await db.update(
      'projects',
      map,
      where: 'id = ?',
      whereArgs: [project.id],
    );
    return project.id!;
  }

  Future<void> deleteProject(int id) async {
    final db = await _db.db;
    await db.delete('projects', where: 'id = ?', whereArgs: [id]);
  }

  // ---- Exercise progress ----------------------------------------------------

  Future<Map<String, ExerciseProgress>> allProgress() async {
    final db = await _db.db;
    final rows = await db.query('progress');
    final result = <String, ExerciseProgress>{};
    for (final row in rows) {
      final progress = ExerciseProgress.fromMap(row);
      if (progress.exerciseId.isNotEmpty) {
        result[progress.exerciseId] = progress;
      }
    }
    return result;
  }

  Future<void> upsertProgress(ExerciseProgress progress) async {
    final db = await _db.db;
    await db.insert(
      'progress',
      progress.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // ---- Settings -------------------------------------------------------------

  Future<String?> getSetting(String key) async {
    final db = await _db.db;
    final rows = await db.query(
      'settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  Future<void> setSetting(String key, String value) async {
    final db = await _db.db;
    await db.insert(
      'settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // ---- Backup / restore -------------------------------------------------------
  // A backup is a plain copy of the SQLite database file.

  Future<String> exportBackupTo(String destPath) async {
    // Make sure the file exists and all writes are flushed.
    await _db.db;
    await _db.close();
    try {
      final src = File(await _db.dbPath);
      await src.copy(destPath);
    } finally {
      await _db.reopen();
    }
    return destPath;
  }

  /// Returns false (changing nothing) when [srcPath] is not a SQLite file.
  /// Keeps a `.bak` safety copy of the current database next to it.
  Future<bool> importBackupFrom(String srcPath) async {
    final src = File(srcPath);
    if (!await src.exists()) return false;

    // Validate the SQLite file header: "SQLite format 3\0" (16 bytes).
    final raf = await src.open();
    try {
      final header = await raf.read(16);
      const expected = 'SQLite format 3\x00';
      if (header.length < 16) return false;
      for (var i = 0; i < 16; i++) {
        if (header[i] != expected.codeUnitAt(i)) return false;
      }
    } finally {
      await raf.close();
    }

    final destPath = await _db.dbPath;
    await _db.close();
    final dest = File(destPath);
    final bak = File('$destPath.bak');
    try {
      if (await dest.exists()) {
        await dest.copy(bak.path);
      }
      await src.copy(destPath);
      await _db.reopen();
      // Touch the tables so a corrupt-but-header-valid file fails here,
      // while we can still roll back.
      final db = await _db.db;
      await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table'",
      );
      return true;
    } catch (_) {
      await _db.close();
      if (await bak.exists()) {
        await bak.copy(destPath);
      }
      await _db.reopen();
      return false;
    }
  }
}
