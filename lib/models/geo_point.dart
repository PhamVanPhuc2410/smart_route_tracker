import 'package:latlong2/latlong.dart' as ll;

enum TrackingMode {
  realGps('Thực tế (GPS)'),
  simulation('Chạy thử (Mô phỏng)');

  const TrackingMode(this.label);
  final String label;
}

enum MapLayerType {
  standard('Mặc định'),
  satellite('Vệ tinh'),
  terrain('Địa hình'),
  dark('Ban đêm');

  const MapLayerType(this.label);
  final String label;
}

enum TravelMode {
  driving('Ô tô', 'driving'),
  cycling('Xe đạp', 'cycling'),
  walking('Đi bộ', 'walking');

  const TravelMode(this.label, this.osrmProfile);
  final String label;
  final String osrmProfile;
}

enum SavedPlaceCategory {
  home('Nhà riêng'),
  work('Công ty'),
  favorite('Yêu thích');

  const SavedPlaceCategory(this.label);
  final String label;

  static SavedPlaceCategory fromKey(String key) => switch (key) {
    'home' => SavedPlaceCategory.home,
    'work' => SavedPlaceCategory.work,
    _ => SavedPlaceCategory.favorite,
  };
}

class GeoPoint {
  const GeoPoint({
    required this.latitude,
    required this.longitude,
    this.accuracy = 0,
    this.speedMs = 0,
    this.altitude = 0,
    this.heading = 0,
    required this.timestamp,
  });

  final double latitude;
  final double longitude;
  final double accuracy;
  final double speedMs;
  final double altitude;
  final double heading;
  final DateTime timestamp;

  double get speedKmh => speedMs < 0 ? 0 : speedMs * 3.6;

  ll.LatLng toLatLng2() => ll.LatLng(latitude, longitude);

  Map<String, dynamic> toMap({int? trackId}) => {
    'track_id': ?trackId,
    'latitude': latitude,
    'longitude': longitude,
    'accuracy': accuracy,
    'speed_ms': speedMs,
    'altitude': altitude,
    'heading': heading,
    'timestamp': timestamp.millisecondsSinceEpoch,
  };

  factory GeoPoint.fromMap(Map<String, dynamic> map) => GeoPoint(
    latitude: (map['latitude'] as num).toDouble(),
    longitude: (map['longitude'] as num).toDouble(),
    accuracy: (map['accuracy'] as num?)?.toDouble() ?? 0,
    speedMs: (map['speed_ms'] as num?)?.toDouble() ?? 0,
    altitude: (map['altitude'] as num?)?.toDouble() ?? 0,
    heading: (map['heading'] as num?)?.toDouble() ?? 0,
    timestamp: DateTime.fromMillisecondsSinceEpoch(map['timestamp'] as int),
  );
}

class AppUser {
  const AppUser({
    required this.id,
    required this.username,
    required this.displayName,
    required this.avatarEmoji,
    required this.avatarColor,
    this.isGhostMode = false,
    this.latitude,
    this.longitude,
    this.speedKmh = 0,
    this.heading = 0,
    required this.updatedAt,
    this.trail = const [],
  });

  final String id;
  final String username;
  final String displayName;
  final String avatarEmoji;
  final int avatarColor;
  final bool isGhostMode;
  final double? latitude;
  final double? longitude;
  final double speedKmh;
  final double heading;
  final DateTime updatedAt;
  final List<GeoPoint> trail;

  bool get hasLocation => latitude != null && longitude != null;

  bool get isMoving => speedKmh >= 3.0;

  bool get isRecentlyActive =>
      DateTime.now().difference(updatedAt).inMinutes < 10;

  GeoPoint? get locationPoint => hasLocation
      ? GeoPoint(
          latitude: latitude!,
          longitude: longitude!,
          speedMs: speedKmh / 3.6,
          heading: heading,
          timestamp: updatedAt,
        )
      : null;

  AppUser copyWith({
    String? displayName,
    String? avatarEmoji,
    int? avatarColor,
    bool? isGhostMode,
    double? latitude,
    double? longitude,
    double? speedKmh,
    double? heading,
    DateTime? updatedAt,
    List<GeoPoint>? trail,
  }) => AppUser(
    id: id,
    username: username,
    displayName: displayName ?? this.displayName,
    avatarEmoji: avatarEmoji ?? this.avatarEmoji,
    avatarColor: avatarColor ?? this.avatarColor,
    isGhostMode: isGhostMode ?? this.isGhostMode,
    latitude: latitude ?? this.latitude,
    longitude: longitude ?? this.longitude,
    speedKmh: speedKmh ?? this.speedKmh,
    heading: heading ?? this.heading,
    updatedAt: updatedAt ?? this.updatedAt,
    trail: trail ?? this.trail,
  );

  Map<String, dynamic> toLocalMap({String? passwordHash}) => {
    'id': id,
    'username': username,
    'password_hash': ?passwordHash,
    'display_name': displayName,
    'avatar_emoji': avatarEmoji,
    'avatar_color': avatarColor,
    'is_ghost_mode': isGhostMode ? 1 : 0,
    'latitude': latitude,
    'longitude': longitude,
    'speed_kmh': speedKmh,
    'heading': heading,
    'updated_at': updatedAt.millisecondsSinceEpoch,
  };

  factory AppUser.fromLocalMap(Map<String, dynamic> map) => AppUser(
    id: map['id'] as String,
    username: map['username'] as String,
    displayName: map['display_name'] as String,
    avatarEmoji: map['avatar_emoji'] as String? ?? '😎',
    avatarColor: map['avatar_color'] as int? ?? 0xFF1A73E8,
    isGhostMode: (map['is_ghost_mode'] as int? ?? 0) == 1,
    latitude: (map['latitude'] as num?)?.toDouble(),
    longitude: (map['longitude'] as num?)?.toDouble(),
    speedKmh: (map['speed_kmh'] as num?)?.toDouble() ?? 0,
    heading: (map['heading'] as num?)?.toDouble() ?? 0,
    updatedAt: DateTime.fromMillisecondsSinceEpoch(
      (map['updated_at'] as int?) ?? DateTime.now().millisecondsSinceEpoch,
    ),
  );

  Map<String, dynamic> toSupabaseMap() => {
    'id': id,
    'username': username,
    'display_name': displayName,
    'avatar_emoji': avatarEmoji,
    'avatar_color': avatarColor,
    'is_ghost_mode': isGhostMode,
    'latitude': latitude,
    'longitude': longitude,
    'speed_kmh': speedKmh,
    'heading': heading,
    'updated_at': updatedAt.toUtc().toIso8601String(),
  };

  factory AppUser.fromSupabaseMap(Map<String, dynamic> map) => AppUser(
    id: map['id'].toString(),
    username: map['username'] as String? ?? 'user',
    displayName: map['display_name'] as String? ?? 'Người dùng',
    avatarEmoji: map['avatar_emoji'] as String? ?? '😎',
    avatarColor: (map['avatar_color'] as num?)?.toInt() ?? 0xFF1A73E8,
    isGhostMode: map['is_ghost_mode'] as bool? ?? false,
    latitude: (map['latitude'] as num?)?.toDouble(),
    longitude: (map['longitude'] as num?)?.toDouble(),
    speedKmh: (map['speed_kmh'] as num?)?.toDouble() ?? 0,
    heading: (map['heading'] as num?)?.toDouble() ?? 0,
    updatedAt: map['updated_at'] != null
        ? (DateTime.tryParse(map['updated_at'].toString())?.toLocal() ??
              DateTime.now())
        : DateTime.now(),
  );
}

class SelectedPin {
  const SelectedPin({
    required this.point,
    required this.title,
    this.subtitle = '',
    this.isLoading = false,
  });

  final GeoPoint point;
  final String title;
  final String subtitle;
  final bool isLoading;

  SelectedPin copyWith({
    String? title,
    String? subtitle,
    bool? isLoading,
  }) => SelectedPin(
    point: point,
    title: title ?? this.title,
    subtitle: subtitle ?? this.subtitle,
    isLoading: isLoading ?? this.isLoading,
  );
}

class RouteStep {
  const RouteStep({
    required this.instruction,
    required this.distanceMeters,
    required this.durationSeconds,
    this.maneuverLocation,
    this.maneuverType = 'turn',
    this.modifier = '',
  });

  final String instruction;
  final double distanceMeters;
  final double durationSeconds;
  final GeoPoint? maneuverLocation;
  final String maneuverType;
  final String modifier;
}

class RouteResult {
  const RouteResult({
    required this.points,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.summary,
    this.steps = const [],
    this.note,
    this.isOfflineFallback = false,
  });

  final List<GeoPoint> points;
  final double distanceMeters;
  final double durationSeconds;
  final String summary;
  final List<RouteStep> steps;
  final String? note;
  final bool isOfflineFallback;
}

class PlaceSuggestion {
  const PlaceSuggestion({
    required this.displayName,
    required this.latitude,
    required this.longitude,
    this.shortName,
  });

  final String displayName;
  final double latitude;
  final double longitude;
  final String? shortName;

  String get title {
    if (shortName != null && shortName!.trim().isNotEmpty) {
      return shortName!.trim();
    }
    return displayName.split(',').first.trim();
  }

  GeoPoint toGeoPoint() => GeoPoint(
    latitude: latitude,
    longitude: longitude,
    timestamp: DateTime.now(),
  );
}

class SavedPlace {
  const SavedPlace({
    this.id,
    required this.name,
    required this.address,
    required this.category,
    required this.latitude,
    required this.longitude,
    required this.createdAt,
  });

  final int? id;
  final String name;
  final String address;
  final SavedPlaceCategory category;
  final double latitude;
  final double longitude;
  final DateTime createdAt;

  GeoPoint toGeoPoint() => GeoPoint(
    latitude: latitude,
    longitude: longitude,
    timestamp: DateTime.now(),
  );

  Map<String, dynamic> toMap() => {
    'id': ?id,
    'name': name,
    'address': address,
    'category': category.name,
    'latitude': latitude,
    'longitude': longitude,
    'created_at': createdAt.millisecondsSinceEpoch,
  };

  factory SavedPlace.fromMap(Map<String, dynamic> map) => SavedPlace(
    id: map['id'] as int?,
    name: map['name'] as String,
    address: map['address'] as String? ?? '',
    category: SavedPlaceCategory.fromKey(map['category'] as String? ?? ''),
    latitude: (map['latitude'] as num).toDouble(),
    longitude: (map['longitude'] as num).toDouble(),
    createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
  );
}

class SearchHistoryItem {
  const SearchHistoryItem({
    this.id,
    required this.title,
    required this.address,
    required this.latitude,
    required this.longitude,
    required this.searchedAt,
  });

  final int? id;
  final String title;
  final String address;
  final double latitude;
  final double longitude;
  final DateTime searchedAt;

  GeoPoint toGeoPoint() => GeoPoint(
    latitude: latitude,
    longitude: longitude,
    timestamp: DateTime.now(),
  );

  Map<String, dynamic> toMap() => {
    'id': ?id,
    'title': title,
    'address': address,
    'latitude': latitude,
    'longitude': longitude,
    'searched_at': searchedAt.millisecondsSinceEpoch,
  };

  factory SearchHistoryItem.fromMap(Map<String, dynamic> map) =>
      SearchHistoryItem(
        id: map['id'] as int?,
        title: map['title'] as String,
        address: map['address'] as String? ?? '',
        latitude: (map['latitude'] as num).toDouble(),
        longitude: (map['longitude'] as num).toDouble(),
        searchedAt: DateTime.fromMillisecondsSinceEpoch(
          map['searched_at'] as int,
        ),
      );
}

class RecordedTrack {
  const RecordedTrack({
    this.id,
    required this.name,
    required this.startedAt,
    required this.endedAt,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.avgSpeedKmh,
    required this.maxSpeedKmh,
    this.pointCount = 0,
    this.points = const [],
    this.userId = '',
    this.dayKey = '',
  });

  final int? id;
  final String name;
  final DateTime startedAt;
  final DateTime endedAt;
  final double distanceMeters;
  final int durationSeconds;
  final double avgSpeedKmh;
  final double maxSpeedKmh;
  final int pointCount;
  final List<GeoPoint> points;
  final String userId;
  final String dayKey;

  int get totalPoints => points.isNotEmpty ? points.length : pointCount;

  RecordedTrack copyWith({List<GeoPoint>? points, String? name}) =>
      RecordedTrack(
        id: id,
        name: name ?? this.name,
        startedAt: startedAt,
        endedAt: endedAt,
        distanceMeters: distanceMeters,
        durationSeconds: durationSeconds,
        avgSpeedKmh: avgSpeedKmh,
        maxSpeedKmh: maxSpeedKmh,
        pointCount: points?.length ?? pointCount,
        points: points ?? this.points,
        userId: userId,
        dayKey: dayKey,
      );

  Map<String, dynamic> toMap() => {
    'id': ?id,
    'name': name,
    'started_at': startedAt.millisecondsSinceEpoch,
    'ended_at': endedAt.millisecondsSinceEpoch,
    'distance_meters': distanceMeters,
    'duration_seconds': durationSeconds,
    'avg_speed_kmh': avgSpeedKmh,
    'max_speed_kmh': maxSpeedKmh,
    'point_count': totalPoints,
    'user_id': userId,
    'day_key': dayKey,
  };

  factory RecordedTrack.fromMap(
    Map<String, dynamic> map, {
    List<GeoPoint> points = const [],
  }) => RecordedTrack(
    id: map['id'] as int?,
    name: map['name'] as String,
    startedAt: DateTime.fromMillisecondsSinceEpoch(map['started_at'] as int),
    endedAt: DateTime.fromMillisecondsSinceEpoch(map['ended_at'] as int),
    distanceMeters: (map['distance_meters'] as num).toDouble(),
    durationSeconds: map['duration_seconds'] as int,
    avgSpeedKmh: (map['avg_speed_kmh'] as num).toDouble(),
    maxSpeedKmh: (map['max_speed_kmh'] as num).toDouble(),
    pointCount: (map['point_count'] as int?) ?? points.length,
    points: points,
    userId: map['user_id'] as String? ?? '',
    dayKey: map['day_key'] as String? ?? '',
  );

  String toGpx() {
    final buffer = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln('<gpx version="1.1" creator="SmartRouteTracker">')
      ..writeln('  <trk>')
      ..writeln('    <name>${_escapeXml(name)}</name>')
      ..writeln('    <trkseg>');
    for (final p in points) {
      buffer.writeln(
        '      <trkpt lat="${p.latitude}" lon="${p.longitude}">'
        '<ele>${p.altitude.toStringAsFixed(1)}</ele>'
        '<time>${p.timestamp.toUtc().toIso8601String()}</time>'
        '</trkpt>',
      );
    }
    buffer
      ..writeln('    </trkseg>')
      ..writeln('  </trk>')
      ..writeln('</gpx>');
    return buffer.toString();
  }

  static String _escapeXml(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');
}
