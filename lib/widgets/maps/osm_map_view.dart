import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../models/geo_point.dart';
import '../../providers/app_state.dart';
import '../../services/cached_tile_provider.dart';

class OsmMapActions {
  VoidCallback? _zoomIn;
  VoidCallback? _zoomOut;
  VoidCallback? _resetNorth;

  void zoomIn() => _zoomIn?.call();
  void zoomOut() => _zoomOut?.call();
  void resetNorth() => _resetNorth?.call();
}

class OsmMapView extends StatefulWidget {
  const OsmMapView({super.key, this.actions, this.rotationNotifier});

  final OsmMapActions? actions;
  final ValueNotifier<double>? rotationNotifier;

  @override
  State<OsmMapView> createState() => _OsmMapViewState();
}

class _OsmMapViewState extends State<OsmMapView> {
  final MapController _mapController = MapController();
  final LayerHitNotifier<int> _routeHitNotifier = ValueNotifier(null);

  AppState? _attachedState;
  ll.LatLng? _initialCenter;
  bool _mapReady = false;
  bool _cameraSyncScheduled = false;
  int _lastCameraVersion = -1;
  int _lastBoundsVersion = -1;
  bool _wasNavigating = false;

  @override
  void initState() {
    super.initState();
    _bindActions(widget.actions);
    _routeHitNotifier.addListener(_onPolylineHit);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = context.read<AppState>();
    _initialCenter ??= state.effectiveCenter.toLatLng2();
    if (!identical(_attachedState, state)) {
      _attachedState?.removeListener(_onAppStateChanged);
      _attachedState = state;
      state.addListener(_onAppStateChanged);
    }
  }

  @override
  void didUpdateWidget(covariant OsmMapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.actions, widget.actions)) {
      _unbindActions(oldWidget.actions);
      _bindActions(widget.actions);
    }
  }

  void _bindActions(OsmMapActions? actions) {
    if (actions == null) return;
    actions._zoomIn = _zoomIn;
    actions._zoomOut = _zoomOut;
    actions._resetNorth = _resetNorth;
  }

  void _unbindActions(OsmMapActions? actions) {
    if (actions == null) return;
    if (actions._zoomIn == _zoomIn) actions._zoomIn = null;
    if (actions._zoomOut == _zoomOut) actions._zoomOut = null;
    if (actions._resetNorth == _resetNorth) actions._resetNorth = null;
  }

  void _zoomIn() {
    if (!_mapReady || !mounted) return;
    final nextZoom = (_mapController.camera.zoom + 1.0).clamp(3.0, 19.0);
    _mapController.move(_mapController.camera.center, nextZoom);
  }

  void _zoomOut() {
    if (!_mapReady || !mounted) return;
    final nextZoom = (_mapController.camera.zoom - 1.0).clamp(3.0, 19.0);
    _mapController.move(_mapController.camera.center, nextZoom);
  }

  void _resetNorth() {
    if (!_mapReady || !mounted) return;
    _mapController.rotate(0);
    widget.rotationNotifier?.value = 0;
  }

  @override
  void dispose() {
    _unbindActions(widget.actions);
    _attachedState?.removeListener(_onAppStateChanged);
    _routeHitNotifier.removeListener(_onPolylineHit);
    _routeHitNotifier.dispose();
    super.dispose();
  }

  void _onPolylineHit() {
    final hit = _routeHitNotifier.value;
    if (hit == null || hit.hitValues.isEmpty) return;
    final routeIndex = hit.hitValues.first;
    if (mounted) {
      (_attachedState ?? context.read<AppState>()).selectRoute(routeIndex);
    }
  }

  void _onAppStateChanged() {
    final state = _attachedState;
    if (!_mapReady || !mounted || state == null || _cameraSyncScheduled) return;

    if (_lastCameraVersion != state.cameraMoveVersion ||
        _lastBoundsVersion != state.cameraBoundsVersion ||
        _wasNavigating != state.isNavigating) {
      _cameraSyncScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _cameraSyncScheduled = false;
        if (mounted && _attachedState != null) {
          _applyPendingCamera(_attachedState!);
        }
      });
    }
  }

  void _applyPendingCamera(AppState state) {
    if (!_mapReady || !mounted) return;

    if (_wasNavigating && !state.isNavigating) {
      _mapController.rotate(0);
      widget.rotationNotifier?.value = 0;
    }
    _wasNavigating = state.isNavigating;

    if (_lastBoundsVersion != state.cameraBoundsVersion &&
        state.cameraBoundsPoints.length >= 2) {
      _lastBoundsVersion = state.cameraBoundsVersion;
      final pts = state.cameraBoundsPoints.map((p) => p.toLatLng2()).toList();
      final bounds = LatLngBounds.fromPoints(pts);
      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: bounds,
          padding: const EdgeInsets.fromLTRB(48, 170, 48, 260),
          maxZoom: 17,
        ),
      );
      return;
    }

    if (_lastCameraVersion != state.cameraMoveVersion) {
      _lastCameraVersion = state.cameraMoveVersion;
      final currentZoom = _mapController.camera.zoom;
      final targetZoom = (state.cameraTargetZoom ?? currentZoom).clamp(
        3.0,
        19.0,
      );
      _mapController.move(state.cameraTarget.toLatLng2(), targetZoom);

      if (state.isNavigating && state.followUser) {
        final targetRot = (-state.userHeading) % 360;
        _mapController.rotate(targetRot);
        widget.rotationNotifier?.value = targetRot;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        initialCenter:
            _initialCenter ?? AppState.defaultCenter.toLatLng2(),
        initialZoom: 15.5,
        minZoom: 3,
        maxZoom: 19,
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all,
        ),
        onMapReady: () {
          _mapReady = true;
          if (_attachedState != null) {
            _applyPendingCamera(_attachedState!);
          }
        },
        onPositionChanged: (camera, hasGesture) {
          final state = _attachedState;
          if (hasGesture &&
              state != null &&
              state.followUser &&
              state.currentLocation != null) {
            // Ngưỡng độ lệch bình phương (~38m), tránh tính lượng giác ở 60 FPS
            final loc = state.currentLocation!;
            final dLat = camera.center.latitude - loc.latitude;
            final dLng = camera.center.longitude - loc.longitude;
            if (dLat * dLat + dLng * dLng > 1.2e-7) {
              state.onUserMapDrag();
            }
          }
          final rot = widget.rotationNotifier;
          if (rot != null && (camera.rotation - rot.value).abs() > 1.0) {
            rot.value = camera.rotation;
          }
        },
        onTap: (_, latLng) {
          final state = _attachedState ?? context.read<AppState>();
          if (state.isNavigating) return;
          state.selectMapPin(
            GeoPoint(
              latitude: latLng.latitude,
              longitude: latLng.longitude,
              timestamp: DateTime.now(),
            ),
          );
        },
        onLongPress: (_, latLng) {
          final state = _attachedState ?? context.read<AppState>();
          if (state.isNavigating) return;
          if (state.destinationPoint != null) {
            state.addWaypoint(
              GeoPoint(
                latitude: latLng.latitude,
                longitude: latLng.longitude,
                timestamp: DateTime.now(),
              ),
            );
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Đã thêm điểm dừng trung gian vào tuyến.'),
                duration: Duration(seconds: 2),
              ),
            );
          } else {
            state.selectMapPin(
              GeoPoint(
                latitude: latLng.latitude,
                longitude: latLng.longitude,
                timestamp: DateTime.now(),
              ),
            );
          }
        },
      ),
      children: [
        const _MapTileLayer(),
        const _AccuracyCircleLayer(),
        _RoutePolylinesLayer(hitNotifier: _routeHitNotifier),
        const _TrailPolylinesLayer(),
        const _StaticMarkersLayer(),
        const _FriendsMarkerLayer(),
        const _MyLocationMarkerLayer(),
      ],
    );
  }
}

class _MapTileLayer extends StatelessWidget {
  const _MapTileLayer();

  static String _tileUrlFor(MapLayerType layer) => switch (layer) {
    MapLayerType.standard ||
    MapLayerType.dark => 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    MapLayerType.satellite =>
      'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
    MapLayerType.terrain =>
      'https://server.arcgisonline.com/ArcGIS/rest/services/World_Topo_Map/MapServer/tile/{z}/{y}/{x}',
  };

  static String _cacheKeyFor(MapLayerType layer) => switch (layer) {
    MapLayerType.standard || MapLayerType.dark => 'osm',
    MapLayerType.satellite => 'satellite',
    MapLayerType.terrain => 'terrain',
  };

  static int _maxNativeZoomFor(MapLayerType layer) => switch (layer) {
    MapLayerType.standard || MapLayerType.dark => 19,
    MapLayerType.satellite || MapLayerType.terrain => 18,
  };

  static const ColorFilter _darkTileFilter = ColorFilter.matrix(<double>[
    0.517, -1.287, -0.130, 0, 248,
    -0.383, -0.387, -0.130, 0, 250,
    -0.383, -1.287, 0.770, 0, 255,
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    final mapLayer = context.select<AppState, MapLayerType>((s) => s.mapLayer);
    final cacheKey = _cacheKeyFor(mapLayer);

    final tileLayer = TileLayer(
      key: ValueKey(cacheKey),
      urlTemplate: _tileUrlFor(mapLayer),
      userAgentPackageName: 'com.smartroute.smart_route_tracker',
      tileProvider: DiskCachedTileProvider(cacheKey: cacheKey),
      maxNativeZoom: _maxNativeZoomFor(mapLayer),
      maxZoom: 19,
      keepBuffer: 4,
      panBuffer: 1,
      tileDisplay: const TileDisplay.fadeIn(
        duration: Duration(milliseconds: 120),
      ),
      evictErrorTileStrategy: EvictErrorTileStrategy.dispose,
    );

    // Áp dụng 1 lớp ColorFiltered duy nhất cho toàn bộ TileLayer thay vì mỗi tile một lần
    if (mapLayer == MapLayerType.dark) {
      return ColorFiltered(colorFilter: _darkTileFilter, child: tileLayer);
    }
    return tileLayer;
  }
}

class _AccuracyCircleLayer extends StatelessWidget {
  const _AccuracyCircleLayer();

  @override
  Widget build(BuildContext context) {
    final (userLoc, avatarColor) = context
        .select<AppState, (GeoPoint?, int?)>(
          (s) => (s.currentLocation, s.currentUser?.avatarColor),
        );
    if (userLoc == null || userLoc.accuracy <= 0) {
      return const SizedBox.shrink();
    }
    final baseColor = Color(avatarColor ?? 0xFF1A73E8);
    return CircleLayer(
      circles: [
        CircleMarker(
          point: userLoc.toLatLng2(),
          radius: userLoc.accuracy.clamp(10, 120),
          useRadiusInMeter: true,
          color: baseColor.withValues(alpha: 0.14),
          borderColor: baseColor.withValues(alpha: 0.4),
          borderStrokeWidth: 1.5,
        ),
      ],
    );
  }
}

class _RoutePolylinesLayer extends StatelessWidget {
  const _RoutePolylinesLayer({required this.hitNotifier});

  final LayerHitNotifier<int> hitNotifier;

  @override
  Widget build(BuildContext context) {
    final (routes, selectedIndex) = context
        .select<AppState, (List<RouteResult>, int)>(
          (s) => (s.routes, s.selectedRouteIndex),
        );
    if (routes.isEmpty) return const SizedBox.shrink();

    final routePolylines = <Polyline<int>>[];
    for (var i = 0; i < routes.length; i++) {
      if (i == selectedIndex) continue;
      final pts = routes[i].points.map((p) => p.toLatLng2()).toList();
      if (pts.length >= 2) {
        routePolylines.add(
          Polyline<int>(
            points: pts,
            color: const Color(0xFF90A4AE).withValues(alpha: 0.85),
            borderColor: const Color(0xFF607D8B),
            borderStrokeWidth: 1.5,
            strokeWidth: 5,
            hitValue: i,
          ),
        );
      }
    }

    final activeIdx = selectedIndex.clamp(0, routes.length - 1);
    final active = routes[activeIdx];
    if (active.points.length >= 2) {
      routePolylines.add(
        Polyline<int>(
          points: active.points.map((p) => p.toLatLng2()).toList(),
          color: const Color(0xFF1A73E8),
          borderColor: const Color(0xFF1557B0),
          borderStrokeWidth: 2,
          strokeWidth: 6.5,
          hitValue: activeIdx,
        ),
      );
    }

    if (routePolylines.isEmpty) return const SizedBox.shrink();
    return PolylineLayer<int>(
      hitNotifier: hitNotifier,
      polylines: routePolylines,
    );
  }
}

class _TrailPolylinesLayer extends StatelessWidget {
  const _TrailPolylinesLayer();

  @override
  Widget build(BuildContext context) {
    final (showMyTrail, displayLive, replayingTrack, friendTrail) = context
        .select<
          AppState,
          (bool, List<GeoPoint>, RecordedTrack?, List<GeoPoint>)
        >(
          (s) => (
            s.showMyTrail,
            s.displayLiveTrackPoints,
            s.replayingTrack,
            s.viewingUserTrail,
          ),
        );

    final livePoints = showMyTrail
        ? displayLive.map((p) => p.toLatLng2()).toList()
        : const <ll.LatLng>[];
    final replayPoints =
        replayingTrack?.points.map((p) => p.toLatLng2()).toList() ??
        const <ll.LatLng>[];
    final friendPoints = friendTrail.map((p) => p.toLatLng2()).toList();

    if (livePoints.length < 2 &&
        replayPoints.length < 2 &&
        friendPoints.length < 2) {
      return const SizedBox.shrink();
    }

    return PolylineLayer(
      polylines: [
        if (friendPoints.length >= 2)
          Polyline(
            points: friendPoints,
            color: const Color(0xFFE91E63),
            borderColor: Colors.white,
            borderStrokeWidth: 1.5,
            strokeWidth: 4.5,
          ),
        if (replayPoints.length >= 2)
          Polyline(
            points: replayPoints,
            color: Colors.deepOrange,
            strokeWidth: 5,
          ),
        if (livePoints.length >= 2)
          Polyline(
            points: livePoints,
            color: const Color(0xFF00C853),
            borderColor: Colors.white,
            borderStrokeWidth: 1.5,
            strokeWidth: 4.5,
          ),
      ],
    );
  }
}

class _StaticMarkersLayer extends StatelessWidget {
  const _StaticMarkersLayer();

  @override
  Widget build(BuildContext context) {
    final (
      savedPlaces,
      customOrigin,
      selectedPin,
      destPoint,
      waypoints,
      replayingTrack,
    ) = context.select<
      AppState,
      (
        List<SavedPlace>,
        GeoPoint?,
        SelectedPin?,
        GeoPoint?,
        List<GeoPoint>,
        RecordedTrack?,
      )
    >(
      (s) => (
        s.savedPlaces,
        s.customOriginPoint,
        s.selectedPin,
        s.destinationPoint,
        s.waypoints,
        s.replayingTrack,
      ),
    );

    final replayPts = replayingTrack?.points;
    final hasAny =
        savedPlaces.isNotEmpty ||
        customOrigin != null ||
        selectedPin != null ||
        destPoint != null ||
        waypoints.isNotEmpty ||
        (replayPts != null && replayPts.isNotEmpty);
    if (!hasAny) return const SizedBox.shrink();

    final state = context.read<AppState>();
    return MarkerLayer(
      markers: [
        for (final place in savedPlaces)
          Marker(
            point: place.toGeoPoint().toLatLng2(),
            width: 28,
            height: 28,
            child: GestureDetector(
              onTap: () => state.selectMapPin(
                place.toGeoPoint(),
                title: place.name,
                subtitle: place.address,
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: switch (place.category) {
                    SavedPlaceCategory.home => const Color(0xFF1A73E8),
                    SavedPlaceCategory.work => const Color(0xFF7B1FA2),
                    SavedPlaceCategory.favorite => const Color(0xFF0F9D58),
                  },
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: Icon(
                  switch (place.category) {
                    SavedPlaceCategory.home => Icons.home,
                    SavedPlaceCategory.work => Icons.work,
                    SavedPlaceCategory.favorite => Icons.star,
                  },
                  color: Colors.white,
                  size: 14,
                ),
              ),
            ),
          ),
        if (customOrigin != null)
          Marker(
            point: customOrigin.toLatLng2(),
            width: 26,
            height: 26,
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFF0F9D58),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 3),
              ),
              child: const Center(
                child: Text(
                  'A',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ),
        if (selectedPin != null)
          Marker(
            point: selectedPin.point.toLatLng2(),
            width: 44,
            height: 44,
            alignment: Alignment.topCenter,
            child: const Icon(
              Icons.location_on,
              color: Color(0xFFEA4335),
              size: 42,
            ),
          ),
        if (destPoint != null)
          Marker(
            point: destPoint.toLatLng2(),
            width: 44,
            height: 44,
            alignment: Alignment.topCenter,
            child: const Icon(
              Icons.location_on,
              color: Color(0xFFEA4335),
              size: 42,
            ),
          ),
        for (var i = 0; i < waypoints.length; i++)
          Marker(
            point: waypoints[i].toLatLng2(),
            width: 28,
            height: 28,
            child: Container(
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFFBBC04),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
              child: Text(
                '${i + 1}',
                style: const TextStyle(
                  color: Colors.black87,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        if (replayPts != null && replayPts.isNotEmpty) ...[
          Marker(
            point: replayPts.first.toLatLng2(),
            width: 26,
            height: 26,
            child: const CircleAvatar(
              backgroundColor: Color(0xFF0F9D58),
              child: Icon(Icons.flag, color: Colors.white, size: 14),
            ),
          ),
          Marker(
            point: replayPts.last.toLatLng2(),
            width: 26,
            height: 26,
            child: const CircleAvatar(
              backgroundColor: Colors.deepOrange,
              child: Icon(Icons.sports_score, color: Colors.white, size: 14),
            ),
          ),
        ],
      ],
    );
  }
}

class _FriendsMarkerLayer extends StatelessWidget {
  const _FriendsMarkerLayer();

  @override
  Widget build(BuildContext context) {
    final (users, selectedUserId) = context
        .select<AppState, (List<AppUser>, String?)>(
          (s) => (s.otherUsers, s.selectedUser?.id),
        );
    if (users.isEmpty) return const SizedBox.shrink();

    final state = context.read<AppState>();
    return MarkerLayer(
      markers: [
        for (final user in users)
          if (user.locationPoint != null)
            Marker(
              point: user.locationPoint!.toLatLng2(),
              width: 96,
              height: 82,
              child: RepaintBoundary(
                child: GestureDetector(
                  onTap: () => state.selectUser(user),
                  child: _ZenlyUserPin(
                    user: user,
                    isSelected: selectedUserId == user.id,
                  ),
                ),
              ),
            ),
      ],
    );
  }
}

class _MyLocationMarkerLayer extends StatelessWidget {
  const _MyLocationMarkerLayer();

  @override
  Widget build(BuildContext context) {
    final (
      userLoc,
      heading,
      isNavigating,
      isSimMoving,
      avatarColor,
      avatarEmoji,
      isGhostMode,
      hasProfile,
    ) = context.select<
      AppState,
      (GeoPoint?, double, bool, bool, int, String, bool, bool)
    >(
      (s) => (
        s.currentLocation,
        s.userHeading,
        s.isNavigating,
        s.isSimMoving,
        s.currentUser?.avatarColor ?? 0xFF1A73E8,
        s.currentUser?.avatarEmoji ?? '😎',
        s.currentUser?.isGhostMode ?? false,
        s.currentUser != null,
      ),
    );
    if (userLoc == null) return const SizedBox.shrink();

    final speedKmh = userLoc.speedKmh;
    return MarkerLayer(
      markers: [
        Marker(
          point: userLoc.toLatLng2(),
          width: 96,
          height: 92,
          child: RepaintBoundary(
            child: Stack(
              alignment: Alignment.center,
              children: [
                Transform.rotate(
                  angle: heading * math.pi / 180,
                  child: SizedBox(
                    width: 68,
                    height: 68,
                    child: CustomPaint(
                      painter: _HeadingConePainter(
                        color: Color(avatarColor),
                        isNavigating: isNavigating || isSimMoving,
                      ),
                    ),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (speedKmh >= 3.0) _SpeedBadge(speedKmh: speedKmh),
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: Color(avatarColor),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 3),
                        boxShadow: const [
                          BoxShadow(
                            color: Colors.black26,
                            blurRadius: 4,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                      alignment: Alignment.center,
                      child: isNavigating
                          ? const Icon(
                              Icons.navigation,
                              color: Colors.white,
                              size: 20,
                            )
                          : Text(
                              avatarEmoji,
                              style: const TextStyle(fontSize: 19),
                            ),
                    ),
                    if (hasProfile)
                      Container(
                        margin: const EdgeInsets.only(top: 2),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: isGhostMode ? Colors.black87 : Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: Colors.black12,
                            width: 0.7,
                          ),
                        ),
                        child: Text(
                          isGhostMode ? '👻 Ẩn' : 'Bạn',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: isGhostMode ? Colors.amber : Colors.black87,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ZenlyUserPin extends StatelessWidget {
  const _ZenlyUserPin({required this.user, required this.isSelected});

  final AppUser user;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (user.isMoving)
          _SpeedBadge(speedKmh: user.speedKmh)
        else
          const SizedBox(height: 16),
        Container(
          width: isSelected ? 44 : 38,
          height: isSelected ? 44 : 38,
          decoration: BoxDecoration(
            color: Color(user.avatarColor),
            shape: BoxShape.circle,
            border: Border.all(
              color: isSelected ? Colors.amber : Colors.white,
              width: isSelected ? 3.5 : 2.5,
            ),
            boxShadow: const [
              BoxShadow(
                color: Colors.black26,
                blurRadius: 4,
                offset: Offset(0, 1),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: Text(
            user.avatarEmoji,
            style: TextStyle(fontSize: isSelected ? 21 : 18),
          ),
        ),
        Container(
          margin: const EdgeInsets.only(top: 2),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.black12, width: 0.7),
          ),
          child: Text(
            user.displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: Colors.black87,
            ),
          ),
        ),
      ],
    );
  }
}

class _SpeedBadge extends StatelessWidget {
  const _SpeedBadge({required this.speedKmh});

  final double speedKmh;

  @override
  Widget build(BuildContext context) {
    final isFast = speedKmh >= 40;
    return Container(
      margin: const EdgeInsets.only(bottom: 2),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: isFast ? const Color(0xFFFF3D00) : const Color(0xFFFF8F00),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        '${isFast ? '🔥' : ''}${speedKmh.round()} km/h',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 9.5,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}

class _HeadingConePainter extends CustomPainter {
  const _HeadingConePainter({
    required this.color,
    required this.isNavigating,
  });

  final Color color;
  final bool isNavigating;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          color.withValues(alpha: isNavigating ? 0.55 : 0.4),
          color.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius));

    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawArc(
      rect,
      -math.pi / 2 - math.pi / 5,
      2 * math.pi / 5,
      true,
      paint,
    );
  }

  @override
  bool shouldRepaint(_HeadingConePainter oldDelegate) =>
      oldDelegate.isNavigating != isNavigating || oldDelegate.color != color;
}
