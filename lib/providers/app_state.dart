import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/geo_point.dart';
import '../services/dijkstra_solver.dart';
import '../services/location_service.dart';
import '../services/routing_service.dart';
import '../services/social_sync_service.dart';
import '../services/track_database.dart';

class AppState extends ChangeNotifier {
  AppState({
    LocationService? locationService,
    RoutingService? routingService,
    TrackDatabase? trackDatabase,
    SocialSyncService? socialSyncService,
  }) : _locationService = locationService ?? LocationService(),
       _routingService = routingService ?? RoutingService(),
       _trackDatabase = trackDatabase ?? TrackDatabase.instance,
       _socialSync = socialSyncService ?? SocialSyncService();

  final LocationService _locationService;
  final RoutingService _routingService;
  final TrackDatabase _trackDatabase;
  final SocialSyncService _socialSync;

  static final GeoPoint defaultCenter = GeoPoint(
    latitude: 10.7769,
    longitude: 106.7009,
    timestamp: DateTime.fromMillisecondsSinceEpoch(0),
  );

  // ===== Tài khoản & Zenly Social Map =====
  bool _isAuthReady = false;
  AppUser? _currentUser;
  bool _cloudConnected = false;
  List<AppUser> _cloudUsers = [];
  List<AppUser> _localOtherUsers = [];
  List<AppUser> _cachedOtherUsers = const [];
  String _cloudUsersSignature = '';
  bool _isPollingCloud = false;
  AppUser? _selectedUser;
  List<GeoPoint> _viewingUserTrail = const [];
  String? _viewingTrailOwnerName;
  Timer? _socialTimer;
  DateTime? _lastCloudPushAt;
  DateTime? _lastBroadcastAt;
  GeoPoint? _lastPushedPoint;
  double _lastPushedSpeed = -1;
  DateTime? _lastTrailPushAt;
  GeoPoint? _lastTrailPushedPoint;
  DateTime? _lastPrefsLocSaveAt;

  // ===== Bản đồ & giao diện =====
  MapLayerType _mapLayer = MapLayerType.standard;
  bool _darkModeEnabled = false;
  TravelMode _travelMode = TravelMode.driving;

  // ===== Định vị GPS =====
  GeoPoint? _currentLocation;
  double _userHeading = 0;
  LocationPermissionStatus _permissionStatus = LocationPermissionStatus.denied;
  bool _followUser = true;
  bool _isLocating = false;
  String? _statusMessage;
  bool _foregroundStreamActive = false;

  // ===== Camera bản đồ =====
  GeoPoint _cameraTarget = defaultCenter;
  double? _cameraTargetZoom;
  int _cameraMoveVersion = 0;
  List<GeoPoint> _cameraBoundsPoints = const [];
  int _cameraBoundsVersion = 0;

  // ===== Ghim & Tìm đường Google Maps =====
  SelectedPin? _selectedPin;
  GeoPoint? _originPoint;
  String? _originLabel;
  GeoPoint? _destinationPoint;
  String? _destinationLabel;
  List<GeoPoint> _waypoints = const [];
  List<RouteResult> _routes = const [];
  int _selectedRouteIndex = 0;
  List<double> _routeSuffixDistances = const [];
  bool _isRouting = false;
  String? _routeError;
  int _routeRequestId = 0;

  // ===== Dẫn đường trực tiếp =====
  bool _isNavigating = false;
  int _currentStepIndex = 0;
  double _distanceToNextTurnMeters = 0;
  double _remainingDistanceMeters = 0;
  double _remainingDurationSeconds = 0;
  bool _hasArrived = false;
  int _arrivalEventVersion = 0;
  String _arrivedDestinationName = '';
  double _arrivedTotalDistanceMeters = 0;
  DateTime? _lastRerouteAt;
  String? _navigationNotice;

  // ===== Tự động lưu vết theo ngày ("đi tới đâu lưu vết tới đó") =====
  bool _autoTrackEnabled = true;
  bool _showMyTrail = true;
  int? _todayTrackId;
  String _todayDayKey = '';
  DateTime? _todayStartedAt;
  double _todayDistanceMeters = 0;
  double _todayMaxSpeedKmh = 0;
  final List<GeoPoint> _liveTrackPoints = [];
  List<GeoPoint> _displayLiveTrackPoints = const [];
  List<RecordedTrack> _savedTracks = [];
  RecordedTrack? _replayingTrack;
  int _pointsSinceSummaryReload = 0;

  // ===== Địa điểm đã lưu & lịch sử tìm kiếm =====
  List<SavedPlace> _savedPlaces = [];
  List<SearchHistoryItem> _searchHistory = [];

  // ===== 2 chế độ: Thực tế (GPS) / Chạy thử (Mô phỏng) =====
  TrackingMode _trackingMode = TrackingMode.realGps;
  bool _isSimMoving = false;
  double _simulatedSpeedKmh = 80.0;
  Timer? _simTimer;
  Timer? _gpsRetryTimer;
  int _simSegIndex = 0;
  double _simSegProgressMeters = 0;
  int _distanceFilterMeters = 3;
  int _demoCaptureRequestId = 0;

  StreamSubscription<GeoPoint>? _locationSub;
  StreamSubscription<bool>? _serviceStatusSub;

  // ===== Getters =====
  bool get isAuthReady => _isAuthReady;
  AppUser? get currentUser => _currentUser;
  bool get isLoggedIn => _currentUser != null;
  bool get isCloudConnected => _cloudConnected;

  List<AppUser> get otherUsers => _cachedOtherUsers;

  void _rebuildOtherUsersCache() {
    final byId = <String, AppUser>{};
    for (final u in _localOtherUsers) {
      if (!u.isGhostMode && u.hasLocation) {
        byId[u.id] = u;
      }
    }
    for (final u in _cloudUsers) {
      if (!u.isGhostMode && u.hasLocation) {
        byId[u.id] = u;
      }
    }
    _cachedOtherUsers = List.unmodifiable(byId.values);
  }

  AppUser? get selectedUser {
    if (_selectedUser == null) return null;
    for (final u in otherUsers) {
      if (u.id == _selectedUser!.id) return u;
    }
    return _selectedUser;
  }

  List<GeoPoint> get viewingUserTrail => _viewingUserTrail;
  String? get viewingTrailOwnerName => _viewingTrailOwnerName;

  MapLayerType get mapLayer => _mapLayer;
  bool get darkModeEnabled => _darkModeEnabled;
  TravelMode get travelMode => _travelMode;

  GeoPoint? get currentLocation => _currentLocation;
  double get userHeading => _userHeading;
  GeoPoint get effectiveCenter => _currentLocation ?? _cameraTarget;
  LocationPermissionStatus get permissionStatus => _permissionStatus;
  bool get followUser => _followUser;
  bool get isLocating => _isLocating;
  String? get statusMessage => _statusMessage;

  GeoPoint get cameraTarget => _cameraTarget;
  double? get cameraTargetZoom => _cameraTargetZoom;
  int get cameraMoveVersion => _cameraMoveVersion;
  List<GeoPoint> get cameraBoundsPoints => _cameraBoundsPoints;
  int get cameraBoundsVersion => _cameraBoundsVersion;

  SelectedPin? get selectedPin => _selectedPin;

  GeoPoint? get customOriginPoint => _originPoint;
  GeoPoint? get effectiveOrigin => _originPoint ?? _currentLocation;
  String get originLabel => _originLabel ?? 'Vị trí của bạn';
  GeoPoint? get destinationPoint => _destinationPoint;
  String? get destinationLabel => _destinationLabel;
  List<GeoPoint> get waypoints => _waypoints;
  List<RouteResult> get routes => _routes;
  int get selectedRouteIndex => _selectedRouteIndex;
  RouteResult? get activeRoute => _routes.isEmpty
      ? null
      : _routes[_selectedRouteIndex.clamp(0, _routes.length - 1)];
  bool get isRouting => _isRouting;
  String? get routeError => _routeError;

  bool get isNavigating => _isNavigating;
  int get currentStepIndex => _currentStepIndex;
  RouteStep? get currentStep {
    final steps = activeRoute?.steps;
    if (steps == null || steps.isEmpty) return null;
    return steps[_currentStepIndex.clamp(0, steps.length - 1)];
  }

  RouteStep? get nextStep {
    final steps = activeRoute?.steps;
    if (steps == null || _currentStepIndex + 1 >= steps.length) return null;
    return steps[_currentStepIndex + 1];
  }

  double get distanceToNextTurnMeters => _distanceToNextTurnMeters;
  double get remainingDistanceMeters => _remainingDistanceMeters;
  double get remainingDurationSeconds => _remainingDurationSeconds;
  bool get hasArrived => _hasArrived;
  int get arrivalEventVersion => _arrivalEventVersion;
  String get arrivedDestinationName => _arrivedDestinationName;
  double get arrivedTotalDistanceMeters => _arrivedTotalDistanceMeters;
  String? get navigationNotice => _navigationNotice;

  bool get autoTrackEnabled => _autoTrackEnabled;
  bool get showMyTrail => _showMyTrail;
  double get todayDistanceMeters => _todayDistanceMeters;
  double get todayMaxSpeedKmh => _todayMaxSpeedKmh;
  double get currentSpeedKmh => _currentLocation?.speedKmh ?? 0;
  List<GeoPoint> get liveTrackPoints => List.unmodifiable(_liveTrackPoints);
  List<GeoPoint> get displayLiveTrackPoints => _displayLiveTrackPoints;
  List<RecordedTrack> get savedTracks => _savedTracks;
  RecordedTrack? get replayingTrack => _replayingTrack;

  List<SavedPlace> get savedPlaces => _savedPlaces;
  List<SearchHistoryItem> get searchHistory => _searchHistory;

  SavedPlace? get homePlace {
    for (final p in _savedPlaces) {
      if (p.category == SavedPlaceCategory.home) return p;
    }
    return null;
  }

  SavedPlace? get workPlace {
    for (final p in _savedPlaces) {
      if (p.category == SavedPlaceCategory.work) return p;
    }
    return null;
  }

  TrackingMode get trackingMode => _trackingMode;
  bool get isSimulating => _trackingMode == TrackingMode.simulation;
  bool get isSimMoving => _isSimMoving;
  double get simulatedSpeedKmh => _simulatedSpeedKmh;
  int get distanceFilterMeters => _distanceFilterMeters;

  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    _distanceFilterMeters = prefs.getInt('distance_filter') ?? 3;
    _followUser = prefs.getBool('follow_user') ?? true;
    _darkModeEnabled = prefs.getBool('dark_mode') ?? false;
    _autoTrackEnabled = prefs.getBool('auto_track_enabled') ?? true;
    _showMyTrail = prefs.getBool('show_my_trail') ?? true;
    _trackingMode = (prefs.getString('tracking_mode') == 'simulation')
        ? TrackingMode.simulation
        : TrackingMode.realGps;
    _simulatedSpeedKmh = (prefs.getDouble('sim_speed_kmh') ?? 80.0).clamp(
      10.0,
      300.0,
    );
    if (_darkModeEnabled) {
      _mapLayer = MapLayerType.dark;
    }

    // Mở bản đồ ngay tại tọa độ gần nhất để không bị giật/chờ GPS lạnh
    final lastLat = prefs.getDouble('last_lat');
    final lastLng = prefs.getDouble('last_lng');
    if (lastLat != null && lastLng != null) {
      _cameraTarget = GeoPoint(
        latitude: lastLat,
        longitude: lastLng,
        timestamp: DateTime.now(),
      );
    }

    final savedUserId = prefs.getString('current_user_id');
    if (savedUserId != null && savedUserId.isNotEmpty) {
      _currentUser = await _trackDatabase.getUserById(savedUserId);
    }

    _isAuthReady = true;
    notifyListeners();

    if (_currentUser != null) {
      unawaited(_onUserSessionStarted());
    }
  }

  Future<void> _onUserSessionStarted() async {
    // Khởi chạy song song dữ liệu cục bộ, định vị GPS và đồng bộ bạn bè (không chặn nhau)
    _startSocialSyncLoop();
    _listenGpsServiceStatus();
    if (_socialSync.isCloudConfigured) {
      unawaited(_pollCloudUsers());
    }
    if (_trackingMode == TrackingMode.realGps) {
      unawaited(refreshLocationAndStream(forceHardwareGps: true));
    } else {
      unawaited(_captureInitialGpsForDemo());
    }

    await Future.wait([
      _ensureTodayTrackLoaded(),
      loadSavedTracks(),
      loadSavedPlaces(),
      loadSearchHistory(),
      _loadLocalOtherUsers(),
    ]);
    notifyListeners();
  }

  // ===== Đăng ký / Đăng nhập / Đăng xuất / Ghost Mode =====

  Future<void> registerAccount({
    required String username,
    required String password,
    required String displayName,
    required String avatarEmoji,
    required int avatarColor,
  }) async {
    final cleanUser = username.trim().toLowerCase();
    if (cleanUser.length < 3) {
      throw Exception('Tên đăng nhập cần ít nhất 3 ký tự.');
    }
    if (password.length < 4) {
      throw Exception('Mật khẩu cần ít nhất 4 ký tự.');
    }

    final now = DateTime.now();
    final passwordHash = TrackDatabase.hashPassword(password);
    final candidate = AppUser(
      id: 'u_${cleanUser}_${now.millisecondsSinceEpoch}',
      username: cleanUser,
      displayName: displayName.trim().isEmpty ? cleanUser : displayName.trim(),
      avatarEmoji: avatarEmoji,
      avatarColor: avatarColor,
      updatedAt: now,
    );

    // Đảm bảo database cục bộ đã mở & tạo đủ bảng trước khi đăng ký lên cloud
    await _trackDatabase.database;

    if (_socialSync.isCloudConfigured) {
      try {
        await _socialSync.registerCloudUser(
          user: candidate,
          passwordHash: passwordHash,
        );
        _cloudConnected = true;
      } catch (e) {
        if (e.toString().contains('đã tồn tại')) {
          rethrow;
        }
        // Vẫn cho dùng cục bộ nếu tạm thời mất mạng
      }
    }

    await _trackDatabase.upsertLocalUser(
      candidate,
      passwordHash: passwordHash,
    );
    final user = candidate;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('current_user_id', user.id);
    _currentUser = user;
    notifyListeners();
    await _onUserSessionStarted();
  }

  Future<void> loginAccount({
    required String username,
    required String password,
  }) async {
    final cleanUser = username.trim().toLowerCase();
    var user = await _trackDatabase.loginLocalUser(
      username: cleanUser,
      password: password,
    );

    if (user == null && _socialSync.isCloudConfigured) {
      user = await _socialSync.loginCloudUser(
        username: cleanUser,
        passwordHash: TrackDatabase.hashPassword(password),
      );
      if (user != null) {
        await _trackDatabase.upsertLocalUser(
          user,
          passwordHash: TrackDatabase.hashPassword(password),
        );
      }
    }

    if (user == null) {
      throw Exception('Sai tên đăng nhập hoặc mật khẩu.');
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('current_user_id', user.id);
    _currentUser = user;
    notifyListeners();
    await _onUserSessionStarted();
  }

  Future<void> logoutAccount() async {
    _stopSimMovement();
    _stopLocationStream();
    _serviceStatusSub?.cancel();
    _serviceStatusSub = null;
    _socialTimer?.cancel();
    _socialSync.unsubscribeLiveUsers();
    _isNavigating = false;
    _selectedUser = null;
    _viewingUserTrail = const [];
    _viewingTrailOwnerName = null;
    _todayTrackId = null;
    _liveTrackPoints.clear();
    _displayLiveTrackPoints = const [];
    _cloudUsers = [];
    _localOtherUsers = [];
    _cachedOtherUsers = const [];
    _cloudUsersSignature = '';
    _lastCloudPushAt = null;
    _lastBroadcastAt = null;
    _lastPushedPoint = null;
    _lastPushedSpeed = -1;
    _lastTrailPushAt = null;
    _lastTrailPushedPoint = null;
    _todayDistanceMeters = 0;
    _todayMaxSpeedKmh = 0;
    _currentUser = null;

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('current_user_id');
    notifyListeners();
  }

  Future<void> toggleGhostMode() async {
    final user = _currentUser;
    if (user == null) return;
    _currentUser = user.copyWith(
      isGhostMode: !user.isGhostMode,
      updatedAt: DateTime.now(),
    );
    await _trackDatabase.upsertLocalUser(_currentUser!);
    if (_socialSync.isCloudConfigured) {
      unawaited(_socialSync.pushUserState(_currentUser!));
    }
    notifyListeners();
  }

  Future<void> updateUserProfile({
    required String displayName,
    required String avatarEmoji,
    required int avatarColor,
  }) async {
    final user = _currentUser;
    if (user == null) return;
    _currentUser = user.copyWith(
      displayName: displayName.trim().isEmpty
          ? user.username
          : displayName.trim(),
      avatarEmoji: avatarEmoji,
      avatarColor: avatarColor,
      updatedAt: DateTime.now(),
    );
    await _trackDatabase.upsertLocalUser(_currentUser!);
    if (_socialSync.isCloudConfigured) {
      unawaited(_socialSync.pushUserState(_currentUser!));
    }
    notifyListeners();
  }

  // ===== Đồng bộ bạn bè trực tiếp =====

  Future<void> _loadLocalOtherUsers() async {
    _localOtherUsers = await _trackDatabase.getAllLocalUsers(
      excludeUserId: _currentUser?.id,
    );
    _rebuildOtherUsersCache();
  }

  void _startSocialSyncLoop() {
    _socialTimer?.cancel();
    final me = _currentUser;
    if (me != null && _socialSync.isCloudConfigured) {
      _socialSync.subscribeLiveUsers(
        excludeUserId: me.id,
        onUserUpdate: _onRealtimeUserUpdate,
        onStatusChanged: (connected) {
          if (connected && !_cloudConnected) {
            _cloudConnected = true;
            notifyListeners();
          }
        },
      );
    }

    // Khi WebSocket Realtime hoạt động thì chỉ cần đối soát nhẹ mỗi 6 giây;
    // nếu mất WebSocket tạm thời sẽ tự fallback về poll nhanh mỗi 2 giây.
    var tickCount = 0;
    _socialTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      tickCount++;
      if (!_socialSync.isCloudConfigured || _isPollingCloud) return;
      if (_socialSync.isRealtimeConnected && tickCount % 3 != 0) return;
      unawaited(_pollCloudUsers());
    });
  }

  void _onRealtimeUserUpdate(AppUser incoming) {
    final idx = _cloudUsers.indexWhere((u) => u.id == incoming.id);
    if (incoming.isGhostMode || !incoming.hasLocation) {
      if (idx >= 0) {
        _cloudUsers.removeAt(idx);
        _cloudUsersSignature = _buildUsersSignature(_cloudUsers);
        _rebuildOtherUsersCache();
        notifyListeners();
      }
      return;
    }

    if (idx >= 0) {
      _cloudUsers[idx] = incoming;
    } else {
      _cloudUsers.add(incoming);
    }
    _cloudConnected = true;
    _cloudUsersSignature = _buildUsersSignature(_cloudUsers);
    _rebuildOtherUsersCache();
    notifyListeners();
  }

  String _buildUsersSignature(List<AppUser> users) => users
      .map(
        (u) =>
            '${u.id}:${u.latitude?.toStringAsFixed(5)}:${u.longitude?.toStringAsFixed(5)}:${u.speedKmh.round()}:${u.updatedAt.millisecondsSinceEpoch}',
      )
      .join('|');

  Future<void> _pollCloudUsers() async {
    final me = _currentUser;
    if (me == null || !_socialSync.isCloudConfigured || _isPollingCloud) return;
    _isPollingCloud = true;
    try {
      final fetched = await _socialSync.fetchOtherCloudUsers(
        excludeUserId: me.id,
      );
      // Giữ bản mới hơn nếu vừa nhận gói Realtime WebSocket mới hơn bản ghi DB
      final now = DateTime.now();
      final prevById = {for (final u in _cloudUsers) u.id: u};
      final merged = fetched.map((u) {
        final prev = prevById[u.id];
        if (prev != null &&
            prev.updatedAt.isAfter(u.updatedAt) &&
            now.difference(prev.updatedAt).inSeconds < 10) {
          return prev;
        }
        return u;
      }).toList();

      final sig = _buildUsersSignature(merged);
      final changed = sig != _cloudUsersSignature || !_cloudConnected;
      _cloudUsers = merged;
      _cloudConnected = true;
      if (changed) {
        _cloudUsersSignature = sig;
        _rebuildOtherUsersCache();
        notifyListeners();
      }
    } finally {
      _isPollingCloud = false;
    }
  }

  void selectUser(AppUser user, {bool focusCamera = true}) {
    if (_isNavigating) return;
    _selectedPin = null;
    _selectedUser = user;
    if (focusCamera && user.locationPoint != null) {
      moveCameraTo(user.locationPoint!, zoom: 16.0);
    }
    notifyListeners();
  }

  void clearSelectedUser() {
    _selectedUser = null;
    notifyListeners();
  }

  Future<void> viewTrailForUser(AppUser user) async {
    List<GeoPoint> trail;
    if (_socialSync.isCloudConfigured) {
      trail = await _socialSync.fetchCloudUserTrail(
        userId: user.id,
        dayKey: _todayKey(),
      );
    } else {
      final summaries = await _trackDatabase.getTrackSummaries(userId: user.id);
      if (summaries.isNotEmpty && summaries.first.id != null) {
        trail = await _trackDatabase.getTrackPoints(summaries.first.id!);
      } else {
        trail = user.trail;
      }
    }

    _viewingUserTrail = List.unmodifiable(trail);
    _viewingTrailOwnerName = user.displayName;
    if (trail.length >= 2) {
      _followUser = false;
      _cameraBoundsPoints = trail;
      _cameraBoundsVersion++;
    } else if (user.locationPoint != null) {
      moveCameraTo(user.locationPoint!, zoom: 16.0);
    }
    notifyListeners();
  }

  void clearViewingUserTrail() {
    _viewingUserTrail = const [];
    _viewingTrailOwnerName = null;
    notifyListeners();
  }

  Future<void> routeToUser(AppUser user) async {
    final pt = user.locationPoint;
    if (pt == null) return;
    _selectedUser = null;
    await setDestination(pt, label: 'Vị trí của ${user.displayName}');
  }

  // ===== Tự động lưu vết theo ngày ("đi tới đâu lưu vết tới đó") =====

  String _todayKey() => DateFormat('yyyy-MM-dd').format(DateTime.now());

  Future<void> _ensureTodayTrackLoaded() async {
    final user = _currentUser;
    if (user == null) return;
    final key = _todayKey();
    if (_todayTrackId != null && _todayDayKey == key) return;

    final label = 'Hành trình ${DateFormat('dd/MM/yyyy').format(DateTime.now())}';
    final daily = await _trackDatabase.getOrCreateDailyTrack(
      userId: user.id,
      dayKey: key,
      defaultName: label,
    );
    _todayTrackId = daily.id;
    _todayDayKey = key;
    _todayStartedAt = daily.startedAt;
    _todayDistanceMeters = daily.distanceMeters;
    _todayMaxSpeedKmh = daily.maxSpeedKmh;
    _liveTrackPoints
      ..clear()
      ..addAll(daily.points);
    _rebuildDisplayLiveTrack();
    notifyListeners();
  }

  void _rebuildDisplayLiveTrack() {
    const maxDisplayPoints = 320;
    final len = _liveTrackPoints.length;
    if (len <= maxDisplayPoints) {
      _displayLiveTrackPoints = List<GeoPoint>.unmodifiable(_liveTrackPoints);
      return;
    }
    final stride = (len / maxDisplayPoints).ceil();
    final sampled = <GeoPoint>[];
    for (var i = 0; i < len - 1; i += stride) {
      sampled.add(_liveTrackPoints[i]);
    }
    sampled.add(_liveTrackPoints.last);
    _displayLiveTrackPoints = List<GeoPoint>.unmodifiable(sampled);
  }

  Future<void> setAutoTrackEnabled(bool enabled) async {
    _autoTrackEnabled = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('auto_track_enabled', enabled);
    if (enabled && _currentUser != null) {
      await _ensureTodayTrackLoaded();
    }
    _syncForegroundStreamIfNeeded();
    notifyListeners();
  }

  Future<void> toggleShowMyTrail() async {
    _showMyTrail = !_showMyTrail;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('show_my_trail', _showMyTrail);
    notifyListeners();
  }

  // ===== Định vị GPS thời gian thực =====

  void _listenGpsServiceStatus() {
    _serviceStatusSub?.cancel();
    _serviceStatusSub = _locationService.serviceStatusStream().listen((
      enabled,
    ) {
      if (_currentUser == null || _trackingMode != TrackingMode.realGps) return;
      if (enabled) {
        _statusMessage = null;
        unawaited(refreshLocationAndStream(forceHardwareGps: true));
      } else {
        _stopLocationStream();
        _statusMessage = 'GPS đang tắt. Hãy bật Vị trí để cập nhật realtime.';
        notifyListeners();
      }
    }, onError: (_) {});
  }

  Future<void> onAppResumed() async {
    if (_currentUser == null) return;
    if (_socialSync.isCloudConfigured) {
      unawaited(_pollCloudUsers());
    }
    if (_trackingMode == TrackingMode.realGps) {
      final status = await _locationService.ensurePermission();
      _permissionStatus = status;
      if (status == LocationPermissionStatus.granted) {
        if (_locationSub == null || _statusMessage != null) {
          _statusMessage = null;
          _startLocationStream();
        }
        unawaited(
          _locationService.getCurrentLocation(
            timeout: const Duration(seconds: 6),
          ).then((fresh) {
            if (fresh != null && _trackingMode == TrackingMode.realGps) {
              _onNewLocation(fresh, moveCamera: _followUser);
            }
          }),
        );
      }
    }
  }

  void _stopLocationStream() {
    _gpsRetryTimer?.cancel();
    _gpsRetryTimer = null;
    _locationSub?.cancel();
    _locationSub = null;
    _foregroundStreamActive = false;
  }

  Future<void> refreshLocationAndStream({bool forceHardwareGps = false}) async {
    if (_trackingMode == TrackingMode.simulation && !forceHardwareGps) {
      await _captureInitialGpsForDemo();
      return;
    }

    _isLocating = true;
    _statusMessage = null;
    notifyListeners();

    _permissionStatus = await _locationService.ensurePermission();
    if (_permissionStatus == LocationPermissionStatus.granted) {
      // Bật luồng GPS realtime liên tục mỗi 1 giây ngay lập tức
      _startLocationStream();

      // Lấy ngay vị trí gần nhất (<50ms) nếu chưa có tọa độ để không chờ GPS lạnh
      if (_currentLocation == null) {
        final quickLoc = await _locationService.getLastKnownLocation();
        if (quickLoc != null &&
            _currentLocation == null &&
            _trackingMode == TrackingMode.realGps) {
          _onNewLocation(quickLoc, moveCamera: true, targetZoom: 16.0);
        }
      }

      // Lấy fix GPS chính xác cao ở nền để chốt ngay vị trí thực
      unawaited(
        _locationService.getCurrentLocation().then((fresh) {
          if (fresh != null && _trackingMode == TrackingMode.realGps) {
            _onNewLocation(
              fresh,
              moveCamera: _followUser || forceHardwareGps,
              targetZoom: _currentLocation == null ? 16.0 : null,
            );
          }
        }),
      );
    } else {
      _stopLocationStream();
      _statusMessage = switch (_permissionStatus) {
        LocationPermissionStatus.serviceDisabled =>
          'GPS đang tắt. Hãy bật Vị trí hoặc dùng Chế độ Chạy thử.',
        LocationPermissionStatus.denied =>
          'Chưa cấp quyền vị trí. Vui lòng cấp quyền để định vị.',
        LocationPermissionStatus.deniedForever =>
          'Quyền vị trí bị chặn. Mở Cài đặt ứng dụng để bật.',
        LocationPermissionStatus.granted => null,
      };
    }

    _isLocating = false;
    notifyListeners();
  }

  // Lấy đúng 1 lần GPS thật lúc bắt đầu chuyển sang chế độ Demo để làm điểm A ban đầu,
  // sau đó dừng luồng GPS realtime để không ghi đè vị trí mô phỏng.
  Future<void> _captureInitialGpsForDemo() async {
    final reqId = ++_demoCaptureRequestId;
    _stopLocationStream();
    _isLocating = true;
    _statusMessage = null;
    notifyListeners();

    _permissionStatus = await _locationService.ensurePermission();
    if (reqId != _demoCaptureRequestId ||
        _trackingMode != TrackingMode.simulation) {
      return;
    }

    GeoPoint? anchor;
    if (_permissionStatus == LocationPermissionStatus.granted) {
      // Hiện nhanh lastKnown nếu chưa có vị trí nào
      if (_currentLocation == null) {
        final quick = await _locationService.getLastKnownLocation();
        if (quick != null &&
            reqId == _demoCaptureRequestId &&
            _trackingMode == TrackingMode.simulation &&
            !_isSimMoving) {
          anchor = quick;
        }
      }
      final fresh = await _locationService.getCurrentLocation(
        timeout: const Duration(seconds: 6),
      );
      if (fresh != null) {
        anchor = fresh;
      }
    }

    if (reqId != _demoCaptureRequestId ||
        _trackingMode != TrackingMode.simulation) {
      return;
    }

    if (anchor != null && !_isSimMoving) {
      final pointA = GeoPoint(
        latitude: anchor.latitude,
        longitude: anchor.longitude,
        accuracy: anchor.accuracy,
        speedMs: 0,
        altitude: anchor.altitude,
        heading: anchor.heading,
        timestamp: DateTime.now(),
      );
      _originPoint = null;
      _originLabel = null;
      _followUser = true;
      _onNewLocation(
        pointA,
        moveCamera: true,
        targetZoom: 16.0,
        forceImmediateSync: true,
      );
    } else if (_currentLocation == null) {
      _currentLocation = defaultCenter;
      _cameraTarget = defaultCenter;
      _cameraTargetZoom = 15.5;
      _cameraMoveVersion++;
    }

    _isLocating = false;
    notifyListeners();
  }

  Future<void> recaptureInitialGpsForDemo() async {
    if (_trackingMode != TrackingMode.simulation) return;
    _stopSimMovement();
    await _captureInitialGpsForDemo();
  }

  void _syncForegroundStreamIfNeeded() {
    if (_trackingMode != TrackingMode.realGps ||
        _permissionStatus != LocationPermissionStatus.granted) {
      return;
    }
    final wantForeground = _autoTrackEnabled || _isNavigating;
    if (wantForeground != _foregroundStreamActive) {
      _startLocationStream();
    }
  }

  void _startLocationStream({bool allowForeground = true}) {
    if (_trackingMode != TrackingMode.realGps) return;
    _gpsRetryTimer?.cancel();
    _gpsRetryTimer = null;
    _locationSub?.cancel();

    final wantForeground =
        allowForeground && (_autoTrackEnabled || _isNavigating);
    _foregroundStreamActive = wantForeground;

    _locationSub = _locationService
        .positionStream(foregroundService: wantForeground)
        .listen(
          (point) {
            if (_trackingMode != TrackingMode.realGps) return;
            if (_statusMessage != null) {
              _statusMessage = null;
            }
            _onNewLocation(point, moveCamera: _followUser);
          },
          onError: (Object err) {
            if (_trackingMode != TrackingMode.realGps) return;
            if (wantForeground) {
              // Nếu máy chặn Foreground Service, tự chuyển ngay sang luồng GPS trực tiếp không cần notification
              _startLocationStream(allowForeground: false);
              return;
            }
            _statusMessage = 'Tín hiệu GPS bị gián đoạn, đang kết nối lại...';
            notifyListeners();
            _scheduleGpsReconnect();
          },
          onDone: () {
            if (_trackingMode == TrackingMode.realGps && _currentUser != null) {
              _locationSub = null;
              _scheduleGpsReconnect();
            }
          },
        );
  }

  void _scheduleGpsReconnect() {
    _gpsRetryTimer?.cancel();
    _gpsRetryTimer = Timer(const Duration(seconds: 3), () {
      if (_trackingMode == TrackingMode.realGps &&
          _currentUser != null &&
          _permissionStatus == LocationPermissionStatus.granted) {
        _startLocationStream(allowForeground: false);
      }
    });
  }

  void _onNewLocation(
    GeoPoint point, {
    bool moveCamera = false,
    double? targetZoom,
    bool forceImmediateSync = false,
  }) {
    final prevLocation = _currentLocation;
    var effectivePoint = point;

    // Ước tính tốc độ nếu cảm biến GPS của máy tạm trả speed = 0 khi đang di chuyển thật
    if (_trackingMode == TrackingMode.realGps &&
        effectivePoint.speedMs <= 0 &&
        prevLocation != null &&
        effectivePoint.accuracy <= 25) {
      final moved = _locationService.distanceBetween(
        prevLocation,
        effectivePoint,
      );
      final dtSec =
          effectivePoint.timestamp
              .difference(prevLocation.timestamp)
              .inMilliseconds /
          1000.0;
      if (moved >= 2.5 && dtSec >= 0.8 && dtSec <= 5.0) {
        final estSpeed = moved / dtSec;
        if (estSpeed.isFinite && estSpeed < 85) {
          effectivePoint = GeoPoint(
            latitude: effectivePoint.latitude,
            longitude: effectivePoint.longitude,
            accuracy: effectivePoint.accuracy,
            speedMs: estSpeed,
            altitude: effectivePoint.altitude,
            heading: effectivePoint.heading,
            timestamp: effectivePoint.timestamp,
          );
        }
      }
    }

    _currentLocation = effectivePoint;

    // Cập nhật hướng di chuyển (heading)
    if (effectivePoint.heading > 0 && effectivePoint.speedMs > 0.5) {
      _userHeading = effectivePoint.heading;
    } else if (prevLocation != null) {
      final moved = DijkstraSolver.distanceMeters(prevLocation, effectivePoint);
      if (moved >= 1.5) {
        _userHeading = DijkstraSolver.bearingDegrees(
          prevLocation,
          effectivePoint,
        );
      }
    }

    // Tự động lưu vết liên tục theo ngày ngay khi di chuyển
    if (_currentUser != null && _autoTrackEnabled) {
      _recordAutoTrailPoint(effectivePoint);
    }

    // Cập nhật vị trí + tốc độ của tài khoản hiện tại & đồng bộ thông minh lên server
    if (_currentUser != null) {
      _currentUser = _currentUser!.copyWith(
        latitude: effectivePoint.latitude,
        longitude: effectivePoint.longitude,
        speedKmh: effectivePoint.speedKmh,
        heading: _userHeading,
        updatedAt: effectivePoint.timestamp,
      );
      final now = DateTime.now();
      final elapsedMs = _lastCloudPushAt == null
          ? 999999
          : now.difference(_lastCloudPushAt!).inMilliseconds;
      final broadcastElapsedMs = _lastBroadcastAt == null
          ? 999999
          : now.difference(_lastBroadcastAt!).inMilliseconds;
      final movedSincePush = _lastPushedPoint == null
          ? 999.0
          : _locationService.distanceBetween(_lastPushedPoint!, effectivePoint);
      final speedDiff = (effectivePoint.speedKmh - _lastPushedSpeed).abs();
      final shouldPersist =
          forceImmediateSync ||
          _lastCloudPushAt == null ||
          (elapsedMs >= 2000 && (movedSincePush >= 3.0 || speedDiff >= 3.0)) ||
          elapsedMs >= 10000;

      if (shouldPersist) {
        _lastCloudPushAt = now;
        _lastBroadcastAt = now;
        _lastPushedPoint = effectivePoint;
        _lastPushedSpeed = effectivePoint.speedKmh;
        unawaited(_trackDatabase.upsertLocalUser(_currentUser!));
        if (_socialSync.isCloudConfigured) {
          unawaited(_socialSync.pushUserState(_currentUser!));
        }
      } else if (_socialSync.isRealtimeConnected &&
          broadcastElapsedMs >= 500 &&
          (movedSincePush >= 1.5 || speedDiff >= 2.0)) {
        // Phát mượt qua WebSocket Realtime mỗi 0.5s khi đang di chuyển mà không làm nặng DB
        _lastBroadcastAt = now;
        _socialSync.broadcastUserState(_currentUser!);
      }

      if (_lastPrefsLocSaveAt == null ||
          now.difference(_lastPrefsLocSaveAt!).inSeconds >= 10) {
        _lastPrefsLocSaveAt = now;
        unawaited(
          SharedPreferences.getInstance().then((p) {
            p.setDouble('last_lat', effectivePoint.latitude);
            p.setDouble('last_lng', effectivePoint.longitude);
          }),
        );
      }
    }

    if (_isNavigating || _isSimMoving) {
      _updateNavigationProgress(effectivePoint);
    }

    if (moveCamera) {
      _cameraTarget = effectivePoint;
      _cameraTargetZoom = targetZoom;
      _cameraMoveVersion++;
    }
    notifyListeners();
  }

  void _recordAutoTrailPoint(GeoPoint point) {
    final key = _todayKey();
    if (_todayTrackId == null || _todayDayKey != key) {
      unawaited(_ensureTodayTrackLoaded());
      return;
    }

    var shouldAppend = false;
    var delta = 0.0;
    var instantSpeed = point.speedKmh;

    if (_liveTrackPoints.isEmpty) {
      shouldAppend = true;
    } else {
      final prev = _liveTrackPoints.last;
      delta = _locationService.distanceBetween(prev, point);
      final minStep = _isSimMoving
          ? 8.0
          : math.max(2.0, _distanceFilterMeters.toDouble());
      if (delta >= minStep) {
        shouldAppend = true;
        if (instantSpeed <= 0) {
          final dtSec =
              point.timestamp.difference(prev.timestamp).inMilliseconds /
              1000.0;
          if (dtSec >= 0.5) {
            instantSpeed = (delta / dtSec) * 3.6;
          }
        }
      }
    }

    if (!shouldAppend) return;

    _todayDistanceMeters += delta;
    if (instantSpeed.isFinite && instantSpeed > _todayMaxSpeedKmh) {
      _todayMaxSpeedKmh = instantSpeed;
    }
    _liveTrackPoints.add(point);
    _rebuildDisplayLiveTrack();

    final started = _todayStartedAt ?? point.timestamp;
    final durSec = math.max(1, point.timestamp.difference(started).inSeconds);
    final avgRaw = (_todayDistanceMeters / durSec) * 3.6;
    final avgSpeed = avgRaw.isFinite ? avgRaw : 0.0;
    final maxSpeed = math.max(_todayMaxSpeedKmh, avgSpeed);
    _todayMaxSpeedKmh = maxSpeed;

    final trackId = _todayTrackId!;
    unawaited(
      _trackDatabase.appendTrackPoint(
        trackId: trackId,
        point: point,
        totalDistanceMeters: _todayDistanceMeters,
        durationSeconds: durSec,
        avgSpeedKmh: avgSpeed,
        maxSpeedKmh: maxSpeed,
        pointCount: _liveTrackPoints.length,
      ),
    );

    if (_socialSync.isCloudConfigured &&
        _currentUser != null &&
        !_currentUser!.isGhostMode) {
      final now = DateTime.now();
      final trailElapsedMs = _lastTrailPushAt == null
          ? 999999
          : now.difference(_lastTrailPushAt!).inMilliseconds;
      final trailMoved = _lastTrailPushedPoint == null
          ? 999.0
          : _locationService.distanceBetween(_lastTrailPushedPoint!, point);
      if (_lastTrailPushAt == null ||
          trailElapsedMs >= 2500 ||
          trailMoved >= 25.0) {
        _lastTrailPushAt = now;
        _lastTrailPushedPoint = point;
        unawaited(
          _socialSync.pushTrailPoint(
            userId: _currentUser!.id,
            dayKey: key,
            point: point,
          ),
        );
      }
    }

    _pointsSinceSummaryReload++;
    if (_pointsSinceSummaryReload >= 20) {
      _pointsSinceSummaryReload = 0;
      unawaited(loadSavedTracks());
    }
  }

  // ===== Camera & Settings =====

  void onUserMapDrag() {
    if (_followUser) {
      _followUser = false;
      notifyListeners();
    }
  }

  void centerOnUser({double? zoom}) {
    _followUser = true;
    if (_currentLocation != null) {
      _cameraTarget = _currentLocation!;
      _cameraTargetZoom = zoom;
      _cameraMoveVersion++;
      notifyListeners();
      if (_trackingMode == TrackingMode.realGps && _locationSub == null) {
        unawaited(refreshLocationAndStream(forceHardwareGps: true));
      }
    } else {
      refreshLocationAndStream();
    }
  }

  void moveCameraTo(GeoPoint point, {double? zoom}) {
    _followUser = false;
    _cameraTarget = point;
    _cameraTargetZoom = zoom;
    _cameraMoveVersion++;
    notifyListeners();
  }

  Future<void> setFollowUser(bool value) async {
    _followUser = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('follow_user', value);
    notifyListeners();
  }

  void setMapLayer(MapLayerType layer) {
    if (_mapLayer == layer) return;
    _mapLayer = layer;
    notifyListeners();
  }

  Future<void> setDarkMode(bool enabled) async {
    _darkModeEnabled = enabled;
    if (enabled && _mapLayer == MapLayerType.standard) {
      _mapLayer = MapLayerType.dark;
    } else if (!enabled && _mapLayer == MapLayerType.dark) {
      _mapLayer = MapLayerType.standard;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('dark_mode', enabled);
    notifyListeners();
  }

  Future<void> setSimulatedSpeedKmh(double speedKmh) async {
    _simulatedSpeedKmh = speedKmh.clamp(10.0, 300.0);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('sim_speed_kmh', _simulatedSpeedKmh);
    notifyListeners();
  }

  void setTravelMode(TravelMode mode) {
    if (_travelMode == mode) return;
    _travelMode = mode;
    notifyListeners();
    if (_destinationPoint != null) {
      computeRoutes();
    }
  }

  // ===== Cắm ghim (Pin) =====

  void selectMapPin(GeoPoint point, {String? title, String? subtitle}) {
    if (_isNavigating) return;
    _selectedUser = null;
    final fallbackTitle =
        title ??
        '${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}';
    _selectedPin = SelectedPin(
      point: point,
      title: fallbackTitle,
      subtitle: subtitle ?? 'Đang tìm địa chỉ...',
      isLoading: title == null,
    );
    notifyListeners();

    if (title == null) {
      unawaited(
        _routingService.reverseGeocodeDetail(point).then((detail) {
          if (_selectedPin?.point.latitude == point.latitude &&
              _selectedPin?.point.longitude == point.longitude) {
            _selectedPin = _selectedPin!.copyWith(
              title: detail?.title ?? fallbackTitle,
              subtitle: detail?.address ?? 'Vị trí đã ghim trên bản đồ',
              isLoading: false,
            );
            notifyListeners();
          }
        }),
      );
    }
  }

  void clearSelectedPin() {
    if (_selectedPin == null) return;
    _selectedPin = null;
    notifyListeners();
  }

  Future<void> routeToSelectedPin() async {
    final pin = _selectedPin;
    if (pin == null) return;
    final label = pin.title;
    _selectedPin = null;
    await setDestination(pin.point, label: label);
  }

  // ===== Tìm kiếm & Chỉ đường A -> B =====

  Future<List<PlaceSuggestion>> searchPlaces(
    String query, {
    bool bounded = false,
  }) {
    return _routingService.searchPlaces(
      query,
      near: _currentLocation ?? defaultCenter,
      bounded: bounded,
    );
  }

  Future<void> setOrigin(
    GeoPoint? origin, {
    String? label,
    bool recompute = true,
  }) async {
    _originPoint = origin;
    _originLabel = origin == null ? null : (label ?? 'Điểm xuất phát');
    notifyListeners();
    if (recompute && _destinationPoint != null) {
      await computeRoutes();
    }
  }

  Future<void> setDestination(
    GeoPoint dest, {
    String? label,
    bool autoRoute = true,
  }) async {
    _stopSimMovement();
    _selectedPin = null;
    _selectedUser = null;
    _hasArrived = false;
    _destinationPoint = dest;
    _destinationLabel = label;
    _routeError = null;
    notifyListeners();
    if (autoRoute) {
      await computeRoutes();
    }
  }

  Future<void> swapOriginAndDestination() async {
    final dest = _destinationPoint;
    if (dest == null) return;

    _stopSimMovement();
    final prevOrigin = _originPoint ?? _currentLocation ?? defaultCenter;
    final prevOriginLabel = _originLabel ?? 'Vị trí của bạn';
    final prevDestLabel = _destinationLabel ?? 'Điểm đích';

    _originPoint = dest;
    _originLabel = prevDestLabel;
    _destinationPoint = prevOrigin;
    _destinationLabel = prevOriginLabel;
    notifyListeners();

    await computeRoutes();
  }

  void addWaypoint(GeoPoint point) {
    _waypoints = List.unmodifiable([..._waypoints, point]);
    notifyListeners();
    if (_destinationPoint != null) {
      computeRoutes();
    }
  }

  void removeWaypointAt(int index) {
    if (index < 0 || index >= _waypoints.length) return;
    final next = List<GeoPoint>.from(_waypoints)..removeAt(index);
    _waypoints = List.unmodifiable(next);
    notifyListeners();
    if (_destinationPoint != null) {
      computeRoutes();
    }
  }

  void selectRoute(int index) {
    if (index < 0 || index >= _routes.length || index == _selectedRouteIndex) {
      return;
    }
    _selectedRouteIndex = index;
    _hasArrived = false;
    _resetNavigationMetricsFromRoute();
    if (isSimulating && _isSimMoving) {
      _startSimAlongActiveRoute();
    }
    notifyListeners();
  }

  void clearRoute() {
    _stopSimMovement();
    if (_isNavigating) {
      stopNavigation();
    }
    _routeRequestId++;
    _originPoint = null;
    _originLabel = null;
    _destinationPoint = null;
    _destinationLabel = null;
    _waypoints = const [];
    _routes = const [];
    _selectedRouteIndex = 0;
    _routeError = null;
    _isRouting = false;
    _hasArrived = false;
    notifyListeners();
  }

  Future<void> computeRoutes({bool isReroute = false}) async {
    final dest = _destinationPoint;
    if (dest == null) return;

    final requestId = ++_routeRequestId;
    final start = isReroute
        ? (_currentLocation ?? defaultCenter)
        : (_originPoint ?? _currentLocation ?? defaultCenter);
    _isRouting = true;
    _routeError = null;
    _hasArrived = false;
    if (isReroute) {
      _navigationNotice = 'Đang tính lại tuyến đường mới...';
    }
    notifyListeners();

    try {
      final results = await _routingService.findRoutes(
        origin: start,
        destination: dest,
        waypoints: List<GeoPoint>.from(_waypoints),
        mode: _travelMode,
      );
      if (requestId != _routeRequestId) return;

      _routes = List.unmodifiable(results);
      _selectedRouteIndex = 0;
      _navigationNotice = null;
      _resetNavigationMetricsFromRoute();

      if (!isReroute && results.isNotEmpty && results.first.points.length >= 2) {
        _followUser = false;
        _cameraBoundsPoints = results.first.points;
        _cameraBoundsVersion++;
      }

      if (isSimulating && results.isNotEmpty && results.first.points.length >= 2) {
        _followUser = true;
        _startSimAlongActiveRoute();
      }
    } catch (e) {
      if (requestId != _routeRequestId) return;
      _routeError = e.toString().replaceFirst('Exception: ', '');
      _navigationNotice = null;
    } finally {
      if (requestId == _routeRequestId) {
        _isRouting = false;
        notifyListeners();
      }
    }
  }

  // ===== Dẫn đường trực tiếp =====

  void startNavigation() {
    if (activeRoute == null) return;
    _selectedPin = null;
    _selectedUser = null;
    _isNavigating = true;
    _hasArrived = false;
    _navigationNotice = null;
    _followUser = true;
    _originPoint = null;
    _originLabel = null;
    _resetNavigationMetricsFromRoute();
    _syncForegroundStreamIfNeeded();

    if (_currentLocation != null) {
      _cameraTarget = _currentLocation!;
      _cameraTargetZoom = 17.0;
      _cameraMoveVersion++;
    }

    if (isSimulating && !_isSimMoving) {
      _startSimAlongActiveRoute();
    }
    notifyListeners();
  }

  void stopNavigation() {
    _stopSimMovement();
    if (!_isNavigating) return;
    _isNavigating = false;
    _hasArrived = false;
    _navigationNotice = null;
    _cameraTargetZoom = null;
    _syncForegroundStreamIfNeeded();
    notifyListeners();
  }

  void completeTripAfterArrival() {
    _stopSimMovement();
    _isNavigating = false;
    _hasArrived = false;
    _navigationNotice = null;
    _originPoint = null;
    _originLabel = null;
    _destinationPoint = null;
    _destinationLabel = null;
    _waypoints = const [];
    _routes = const [];
    _selectedRouteIndex = 0;
    _syncForegroundStreamIfNeeded();
    unawaited(loadSavedTracks());
    notifyListeners();
  }

  void _resetNavigationMetricsFromRoute() {
    final route = activeRoute;
    if (route == null) {
      _routeSuffixDistances = const [];
      return;
    }
    final pts = route.points;
    if (pts.length >= 2) {
      final suffix = List<double>.filled(pts.length, 0.0);
      for (var i = pts.length - 2; i >= 0; i--) {
        suffix[i] =
            suffix[i + 1] + DijkstraSolver.distanceMeters(pts[i], pts[i + 1]);
      }
      _routeSuffixDistances = suffix;
    } else {
      _routeSuffixDistances = const [];
    }
    _currentStepIndex = route.steps.length > 1 ? 1 : 0;
    _remainingDistanceMeters = route.distanceMeters;
    _remainingDurationSeconds = route.durationSeconds;
    _distanceToNextTurnMeters = route.steps.isNotEmpty
        ? route.steps.first.distanceMeters
        : route.distanceMeters;
  }

  void _triggerArrival(GeoPoint arrivalPoint) {
    if (_hasArrived) return;
    _stopSimMovement();
    _hasArrived = true;
    _arrivedDestinationName = _destinationLabel ?? 'Điểm đích';
    _arrivedTotalDistanceMeters = activeRoute?.distanceMeters ?? 0;
    _remainingDistanceMeters = 0;
    _remainingDurationSeconds = 0;
    _distanceToNextTurnMeters = 0;
    final steps = activeRoute?.steps;
    if (steps != null && steps.isNotEmpty) {
      _currentStepIndex = steps.length - 1;
    }
    _navigationNotice = 'Bạn đã đến $_arrivedDestinationName!';
    _currentLocation = GeoPoint(
      latitude: arrivalPoint.latitude,
      longitude: arrivalPoint.longitude,
      accuracy: arrivalPoint.accuracy,
      speedMs: 0,
      altitude: arrivalPoint.altitude,
      heading: _userHeading,
      timestamp: DateTime.now(),
    );
    _arrivalEventVersion++;
  }

  void _updateNavigationProgress(GeoPoint userPos) {
    final route = activeRoute;
    if (route == null || route.points.length < 2 || _hasArrived) return;

    final dest = _destinationPoint ?? route.points.last;
    final distToDest = DijkstraSolver.distanceMeters(userPos, dest);
    if (distToDest <= 20) {
      _triggerArrival(dest);
      return;
    }

    var bestIdx = 0;
    var bestDist = 0.0;
    if (_isSimMoving && _simSegIndex < route.points.length) {
      bestIdx = _simSegIndex;
    } else {
      var bestSq = double.infinity;
      for (var i = 0; i < route.points.length; i++) {
        final dLat = userPos.latitude - route.points[i].latitude;
        final dLng = userPos.longitude - route.points[i].longitude;
        final sq = dLat * dLat + dLng * dLng;
        if (sq < bestSq) {
          bestSq = sq;
          bestIdx = i;
        }
      }
      bestDist = DijkstraSolver.distanceMeters(userPos, route.points[bestIdx]);
    }

    if (bestDist > 45 && !_isSimMoving && !_isRouting) {
      final now = DateTime.now();
      if (_lastRerouteAt == null ||
          now.difference(_lastRerouteAt!).inSeconds >= 8) {
        _lastRerouteAt = now;
        unawaited(computeRoutes(isReroute: true));
        return;
      }
    }

    double remDist;
    if (_routeSuffixDistances.length == route.points.length) {
      if (_isSimMoving && bestIdx + 1 < route.points.length) {
        remDist =
            _routeSuffixDistances[bestIdx + 1] +
            DijkstraSolver.distanceMeters(userPos, route.points[bestIdx + 1]);
      } else {
        remDist = _routeSuffixDistances[bestIdx];
      }
    } else {
      remDist = 0;
      for (var i = bestIdx + 1; i < route.points.length; i++) {
        remDist += DijkstraSolver.distanceMeters(
          route.points[i - 1],
          route.points[i],
        );
      }
    }
    _remainingDistanceMeters = remDist;
    if (_isSimMoving) {
      final simSpeedMs = math.max(1.0, _simulatedSpeedKmh / 3.6);
      _remainingDurationSeconds = remDist / simSpeedMs;
    } else {
      final ratio = route.distanceMeters > 0
          ? (remDist / route.distanceMeters).clamp(0.0, 1.0)
          : 0.0;
      _remainingDurationSeconds = route.durationSeconds * ratio;
    }

    final steps = route.steps;
    if (steps.isNotEmpty) {
      while (_currentStepIndex < steps.length - 1) {
        final loc = steps[_currentStepIndex].maneuverLocation;
        if (loc == null) break;
        final dStep = DijkstraSolver.distanceMeters(userPos, loc);
        if (dStep < 22) {
          _currentStepIndex++;
        } else {
          break;
        }
      }
      final activeLoc = steps[_currentStepIndex].maneuverLocation;
      _distanceToNextTurnMeters = activeLoc != null
          ? DijkstraSolver.distanceMeters(userPos, activeLoc)
          : remDist;
    }
  }

  // ===== Quản lý lịch sử vết & địa điểm đã lưu =====

  Future<void> loadSavedTracks() async {
    _savedTracks = List.unmodifiable(
      await _trackDatabase.getTrackSummaries(userId: _currentUser?.id),
    );
    notifyListeners();
  }

  Future<RecordedTrack> loadFullTrack(RecordedTrack summary) async {
    if (summary.points.isNotEmpty || summary.id == null) return summary;
    final pts = await _trackDatabase.getTrackPoints(summary.id!);
    return summary.copyWith(points: pts);
  }

  Future<void> replayTrack(RecordedTrack track) async {
    final full = await loadFullTrack(track);
    _replayingTrack = full;
    if (full.points.length >= 2) {
      _followUser = false;
      _cameraBoundsPoints = full.points;
      _cameraBoundsVersion++;
    } else if (full.points.isNotEmpty) {
      _cameraTarget = full.points.first;
      _cameraTargetZoom = 16.0;
      _cameraMoveVersion++;
    }
    notifyListeners();
  }

  void clearReplayTrack() {
    _replayingTrack = null;
    notifyListeners();
  }

  Future<void> renameTrack(int trackId, String name) async {
    await _trackDatabase.renameTrack(trackId, name);
    if (_replayingTrack?.id == trackId) {
      _replayingTrack = _replayingTrack!.copyWith(name: name);
    }
    await loadSavedTracks();
  }

  Future<void> deleteTrack(int trackId) async {
    if (_replayingTrack?.id == trackId) {
      _replayingTrack = null;
    }
    if (_todayTrackId == trackId) {
      _todayTrackId = null;
      _liveTrackPoints.clear();
      _displayLiveTrackPoints = const [];
      _todayDistanceMeters = 0;
      _todayMaxSpeedKmh = 0;
    }
    await _trackDatabase.deleteTrack(trackId);
    await loadSavedTracks();
  }

  Future<void> loadSavedPlaces() async {
    _savedPlaces = List.unmodifiable(await _trackDatabase.getSavedPlaces());
    notifyListeners();
  }

  Future<void> savePlace({
    required String name,
    required String address,
    required SavedPlaceCategory category,
    required GeoPoint point,
  }) async {
    await _trackDatabase.savePlace(
      SavedPlace(
        name: name.trim().isEmpty ? category.label : name.trim(),
        address: address,
        category: category,
        latitude: point.latitude,
        longitude: point.longitude,
        createdAt: DateTime.now(),
      ),
    );
    await loadSavedPlaces();
  }

  Future<void> deleteSavedPlace(int placeId) async {
    await _trackDatabase.deleteSavedPlace(placeId);
    await loadSavedPlaces();
  }

  Future<void> loadSearchHistory() async {
    _searchHistory = List.unmodifiable(await _trackDatabase.getSearchHistory());
    notifyListeners();
  }

  Future<void> recordSearchSelection({
    required String title,
    required String address,
    required GeoPoint point,
  }) async {
    await _trackDatabase.addSearchHistory(
      SearchHistoryItem(
        title: title,
        address: address,
        latitude: point.latitude,
        longitude: point.longitude,
        searchedAt: DateTime.now(),
      ),
    );
    await loadSearchHistory();
  }

  Future<void> clearSearchHistory() async {
    await _trackDatabase.clearSearchHistory();
    await loadSearchHistory();
  }

  // ===== 2 chế độ: Thực tế (GPS) / Chạy thử (Mô phỏng dọc tuyến A -> B) =====

  Future<void> setTrackingMode(TrackingMode mode) async {
    if (_trackingMode == mode) return;
    _trackingMode = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('tracking_mode', mode.name);

    if (mode == TrackingMode.realGps) {
      _demoCaptureRequestId++;
      _stopSimMovement();
      notifyListeners();
      await refreshLocationAndStream(forceHardwareGps: true);
      return;
    }

    // Chuyển sang chế độ Demo: dừng luồng GPS liên tục, chụp đúng 1 lần GPS hiện tại làm điểm A ban đầu
    _stopSimMovement();
    await _captureInitialGpsForDemo();

    if (_trackingMode != TrackingMode.simulation) return;
    if (_destinationPoint != null && !_hasArrived) {
      await computeRoutes();
    }
    notifyListeners();
  }

  void _stopSimMovement() {
    _isSimMoving = false;
    _simTimer?.cancel();
    _simTimer = null;
  }

  void _startSimAlongActiveRoute() {
    final routePts = activeRoute?.points;
    if (_destinationPoint == null ||
        routePts == null ||
        routePts.length < 2) {
      _stopSimMovement();
      return;
    }

    _simTimer?.cancel();
    _isSimMoving = true;
    _hasArrived = false;
    _simSegIndex = 0;
    _simSegProgressMeters = 0;

    final startPt = routePts.first;
    final initialHeading = DijkstraSolver.bearingDegrees(
      routePts[0],
      routePts[1],
    );
    _onNewLocation(
      GeoPoint(
        latitude: startPt.latitude,
        longitude: startPt.longitude,
        accuracy: 4.0,
        speedMs: _simulatedSpeedKmh / 3.6,
        altitude: 10,
        heading: initialHeading,
        timestamp: DateTime.now(),
      ),
      moveCamera: _followUser,
    );

    const tickMs = 200;
    const tickSec = tickMs / 1000.0;

    _simTimer = Timer.periodic(const Duration(milliseconds: tickMs), (_) {
      final pts = activeRoute?.points;
      if (!isSimulating ||
          !_isSimMoving ||
          pts == null ||
          pts.length < 2 ||
          _destinationPoint == null) {
        _stopSimMovement();
        notifyListeners();
        return;
      }

      final speedMs = _simulatedSpeedKmh / 3.6;
      var remainingStep = speedMs * tickSec;
      var arrived = false;

      while (remainingStep > 0 && _simSegIndex < pts.length - 1) {
        final a = pts[_simSegIndex];
        final b = pts[_simSegIndex + 1];
        final segLen = DijkstraSolver.distanceMeters(a, b);
        if (segLen <= 0.01) {
          _simSegIndex++;
          _simSegProgressMeters = 0;
          continue;
        }
        final leftOnSeg = segLen - _simSegProgressMeters;
        if (remainingStep < leftOnSeg) {
          _simSegProgressMeters += remainingStep;
          remainingStep = 0;
        } else {
          remainingStep -= leftOnSeg;
          _simSegIndex++;
          _simSegProgressMeters = 0;
          if (_simSegIndex >= pts.length - 1) {
            arrived = true;
            break;
          }
        }
      }

      if (arrived || _simSegIndex >= pts.length - 1) {
        final endPt = _destinationPoint ?? pts.last;
        final arrivedGeo = GeoPoint(
          latitude: endPt.latitude,
          longitude: endPt.longitude,
          accuracy: 4.0,
          speedMs: 0,
          altitude: 10,
          heading: _userHeading,
          timestamp: DateTime.now(),
        );
        _onNewLocation(arrivedGeo, moveCamera: _followUser);
        if (!_hasArrived) {
          _triggerArrival(arrivedGeo);
          notifyListeners();
        }
        return;
      }

      final segStart = pts[_simSegIndex];
      final segEnd = pts[_simSegIndex + 1];
      final segLen = DijkstraSolver.distanceMeters(segStart, segEnd);
      final t = segLen > 0
          ? (_simSegProgressMeters / segLen).clamp(0.0, 1.0)
          : 0.0;
      final lat = segStart.latitude + (segEnd.latitude - segStart.latitude) * t;
      final lng =
          segStart.longitude + (segEnd.longitude - segStart.longitude) * t;
      final heading = DijkstraSolver.bearingDegrees(segStart, segEnd);

      _onNewLocation(
        GeoPoint(
          latitude: lat,
          longitude: lng,
          accuracy: 4.0,
          speedMs: speedMs,
          altitude: 10,
          heading: heading,
          timestamp: DateTime.now(),
        ),
        moveCamera: _followUser,
      );
    });
  }

  Future<void> updateDistanceFilter(int distanceFilterMeters) async {
    final prefs = await SharedPreferences.getInstance();
    _distanceFilterMeters = distanceFilterMeters;
    await prefs.setInt('distance_filter', distanceFilterMeters);
    notifyListeners();
  }

  Future<void> openSystemLocationSettings() =>
      _locationService.openLocationSettings();

  Future<void> openAppPermissionSettings() =>
      _locationService.openAppSettings();

  @override
  void dispose() {
    _stopLocationStream();
    _serviceStatusSub?.cancel();
    _simTimer?.cancel();
    _socialTimer?.cancel();
    _socialSync.unsubscribeLiveUsers();
    super.dispose();
  }
}
