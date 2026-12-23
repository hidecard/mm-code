import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Owns the single SQLite database file (mm_code.db) in the app documents
/// directory. On Windows/Linux sqflite needs the FFI factory.
class AppDatabase {
  Database? _db;
  String? _path;

  Future<String> get dbPath async {
    if (_path != null) return _path!;
    final dir = await getApplicationDocumentsDirectory();
    _path = p.join(dir.path, 'mm_code.db');
    return _path!;
  }

  Future<Database> get db async {
    if (_db != null && _db!.isOpen) return _db!;
    if (Platform.isWindows || Platform.isLinux) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
    final path = await dbPath;
    _db = await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE projects (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            language TEXT NOT NULL,
            files_json TEXT NOT NULL,
            updated_at INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE progress (
            exercise_id TEXT PRIMARY KEY,
            completed INTEGER NOT NULL DEFAULT 0,
            attempts INTEGER NOT NULL DEFAULT 0,
            wrong_count INTEGER NOT NULL DEFAULT 0,
            srs_stage INTEGER NOT NULL DEFAULT 0,
            next_review INTEGER,
            last_attempt INTEGER
          )
        ''');
        await db.execute('''
          CREATE TABLE settings (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
          )
        ''');
      },
    );
    return _db!;
  }

  Future<void> close() async {
    final current = _db;
    _db = null;
    if (current != null && current.isOpen) {
      await current.close();
    }
  }

  /// Close and reopen (used after a backup restore replaces the file).
  Future<void> reopen() async {
    await close();
    await db;
  }
}
