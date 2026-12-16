import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/geo_point.dart';

class SocialSyncService {
  SocialSyncService({SupabaseClient? client}) : _overrideClient = client;

  final SupabaseClient? _overrideClient;
  RealtimeChannel? _liveChannel;
  bool _isRealtimeConnected = false;

  static const String _userSelectCols =
      'id,username,display_name,avatar_emoji,avatar_color,is_ghost_mode,'
      'latitude,longitude,speed_kmh,heading,updated_at';

  SupabaseClient? get _client {
    if (_overrideClient != null) return _overrideClient;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  bool get isCloudConfigured => _client != null;
  bool get isRealtimeConnected => _isRealtimeConnected;

  // Đăng ký kênh Supabase Realtime Broadcast để nhận vị trí & tốc độ bạn bè tức thì (~100ms).
  void subscribeLiveUsers({
    required String excludeUserId,
    required void Function(AppUser user) onUserUpdate,
    void Function(bool connected)? onStatusChanged,
  }) {
    final client = _client;
    if (client == null) return;

    unsubscribeLiveUsers();

    final channel = client.channel('zenly_live_map');
    channel
        .onBroadcast(
          event: 'user_loc',
          callback: (payload) {
            try {
              if (payload['id'] == null) return;
              final user = AppUser.fromSupabaseMap(payload);
              if (user.id == excludeUserId) return;
              onUserUpdate(user);
            } catch (_) {}
          },
        )
        .subscribe((status, [error]) {
          _isRealtimeConnected = status == RealtimeSubscribeStatus.subscribed;
          onStatusChanged?.call(_isRealtimeConnected);
        });
    _liveChannel = channel;
  }

  void unsubscribeLiveUsers() {
    final ch = _liveChannel;
    _liveChannel = null;
    _isRealtimeConnected = false;
    if (ch != null) {
      final client = _client;
      if (client != null) {
        unawaited(client.removeChannel(ch));
      } else {
        unawaited(ch.unsubscribe());
      }
    }
  }

  // Phát vị trí tức thì qua WebSocket Realtime (rất nhẹ, không chờ ghi database).
  void broadcastUserState(AppUser user) {
    final ch = _liveChannel;
    if (ch != null && ch.canPush) {
      unawaited(
        ch.sendBroadcastMessage(
          event: 'user_loc',
          payload: user.toSupabaseMap(),
        ),
      );
    }
  }

  // Kiểm tra kết nối tới bảng map_users trên Supabase.
  Future<bool> testCloudConnection() async {
    final client = _client;
    if (client == null) return false;
    try {
      await client
          .from('map_users')
          .select('id')
          .limit(1)
          .timeout(const Duration(seconds: 6));
      return true;
    } catch (_) {
      return false;
    }
  }

  // Đăng ký tài khoản lên server chung qua Supabase SDK.
  Future<AppUser> registerCloudUser({
    required AppUser user,
    required String passwordHash,
  }) async {
    final client = _client;
    if (client == null) {
      throw Exception('Chưa kết nối được tới máy chủ.');
    }

    final existing = await client
        .from('map_users')
        .select('id')
        .eq('username', user.username)
        .limit(1)
        .timeout(const Duration(seconds: 8));
    if (existing.isNotEmpty) {
      throw Exception(
        'Tên đăng nhập "@${user.username}" đã tồn tại trên hệ thống.',
      );
    }

    final body = user.toSupabaseMap()..['password_hash'] = passwordHash;
    await client
        .from('map_users')
        .insert(body)
        .timeout(const Duration(seconds: 8));
    return user;
  }

  // Đăng nhập tài khoản từ server chung (hỗ trợ đăng nhập trên máy khác).
  Future<AppUser?> loginCloudUser({
    required String username,
    required String passwordHash,
  }) async {
    final client = _client;
    if (client == null) return null;
    try {
      final row = await client
          .from('map_users')
          .select(_userSelectCols)
          .eq('username', username)
          .eq('password_hash', passwordHash)
          .maybeSingle()
          .timeout(const Duration(seconds: 8));
      if (row == null) return null;
      return AppUser.fromSupabaseMap(row);
    } catch (_) {
      return null;
    }
  }

  // Đẩy vị trí & tốc độ hiện tại lên server + phát Realtime tới mọi người.
  Future<void> pushUserState(AppUser user) async {
    broadcastUserState(user);
    final client = _client;
    if (client == null) return;
    try {
      await client
          .from('map_users')
          .upsert(user.toSupabaseMap(), onConflict: 'id')
          .timeout(const Duration(seconds: 6));
    } catch (_) {}
  }

  // Đẩy điểm lưu vết mới lên server để người khác xem được vết di chuyển hôm nay.
  Future<void> pushTrailPoint({
    required String userId,
    required String dayKey,
    required GeoPoint point,
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      await client
          .from('user_trails')
          .insert({
            'user_id': userId,
            'day_key': dayKey,
            'latitude': point.latitude,
            'longitude': point.longitude,
            'speed_kmh': point.speedKmh,
            'recorded_at': point.timestamp.toUtc().toIso8601String(),
          })
          .timeout(const Duration(seconds: 6));
    } catch (_) {}
  }

  // Lấy danh sách tất cả người dùng thật khác đang hiện trên bản đồ chung.
  Future<List<AppUser>> fetchOtherCloudUsers({
    required String excludeUserId,
  }) async {
    final client = _client;
    if (client == null) return const [];
    try {
      final rows = await client
          .from('map_users')
          .select(_userSelectCols)
          .eq('is_ghost_mode', false)
          .not('latitude', 'is', null)
          .not('longitude', 'is', null)
          .neq('id', excludeUserId)
          .order('updated_at', ascending: false)
          .limit(50)
          .timeout(const Duration(seconds: 5));
      return rows.map(AppUser.fromSupabaseMap).toList();
    } catch (_) {
      return const [];
    }
  }

  // Lấy vết di chuyển trong ngày của một người dùng bất kỳ trên server.
  Future<List<GeoPoint>> fetchCloudUserTrail({
    required String userId,
    required String dayKey,
  }) async {
    final client = _client;
    if (client == null) return const [];
    try {
      final rows = await client
          .from('user_trails')
          .select('latitude,longitude,speed_kmh,recorded_at')
          .eq('user_id', userId)
          .eq('day_key', dayKey)
          .order('recorded_at', ascending: true)
          .limit(300)
          .timeout(const Duration(seconds: 6));
      return rows.map((m) {
        return GeoPoint(
          latitude: (m['latitude'] as num).toDouble(),
          longitude: (m['longitude'] as num).toDouble(),
          speedMs: ((m['speed_kmh'] as num?)?.toDouble() ?? 0) / 3.6,
          timestamp: m['recorded_at'] != null
              ? (DateTime.tryParse(m['recorded_at'].toString())?.toLocal() ??
                    DateTime.now())
              : DateTime.now(),
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }
}
