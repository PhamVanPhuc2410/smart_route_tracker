import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/geo_point.dart';

class TrackDatabase {
  static final TrackDatabase instance = TrackDatabase._();
  TrackDatabase._();

  Database? _db;
  Future<Database>? _openingDb;

  Future<Database> get database async {
    if (_db != null) return _db!;
    try {
      _openingDb ??= _open();
      return await _openingDb!;
    } catch (_) {
      _openingDb = null;
      rethrow;
    }
  }

  Future<Database> _open() async {
    final dbDir = await getDatabasesPath();
    final dbPath = p.join(dbDir, 'smart_route_tracks.db');
    final db = await openDatabase(
      dbPath,
      version: 4,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await _ensureSchema(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        await _ensureSchema(db);
      },
      onOpen: (db) async {
        await _ensureSchema(db);
      },
    );
    _db = db;
    return db;
  }

  Future<void> _ensureSchema(Database db) async {
    await _createV1Tables(db);
    await _createV2Tables(db);
    await _migrateToV3(db);
  }

  Future<void> _createV1Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS tracks (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        started_at INTEGER NOT NULL,
        ended_at INTEGER NOT NULL,
        distance_meters REAL NOT NULL,
        duration_seconds INTEGER NOT NULL,
        avg_speed_kmh REAL NOT NULL,
        max_speed_kmh REAL NOT NULL,
        point_count INTEGER NOT NULL DEFAULT 0,
        user_id TEXT NOT NULL DEFAULT '',
        day_key TEXT NOT NULL DEFAULT ''
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS track_points (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        track_id INTEGER NOT NULL,
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        accuracy REAL NOT NULL DEFAULT 0,
        speed_ms REAL NOT NULL DEFAULT 0,
        altitude REAL NOT NULL DEFAULT 0,
        heading REAL NOT NULL DEFAULT 0,
        timestamp INTEGER NOT NULL,
        FOREIGN KEY (track_id) REFERENCES tracks(id) ON DELETE CASCADE
      )
    ''');

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_track_points_track_id ON track_points(track_id)',
    );
  }

  Future<void> _createV2Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS saved_places (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        address TEXT NOT NULL DEFAULT '',
        category TEXT NOT NULL DEFAULT 'favorite',
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        created_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS search_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        address TEXT NOT NULL DEFAULT '',
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        searched_at INTEGER NOT NULL
      )
    ''');
  }

  Future<void> _createV3Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS users (
        id TEXT PRIMARY KEY,
        username TEXT NOT NULL UNIQUE,
        password_hash TEXT NOT NULL,
        display_name TEXT NOT NULL,
        avatar_emoji TEXT NOT NULL DEFAULT '😎',
        avatar_color INTEGER NOT NULL DEFAULT 4279923688,
        is_ghost_mode INTEGER NOT NULL DEFAULT 0,
        latitude REAL,
        longitude REAL,
        speed_kmh REAL NOT NULL DEFAULT 0,
        heading REAL NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL
      )
    ''');
  }

  Future<void> _migrateToV3(Database db) async {
    await _createV3Tables(db);
    final cols = await db.rawQuery('PRAGMA table_info(tracks)');
    final colNames = cols.map((c) => c['name'] as String).toSet();
    if (!colNames.contains('user_id')) {
      await db.execute(
        "ALTER TABLE tracks ADD COLUMN user_id TEXT NOT NULL DEFAULT ''",
      );
    }
    if (!colNames.contains('day_key')) {
      await db.execute(
        "ALTER TABLE tracks ADD COLUMN day_key TEXT NOT NULL DEFAULT ''",
      );
    }
  }

  // ===== Tài khoản cục bộ =====

  static String hashPassword(String raw) {
    final bytes = utf8.encode('zenmap::$raw');
    var h1 = 0x811c9dc5;
    for (final b in bytes) {
      h1 ^= b;
      h1 = (h1 * 0x01000193) & 0xFFFFFFFF;
    }
    return h1.toRadixString(16).padLeft(8, '0');
  }

  Future<AppUser> registerLocalUser({
    required String username,
    required String password,
    required String displayName,
    required String avatarEmoji,
    required int avatarColor,
  }) async {
    final db = await database;
    final cleanUser = username.trim().toLowerCase();
    final existing = await db.query(
      'users',
      where: 'username = ?',
      whereArgs: [cleanUser],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      throw Exception('Tên đăng nhập "@$cleanUser" đã tồn tại.');
    }

    final now = DateTime.now();
    final user = AppUser(
      id: 'u_${cleanUser}_${now.millisecondsSinceEpoch}',
      username: cleanUser,
      displayName: displayName.trim().isEmpty ? cleanUser : displayName.trim(),
      avatarEmoji: avatarEmoji,
      avatarColor: avatarColor,
      updatedAt: now,
    );
    await db.insert(
      'users',
      user.toLocalMap(passwordHash: hashPassword(password)),
    );
    return user;
  }

  Future<AppUser?> loginLocalUser({
    required String username,
    required String password,
  }) async {
    final db = await database;
    final cleanUser = username.trim().toLowerCase();
    final rows = await db.query(
      'users',
      where: 'username = ? AND password_hash = ?',
      whereArgs: [cleanUser, hashPassword(password)],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return AppUser.fromLocalMap(rows.first);
  }

  Future<AppUser?> getUserById(String userId) async {
    final db = await database;
    final rows = await db.query(
      'users',
      where: 'id = ?',
      whereArgs: [userId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return AppUser.fromLocalMap(rows.first);
  }

  Future<void> upsertLocalUser(AppUser user, {String? passwordHash}) async {
    final db = await database;
    final existing = await db.query(
      'users',
      where: 'id = ?',
      whereArgs: [user.id],
      limit: 1,
    );
    if (existing.isEmpty) {
      await db.insert(
        'users',
        user.toLocalMap(passwordHash: passwordHash ?? hashPassword('')),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } else {
      await db.update(
        'users',
        {
          'display_name': user.displayName,
          'avatar_emoji': user.avatarEmoji,
          'avatar_color': user.avatarColor,
          'is_ghost_mode': user.isGhostMode ? 1 : 0,
          'latitude': user.latitude,
          'longitude': user.longitude,
          'speed_kmh': user.speedKmh,
          'heading': user.heading,
          'updated_at': user.updatedAt.millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [user.id],
      );
    }
  }

  Future<List<AppUser>> getAllLocalUsers({String? excludeUserId}) async {
    final db = await database;
    final rows = excludeUserId == null
        ? await db.query('users', orderBy: 'updated_at DESC')
        : await db.query(
            'users',
            where: 'id != ?',
            whereArgs: [excludeUserId],
            orderBy: 'updated_at DESC',
          );
    return rows.map(AppUser.fromLocalMap).toList();
  }

  // ===== Tự động lưu vết theo ngày (đi tới đâu lưu ngay tới đó) =====

  Future<RecordedTrack> getOrCreateDailyTrack({
    required String userId,
    required String dayKey,
    required String defaultName,
  }) async {
    final db = await database;
    final rows = await db.query(
      'tracks',
      where: 'user_id = ? AND day_key = ?',
      whereArgs: [userId, dayKey],
      limit: 1,
    );
    if (rows.isNotEmpty) {
      final track = RecordedTrack.fromMap(rows.first);
      final pts = await getTrackPoints(track.id!);
      return track.copyWith(points: pts);
    }

    final now = DateTime.now();
    final track = RecordedTrack(
      name: defaultName,
      startedAt: now,
      endedAt: now,
      distanceMeters: 0,
      durationSeconds: 0,
      avgSpeedKmh: 0,
      maxSpeedKmh: 0,
      pointCount: 0,
      userId: userId,
      dayKey: dayKey,
    );
    final id = await db.insert('tracks', track.toMap());
    return RecordedTrack(
      id: id,
      name: track.name,
      startedAt: track.startedAt,
      endedAt: track.endedAt,
      distanceMeters: 0,
      durationSeconds: 0,
      avgSpeedKmh: 0,
      maxSpeedKmh: 0,
      pointCount: 0,
      userId: userId,
      dayKey: dayKey,
    );
  }

  Future<void> appendTrackPoint({
    required int trackId,
    required GeoPoint point,
    required double totalDistanceMeters,
    required int durationSeconds,
    required double avgSpeedKmh,
    required double maxSpeedKmh,
    required int pointCount,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('track_points', point.toMap(trackId: trackId));
      await txn.update(
        'tracks',
        {
          'ended_at': point.timestamp.millisecondsSinceEpoch,
          'distance_meters': totalDistanceMeters,
          'duration_seconds': durationSeconds,
          'avg_speed_kmh': avgSpeedKmh,
          'max_speed_kmh': maxSpeedKmh,
          'point_count': pointCount,
        },
        where: 'id = ?',
        whereArgs: [trackId],
      );
    });
  }

  Future<int> saveTrack(RecordedTrack track) async {
    final db = await database;
    return db.transaction((txn) async {
      final trackId = await txn.insert('tracks', track.toMap());
      final batch = txn.batch();
      for (final pt in track.points) {
        batch.insert('track_points', pt.toMap(trackId: trackId));
      }
      await batch.commit(noResult: true);
      return trackId;
    });
  }

  Future<List<RecordedTrack>> getTrackSummaries({String? userId}) async {
    final db = await database;
    final rows = (userId == null || userId.isEmpty)
        ? await db.query('tracks', orderBy: 'ended_at DESC')
        : await db.query(
            'tracks',
            where: "user_id = ? OR user_id = ''",
            whereArgs: [userId],
            orderBy: 'ended_at DESC',
          );
    return rows.map((row) => RecordedTrack.fromMap(row)).toList();
  }

  Future<List<GeoPoint>> getTrackPoints(int trackId) async {
    final db = await database;
    final ptRows = await db.query(
      'track_points',
      where: 'track_id = ?',
      whereArgs: [trackId],
      orderBy: 'timestamp ASC',
    );
    return ptRows.map(GeoPoint.fromMap).toList();
  }

  Future<void> renameTrack(int trackId, String newName) async {
    final db = await database;
    await db.update(
      'tracks',
      {'name': newName},
      where: 'id = ?',
      whereArgs: [trackId],
    );
  }

  Future<void> deleteTrack(int trackId) async {
    final db = await database;
    await db.delete('tracks', where: 'id = ?', whereArgs: [trackId]);
  }

  // ===== Địa điểm đã lưu =====

  Future<int> savePlace(SavedPlace place) async {
    final db = await database;
    if (place.category == SavedPlaceCategory.home ||
        place.category == SavedPlaceCategory.work) {
      await db.delete(
        'saved_places',
        where: 'category = ?',
        whereArgs: [place.category.name],
      );
    }
    return db.insert('saved_places', place.toMap());
  }

  Future<List<SavedPlace>> getSavedPlaces() async {
    final db = await database;
    final rows = await db.query('saved_places', orderBy: 'created_at DESC');
    return rows.map(SavedPlace.fromMap).toList();
  }

  Future<void> deleteSavedPlace(int placeId) async {
    final db = await database;
    await db.delete('saved_places', where: 'id = ?', whereArgs: [placeId]);
  }

  // ===== Lịch sử tìm kiếm =====

  Future<void> addSearchHistory(SearchHistoryItem item) async {
    final db = await database;
    await db.delete(
      'search_history',
      where: 'title = ?',
      whereArgs: [item.title],
    );
    await db.insert('search_history', item.toMap());
    await db.execute('''
      DELETE FROM search_history
      WHERE id NOT IN (
        SELECT id FROM search_history ORDER BY searched_at DESC LIMIT 15
      )
    ''');
  }

  Future<List<SearchHistoryItem>> getSearchHistory() async {
    final db = await database;
    final rows = await db.query(
      'search_history',
      orderBy: 'searched_at DESC',
      limit: 15,
    );
    return rows.map(SearchHistoryItem.fromMap).toList();
  }

  Future<void> clearSearchHistory() async {
    final db = await database;
    await db.delete('search_history');
  }
}
