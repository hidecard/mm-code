/// SQL runner: one in-memory SQLite sandbox per sample database.
///
/// Copy-on-reset model: the sandbox is seeded from [kSampleDatabases] on
/// first use; learners may INSERT/UPDATE/DELETE/CREATE freely, and
/// [SqlRunner.reset] throws the sandbox away and re-seeds. Nothing is
/// persisted to disk, so a learner cannot break the app or the sample.
///
/// Platform factories: Android/macOS use sqflite (with
/// sqlite3_flutter_libs providing a bundled, same-version SQLite so
/// error messages are stable for Burmese mapping); Windows/Linux use
/// sqflite_common_ffi. Errors are returned in [SqlResult.error], never
/// thrown to the UI. ATTACH/DETACH/VACUUM/PRAGMA are blocked so the
/// sandbox cannot reach files outside itself.
library;

import 'dart:io' show Platform;

import 'package:flutter/services.dart' show rootBundle;
import 'package:sqflite/sqflite.dart' as sq;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

import 'sql_sample.dart';

/// Result of running one SQL input (possibly several statements).
class SqlResult {
  /// Column names for a SELECT result; empty otherwise. Note: when a
  /// SELECT returns zero rows, sqflite gives no column names, so this
  /// is empty even though the query was valid.
  final List<String> columns;

  /// Rows of the last SELECT statement, values as SQLite types
  /// (int/double/String/Uint8List/null).
  final List<List<Object?>> rows;

  /// Error message (Burmese + English for blocked statements; the raw
  /// SQLite message otherwise, for the Burmese mapping layer). Null on
  /// success.
  final String? error;

  /// Human-readable summary, e.g. "3 rows" / "1 row affected" / "OK".
  final String message;

  /// Whether the returned result came from a SELECT-like statement.
  final bool isSelect;

  const SqlResult({
    required this.columns,
    required this.rows,
    required this.error,
    required this.message,
    required this.isSelect,
  });

  factory SqlResult.failure(String error) => SqlResult(
        columns: const [],
        rows: const [],
        error: error,
        message: '',
        isSelect: false,
      );
}

class SqlRunner {
  final Map<String, Future<sq.Database>> _sandboxes = {};
  bool _ffiInitialized = false;

  sq.DatabaseFactory get _factory {
    if (Platform.isWindows || Platform.isLinux) {
      if (!_ffiInitialized) {
        ffi.sqfliteFfiInit();
        _ffiInitialized = true;
      }
      return ffi.databaseFactoryFfi;
    }
    return sq.databaseFactory;
  }

  Future<sq.Database> _sandbox(String sampleDbId) {
    return _sandboxes.putIfAbsent(sampleDbId, () async {
      final sample = kSampleDatabases[sampleDbId]!;
      // ':memory:' is sqflite's inMemoryDatabasePath value; the literal
      // avoids depending on which package re-exports the constant.
      final db = await _factory.openDatabase(
        ':memory:',
        options: sq.OpenDatabaseOptions(version: 1),
      );
      // Exact content-stream seed from the asset file (single source of
      // truth; exercises were validated against it). setupStatements is
      // a legacy fallback and normally empty.
      final seedSql = await rootBundle.loadString(sample.assetPath);
      final statements = <String>[
        ...splitSqlStatements(seedSql),
        ...sample.setupStatements,
      ];
      await db.transaction((txn) async {
        for (final statement in statements) {
          await txn.execute(statement);
        }
      });
      return db;
    });
  }

  /// Runs [sql] (one or more statements) against the [sampleDbId]
  /// sandbox. Statements run sequentially; the result is the last
  /// SELECT's rows, or an affected-rows/OK message. If any statement is
  /// blocked, nothing runs. Never throws.
  Future<SqlResult> run(String sql, {required String sampleDbId}) async {
    if (!kSampleDatabases.containsKey(sampleDbId)) {
      return SqlResult.failure(
        'Sample database မတွေ့ပါ (Unknown sample database: $sampleDbId)',
      );
    }
    final statements = splitSqlStatements(sql);
    if (statements.isEmpty) {
      return const SqlResult(
        columns: [],
        rows: [],
        error: null,
        message: 'SQL ရေးပါ (Write some SQL first)',
        isSelect: false,
      );
    }
    for (final statement in statements) {
      if (isBlockedSql(statement)) {
        return SqlResult.failure(
          'ဒီ SQL ကို Mm Code sandbox တွင် သုံးခွင့်မရှိပါ '
          '(Blocked in the Mm Code sandbox: ATTACH / DETACH / VACUUM / '
          'PRAGMA are not allowed)',
        );
      }
    }

    try {
      final db = await _sandbox(sampleDbId);
      var columns = <String>[];
      var rows = <List<Object?>>[];
      var message = 'OK';
      var isSelect = false;

      for (final statement in statements) {
        if (isSelectStatement(statement)) {
          final result = await db.rawQuery(statement);
          columns = result.isEmpty ? <String>[] : result.first.keys.toList();
          rows = result.map((row) => row.values.toList()).toList();
          message = '${rows.length} row${rows.length == 1 ? '' : 's'} '
              '(အတန်း ${rows.length} တန်း)';
          isSelect = true;
        } else {
          final keyword = _firstKeyword(statement);
          if (keyword == 'INSERT' ||
              keyword == 'UPDATE' ||
              keyword == 'DELETE' ||
              keyword == 'REPLACE') {
            final affected = await db.rawUpdate(statement);
            message = '$affected row${affected == 1 ? '' : 's'} affected '
                '(အတန်း $affected တန်း ပြောင်းလဲပါပြီ)';
          } else {
            await db.execute(statement);
            message = 'အောင်မြင်ပါသည် (OK)';
          }
          columns = <String>[];
          rows = <List<Object?>>[];
          isSelect = false;
        }
      }

      return SqlResult(
        columns: columns,
        rows: rows,
        error: null,
        message: message,
        isSelect: isSelect,
      );
    } catch (error) {
      return SqlResult.failure('$error');
    }
  }

  /// DML exercise checking: resets the sandbox, runs the learner's
  /// [sql], then runs [verifySql] (a SELECT) on the SAME sandbox and
  /// returns the verify result for comparison with the expected output.
  /// If the learner SQL errors (or is blocked), that error result is
  /// returned and the verify query does not run. Never throws.
  Future<SqlResult> runWithVerify(
    String sql,
    String verifySql, {
    required String sampleDbId,
  }) async {
    await reset(sampleDbId);
    final userResult = await run(sql, sampleDbId: sampleDbId);
    if (userResult.error != null) return userResult;
    return run(verifySql, sampleDbId: sampleDbId);
  }

  /// Discards the sandbox for [sampleDbId]; the next [run] re-seeds it
  /// from the sample (copy-on-reset).
  Future<void> reset(String sampleDbId) async {
    final pending = _sandboxes.remove(sampleDbId);
    if (pending != null) {
      try {
        final db = await pending;
        await db.close();
      } catch (_) {
        // Sandbox never opened cleanly; nothing to close.
      }
    }
  }

  /// Closes every sandbox. The runner must not be used afterwards.
  Future<void> dispose() async {
    final pending = _sandboxes.values.toList();
    _sandboxes.clear();
    for (final future in pending) {
      try {
        final db = await future;
        await db.close();
      } catch (_) {
        // Ignore: closing is best-effort.
      }
    }
  }
}

/// Splits [sql] into statements on semicolons, respecting single-quoted
/// strings (with '' escaping), double-quoted identifiers, -- line
/// comments and /* block comments */. Empty/comment-only fragments are
/// dropped; returned statements have no trailing semicolon.
List<String> splitSqlStatements(String sql) {
  final statements = <String>[];
  final buffer = StringBuffer();
  var i = 0;
  while (i < sql.length) {
    final ch = sql[i];
    final next = i + 1 < sql.length ? sql[i + 1] : '';
    if (ch == "'") {
      // Single-quoted string; '' is an escaped quote.
      buffer.write(ch);
      i++;
      while (i < sql.length) {
        buffer.write(sql[i]);
        if (sql[i] == "'") {
          if (i + 1 < sql.length && sql[i + 1] == "'") {
            buffer.write(sql[i + 1]);
            i += 2;
            continue;
          }
          i++;
          break;
        }
        i++;
      }
    } else if (ch == '"') {
      buffer.write(ch);
      i++;
      while (i < sql.length) {
        buffer.write(sql[i]);
        i++;
        if (sql[i - 1] == '"') break;
      }
    } else if (ch == '-' && next == '-') {
      while (i < sql.length && sql[i] != '\n') {
        buffer.write(sql[i]);
        i++;
      }
    } else if (ch == '/' && next == '*') {
      buffer.write('/*');
      i += 2;
      while (i < sql.length &&
          !(sql[i] == '*' && i + 1 < sql.length && sql[i + 1] == '/')) {
        buffer.write(sql[i]);
        i++;
      }
      if (i < sql.length) {
        buffer.write('*/');
        i += 2;
      }
    } else if (ch == ';') {
      _addStatement(statements, buffer);
      i++;
    } else {
      buffer.write(ch);
      i++;
    }
  }
  _addStatement(statements, buffer);
  return statements;
}

void _addStatement(List<String> statements, StringBuffer buffer) {
  final text = buffer.toString().trim();
  buffer.clear();
  if (text.isEmpty) return;
  // Drop comment-only fragments.
  if (_stripComments(text).trim().isEmpty) return;
  statements.add(text);
}

String _stripComments(String sql) {
  var result = sql.replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), ' ');
  result = result.replaceAll(RegExp(r'--[^\n]*'), ' ');
  return result;
}

/// First SQL keyword, upper-cased, ignoring leading comments and
/// parentheses. Empty string when there is none.
String _firstKeyword(String statement) {
  final cleaned = _stripComments(statement).trimLeft();
  final match = RegExp(r'^\(?\s*([A-Za-z]+)').firstMatch(cleaned);
  return match?.group(1)?.toUpperCase() ?? '';
}

/// Whether [statement] is blocked in the sandbox:
/// ATTACH / DETACH / VACUUM / PRAGMA.
bool isBlockedSql(String statement) {
  const blocked = {'ATTACH', 'DETACH', 'VACUUM', 'PRAGMA'};
  return blocked.contains(_firstKeyword(statement));
}

/// Whether [statement] returns rows (SELECT / WITH / VALUES / EXPLAIN).
bool isSelectStatement(String statement) {
  const selectKeywords = {'SELECT', 'WITH', 'VALUES', 'EXPLAIN'};
  return selectKeywords.contains(_firstKeyword(statement));
}
