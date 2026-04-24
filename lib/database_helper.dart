import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// ─── DatabaseHelper ────────────────────────────────────────────────────────────
//
//  Tables
//  ──────
//  users        : id, username (UNIQUE), password_hash
//  saved_texts  : id, user_id, title, content, questions (JSON), saved_at
//
//  Web note: sqflite does not run on Flutter Web. The kIsWeb guards below
//  fall back to a lightweight in-memory store so the UI still works during
//  browser testing, but data is not persisted across page reloads on web.
// ──────────────────────────────────────────────────────────────────────────────

class DatabaseHelper {
  DatabaseHelper._();
  static final DatabaseHelper instance = DatabaseHelper._();

  // ── In-memory fallback (web only) ─────────────────────────────
  final List<Map<String, dynamic>> _webUsers = [];
  final List<Map<String, dynamic>> _webTexts = [];
  int _webUserId = 1;
  int _webTextId = 1;

  // ── Native DB handle ──────────────────────────────────────────
  Database? _db;

  Future<Database> get _database async {
    if (_db != null) return _db!;
    _db = await _initDb();
    return _db!;
  }

  Future<Database> _initDb() async {
    final dbPath = await getDatabasesPath();
    final path   = join(dbPath, 'edukwiz.db');

    return openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        // Users table
        await db.execute('''
          CREATE TABLE users (
            id            INTEGER PRIMARY KEY AUTOINCREMENT,
            username      TEXT    UNIQUE NOT NULL,
            password_hash TEXT    NOT NULL
          )
        ''');

        // Quiz history table
        await db.execute('''
          CREATE TABLE saved_texts (
            id        INTEGER PRIMARY KEY AUTOINCREMENT,
            user_id   INTEGER NOT NULL,
            title     TEXT    NOT NULL,
            content   TEXT    NOT NULL,
            questions TEXT    NOT NULL,
            saved_at  TEXT    NOT NULL,
            FOREIGN KEY (user_id) REFERENCES users (id)
          )
        ''');
      },
    );
  }

  // ── Password hashing ──────────────────────────────────────────

  String _hashPassword(String password) {
    final bytes = utf8.encode(password);
    return sha256.convert(bytes).toString();
  }

  // ─────────────────────────────────────────────────────────────
  // AUTH
  // ─────────────────────────────────────────────────────────────

  /// Returns true if the username is already taken.
  Future<bool> userExists(String username) async {
    if (kIsWeb) {
      return _webUsers.any(
        (u) => (u['username'] as String).toLowerCase() ==
               username.toLowerCase(),
      );
    }
    final db   = await _database;
    final rows = await db.query(
      'users',
      columns:   ['id'],
      where:     'LOWER(username) = ?',
      whereArgs: [username.toLowerCase()],
      limit:     1,
    );
    return rows.isNotEmpty;
  }

  /// Creates a new user. Returns the new user's id, or -1 if username taken.
  Future<int> createUser(String username, String password) async {
    final hash = _hashPassword(password);

    if (kIsWeb) {
      if (await userExists(username)) return -1;
      final id = _webUserId++;
      _webUsers.add({'id': id, 'username': username, 'password_hash': hash});
      return id;
    }

    try {
      final db = await _database;
      return await db.insert('users', {
        'username':      username,
        'password_hash': hash,
      });
    } catch (_) {
      // UNIQUE constraint violation
      return -1;
    }
  }

  /// Returns {id, username} on success, or null if credentials are wrong.
  Future<Map<String, dynamic>?> getUser(
      String username, String password) async {
    final hash = _hashPassword(password);

    if (kIsWeb) {
      final match = _webUsers.firstWhere(
        (u) =>
            (u['username'] as String).toLowerCase() ==
                username.toLowerCase() &&
            u['password_hash'] == hash,
        orElse: () => {},
      );
      if (match.isEmpty) return null;
      return {'id': match['id'], 'username': match['username']};
    }

    final db   = await _database;
    final rows = await db.query(
      'users',
      columns:   ['id', 'username'],
      where:     'LOWER(username) = ? AND password_hash = ?',
      whereArgs: [username.toLowerCase(), hash],
      limit:     1,
    );
    return rows.isEmpty ? null : Map<String, dynamic>.from(rows.first);
  }

  // ─────────────────────────────────────────────────────────────
  // QUIZ HISTORY
  // ─────────────────────────────────────────────────────────────

  /// Saves a quiz session for a user.
  Future<void> saveText(
    int userId,
    String content,
    List<Map<String, dynamic>> questions,
  ) async {
    final title   = content.length > 60
        ? '${content.substring(0, 60)}...'
        : content;
    final savedAt = DateTime.now().toUtc().toIso8601String();
    final qJson   = jsonEncode(questions);

    if (kIsWeb) {
      _webTexts.insert(0, {
        'id':        _webTextId++,
        'user_id':   userId,
        'title':     title,
        'content':   content,
        'questions': questions, // already a List — no decode needed on web
        'saved_at':  savedAt,
      });
      return;
    }

    final db = await _database;
    await db.insert('saved_texts', {
      'user_id':   userId,
      'title':     title,
      'content':   content,
      'questions': qJson,
      'saved_at':  savedAt,
    });
  }

  /// Returns all saved quiz sessions for a user, newest first.
  Future<List<Map<String, dynamic>>> getSavedTexts(int userId) async {
    if (kIsWeb) {
      return _webTexts
          .where((r) => r['user_id'] == userId)
          .toList();
    }

    final db   = await _database;
    final rows = await db.query(
      'saved_texts',
      where:     'user_id = ?',
      whereArgs: [userId],
      orderBy:   'saved_at DESC',
    );

    // Decode the stored JSON string back to a List
    return rows.map((r) {
      final map = Map<String, dynamic>.from(r);
      map['questions'] = jsonDecode(map['questions'] as String);
      return map;
    }).toList();
  }

  /// Deletes a single saved-text entry by its id.
  Future<void> deleteText(int id) async {
    if (kIsWeb) {
      _webTexts.removeWhere((r) => r['id'] == id);
      return;
    }
    final db = await _database;
    await db.delete('saved_texts', where: 'id = ?', whereArgs: [id]);
  }

  /// Deletes all quiz history for a user.
  Future<void> clearHistory(int userId) async {
    if (kIsWeb) {
      _webTexts.removeWhere((r) => r['user_id'] == userId);
      return;
    }
    final db = await _database;
    await db.delete(
      'saved_texts',
      where:     'user_id = ?',
      whereArgs: [userId],
    );
  }
}