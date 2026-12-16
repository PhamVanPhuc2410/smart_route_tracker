import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/geo_point.dart';
import '../providers/app_state.dart';
import '../services/dijkstra_solver.dart';
import '../utils/formatters.dart';
import '../widgets/maps/osm_map_view.dart';
import '../widgets/route_search_sheet.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final OsmMapActions _mapActions = OsmMapActions();
  final ValueNotifier<double> _rotationNotifier = ValueNotifier<double>(0);
  AppState? _attachedState;
  int _handledArrivalVersion = 0;

  static const _speedPresets = [40.0, 80.0, 150.0, 250.0];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = context.read<AppState>();
    if (!identical(_attachedState, state)) {
      _attachedState?.removeListener(_checkArrivalEvent);
      _attachedState = state;
      _handledArrivalVersion = state.arrivalEventVersion;
      state.addListener(_checkArrivalEvent);
    }
  }

  @override
  void dispose() {
    _attachedState?.removeListener(_checkArrivalEvent);
    _rotationNotifier.dispose();
    super.dispose();
  }

  void _checkArrivalEvent() {
    final state = _attachedState;
    if (!mounted || state == null) return;
    if (state.arrivalEventVersion != _handledArrivalVersion) {
      _handledArrivalVersion = state.arrivalEventVersion;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _attachedState != null) {
          _showArrivalDialog(_attachedState!);
        }
      });
    }
  }

  void _cycleSimSpeed(AppState state) {
    final current = state.simulatedSpeedKmh;
    final next = _speedPresets.firstWhere(
      (s) => s > current + 5,
      orElse: () => _speedPresets.first,
    );
    state.setSimulatedSpeedKmh(next);
  }

  Future<void> _showArrivalDialog(AppState state) async {
    if (!mounted) return;
    final destName = state.arrivedDestinationName;
    final totalDist = state.arrivedTotalDistanceMeters;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        contentPadding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: const Color(0xFF0F9D58).withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.flag_circle,
                color: Color(0xFF0F9D58),
                size: 40,
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Bạn đã đến nơi!',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              destName,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
            ),
            if (totalDist > 0) ...[
              const SizedBox(height: 6),
              Text(
                'Quãng đường hoàn thành: ${Formatters.distance(totalDist)}',
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              'Vết di chuyển đã được tự động lưu và vị trí hiện tại đã cập nhật tại điểm đến.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(ctx).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF0F9D58),
            ),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hoàn tất'),
          ),
        ],
      ),
    );

    if (mounted) {
      state.completeTripAfterArrival();
    }
  }

  void _openRouteSheet(
    BuildContext context, {
    String? displayQuery,
    String? searchQuery,
    bool bounded = false,
    bool directionsMode = false,
  }) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => RouteSearchSheet(
        initialDisplayQuery: displayQuery,
        initialSearchQuery: searchQuery,
        boundedSearch: bounded,
        openInDirectionsMode: directionsMode,
      ),
    );
  }

  void _openLayerPicker(BuildContext context, AppState state) {
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Loại bản đồ',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 14),
            Row(
              children: MapLayerType.values.map((layer) {
                final selected = state.mapLayer == layer;
                final icon = switch (layer) {
                  MapLayerType.standard => Icons.map_outlined,
                  MapLayerType.satellite => Icons.satellite_alt_outlined,
                  MapLayerType.terrain => Icons.terrain_outlined,
                  MapLayerType.dark => Icons.dark_mode_outlined,
                };
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: InkWell(
                      onTap: () {
                        state.setMapLayer(layer);
                        Navigator.pop(ctx);
                      },
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: selected
                              ? Theme.of(ctx).colorScheme.primaryContainer
                              : Theme.of(
                                  ctx,
                                ).colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: selected
                                ? const Color(0xFF1A73E8)
                                : Colors.transparent,
                            width: 2,
                          ),
                        ),
                        child: Column(
                          children: [
                            Icon(
                              icon,
                              size: 24,
                              color: selected
                                  ? const Color(0xFF1A73E8)
                                  : Theme.of(ctx).colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              layer.label,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: selected
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openSavePlaceDialog(
    BuildContext context,
    AppState state,
    SelectedPin pin,
  ) async {
    final saved =
        await showDialog<({String name, SavedPlaceCategory category})>(
          context: context,
          builder: (_) => _SavePlaceDialog(initialName: pin.title),
        );
    if (saved == null) return;
    await state.savePlace(
      name: saved.name,
      address: pin.subtitle,
      category: saved.category,
      point: pin.point,
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Đã lưu "${saved.name}" (${saved.category.label}).'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SizedBox.expand(
        child: Stack(
          children: [
            // Bản đồ Live Zenly + Google Maps phủ toàn màn hình (tách RepaintBoundary)
            Positioned.fill(
              child: RepaintBoundary(
                child: OsmMapView(
                  actions: _mapActions,
                  rotationNotifier: _rotationNotifier,
                ),
              ),
            ),

            // Phần trên cùng: Banner dẫn đường HOẶC Thanh tìm kiếm + Speedometer Zenly
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: _HomeTopOverlay(
                  rotationNotifier: _rotationNotifier,
                  onOpenRouteSheet: ({
                    displayQuery,
                    searchQuery,
                    bounded = false,
                    directionsMode = false,
                  }) => _openRouteSheet(
                    context,
                    displayQuery: displayQuery,
                    searchQuery: searchQuery,
                    bounded: bounded,
                    directionsMode: directionsMode,
                  ),
                  onOpenLayerPicker: () =>
                      _openLayerPicker(context, context.read<AppState>()),
                  onCycleSimSpeed: () =>
                      _cycleSimSpeed(context.read<AppState>()),
                  onResetNorth: _mapActions.resetNorth,
                ),
              ),
            ),

            // Nút nổi + thẻ ngữ cảnh phía dưới
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: _HomeBottomOverlay(
                onZoomIn: _mapActions.zoomIn,
                onZoomOut: _mapActions.zoomOut,
                onOpenDirections: () =>
                    _openRouteSheet(context, directionsMode: true),
                onCycleSimSpeed: () => _cycleSimSpeed(context.read<AppState>()),
                onSavePlace: (pin) =>
                    _openSavePlaceDialog(context, context.read<AppState>(), pin),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeTopOverlay extends StatelessWidget {
  const _HomeTopOverlay({
    required this.rotationNotifier,
    required this.onOpenRouteSheet,
    required this.onOpenLayerPicker,
    required this.onCycleSimSpeed,
    required this.onResetNorth,
  });

  final ValueNotifier<double> rotationNotifier;
  final void Function({
    String? displayQuery,
    String? searchQuery,
    bool bounded,
    bool directionsMode,
  })
  onOpenRouteSheet;
  final VoidCallback onOpenLayerPicker;
  final VoidCallback onCycleSimSpeed;
  final VoidCallback onResetNorth;

  @override
  Widget build(BuildContext context) {
    final isNavigating = context.select<AppState, bool>((s) => s.isNavigating);
    if (isNavigating) {
      return const _NavigationTopBanner();
    }

    final surfaceColor = Theme.of(context).colorScheme.surface;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _SearchBarButton(onTap: () => onOpenRouteSheet()),
        const SizedBox(height: 8),
        _QuickCategoryBar(
          onTapCategory: (label, osmQuery) => onOpenRouteSheet(
            displayQuery: label,
            searchQuery: osmQuery,
            bounded: true,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _LiveSpeedAndTrailPill(onTapSimSpeed: onCycleSimSpeed),
              ),
              const SizedBox(width: 8),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Material(
                    elevation: 3,
                    shape: const CircleBorder(),
                    color: surfaceColor,
                    child: IconButton(
                      tooltip: 'Loại bản đồ',
                      onPressed: onOpenLayerPicker,
                      icon: const Icon(Icons.layers_outlined),
                    ),
                  ),
                  const _GhostModeButton(),
                  ValueListenableBuilder<double>(
                    valueListenable: rotationNotifier,
                    builder: (_, rot, _) {
                      if (rot.abs() <= 2.0) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Material(
                          elevation: 3,
                          shape: const CircleBorder(),
                          color: surfaceColor,
                          child: IconButton(
                            tooltip: 'Xoay về hướng Bắc',
                            onPressed: onResetNorth,
                            icon: Transform.rotate(
                              angle: rot * math.pi / 180,
                              child: const Icon(
                                Icons.explore,
                                color: Color(0xFFEA4335),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
        const _StatusBanners(),
      ],
    );
  }
}

class _SearchBarButton extends StatelessWidget {
  const _SearchBarButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (destLabel, hasDest) = context.select<AppState, (String?, bool)>(
      (s) => (s.destinationLabel, s.destinationPoint != null),
    );
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Material(
        elevation: 4,
        borderRadius: BorderRadius.circular(28),
        color: theme.colorScheme.surface,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(28),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              children: [
                const Icon(Icons.location_on, color: Color(0xFFEA4335)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    destLabel ?? 'Tìm địa điểm hoặc chỉ đường...',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      color: destLabel != null
                          ? theme.colorScheme.onSurface
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (hasDest)
                  Tooltip(
                    message: 'Xoá điểm đến',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => context.read<AppState>().clearRoute(),
                      child: const Padding(
                        padding: EdgeInsets.all(6),
                        child: Icon(Icons.close, size: 20),
                      ),
                    ),
                  )
                else
                  Icon(Icons.search, color: theme.colorScheme.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickCategoryBar extends StatelessWidget {
  const _QuickCategoryBar({required this.onTapCategory});

  final void Function(String label, String osmQuery) onTapCategory;

  static const _quickCategories = [
    ('Nhà hàng', 'restaurant', Icons.restaurant),
    ('Cà phê', 'cafe', Icons.local_cafe),
    ('Cây xăng', 'fuel', Icons.local_gas_station),
    ('Bệnh viện', 'hospital', Icons.local_hospital),
    ('Siêu thị', 'supermarket', Icons.shopping_cart),
  ];

  @override
  Widget build(BuildContext context) {
    final (homePlace, workPlace) = context
        .select<AppState, (SavedPlace?, SavedPlace?)>(
          (s) => (s.homePlace, s.workPlace),
        );
    final surfaceColor = Theme.of(context).colorScheme.surface;

    return SizedBox(
      height: 36,
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        scrollDirection: Axis.horizontal,
        children: [
          if (homePlace != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ActionChip(
                backgroundColor: surfaceColor,
                elevation: 2,
                side: BorderSide.none,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                avatar: const Icon(
                  Icons.home,
                  size: 16,
                  color: Color(0xFF1A73E8),
                ),
                label: const Text(
                  'Nhà riêng',
                  style: TextStyle(fontSize: 12.5),
                ),
                onPressed: () => context.read<AppState>().setDestination(
                  homePlace.toGeoPoint(),
                  label: homePlace.name,
                ),
              ),
            ),
          if (workPlace != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ActionChip(
                backgroundColor: surfaceColor,
                elevation: 2,
                side: BorderSide.none,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                avatar: const Icon(
                  Icons.work,
                  size: 16,
                  color: Color(0xFF7B1FA2),
                ),
                label: const Text('Công ty', style: TextStyle(fontSize: 12.5)),
                onPressed: () => context.read<AppState>().setDestination(
                  workPlace.toGeoPoint(),
                  label: workPlace.name,
                ),
              ),
            ),
          for (final (label, osmQuery, icon) in _quickCategories)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ActionChip(
                backgroundColor: surfaceColor,
                elevation: 2,
                side: BorderSide.none,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                avatar: Icon(icon, size: 16, color: const Color(0xFF1A73E8)),
                label: Text(label, style: const TextStyle(fontSize: 12.5)),
                onPressed: () => onTapCategory(label, osmQuery),
              ),
            ),
        ],
      ),
    );
  }
}

class _GhostModeButton extends StatelessWidget {
  const _GhostModeButton();

  @override
  Widget build(BuildContext context) {
    final (hasUser, isGhostMode) = context.select<AppState, (bool, bool)>(
      (s) => (s.currentUser != null, s.currentUser?.isGhostMode ?? false),
    );
    if (!hasUser) return const SizedBox.shrink();

    final surfaceColor = Theme.of(context).colorScheme.surface;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        elevation: 3,
        shape: const CircleBorder(),
        color: isGhostMode ? Colors.amber.shade700 : surfaceColor,
        child: IconButton(
          tooltip: isGhostMode
              ? 'Đang bật Ghost Mode (Ẩn vị trí)'
              : 'Bật ẩn vị trí (Ghost Mode)',
          onPressed: () async {
            final state = context.read<AppState>();
            await state.toggleGhostMode();
            if (context.mounted && state.currentUser != null) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  duration: const Duration(seconds: 2),
                  content: Text(
                    state.currentUser!.isGhostMode
                        ? 'Đã bật Ghost Mode — ẩn vị trí với người khác.'
                        : 'Đã tắt Ghost Mode — hiển thị lại trên bản đồ.',
                  ),
                ),
              );
            }
          },
          icon: Icon(
            isGhostMode ? Icons.visibility_off : Icons.visibility_outlined,
            color: isGhostMode ? Colors.white : null,
          ),
        ),
      ),
    );
  }
}

class _StatusBanners extends StatelessWidget {
  const _StatusBanners();

  @override
  Widget build(BuildContext context) {
    final (statusMessage, routeError) = context
        .select<AppState, (String?, String?)>(
          (s) => (s.statusMessage, s.routeError),
        );
    if (statusMessage == null && routeError == null) {
      return const SizedBox.shrink();
    }

    final state = context.read<AppState>();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (statusMessage != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            child: _WarningBanner(
              message: statusMessage,
              actionLabel: 'Thử lại',
              onAction: state.refreshLocationAndStream,
            ),
          ),
        if (routeError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            child: _WarningBanner(
              message: routeError,
              actionLabel: 'Đóng',
              onAction: state.clearRoute,
            ),
          ),
      ],
    );
  }
}

class _HomeBottomOverlay extends StatelessWidget {
  const _HomeBottomOverlay({
    required this.onZoomIn,
    required this.onZoomOut,
    required this.onOpenDirections,
    required this.onCycleSimSpeed,
    required this.onSavePlace,
  });

  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback onOpenDirections;
  final VoidCallback onCycleSimSpeed;
  final ValueChanged<SelectedPin> onSavePlace;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surfaceColor = theme.colorScheme.surface;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Nút Zoom + / - tĩnh, không bao giờ rebuild khi GPS cập nhật
            Material(
              elevation: 3,
              borderRadius: BorderRadius.circular(24),
              color: surfaceColor,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Phóng to',
                    onPressed: onZoomIn,
                    icon: const Icon(Icons.add),
                  ),
                  Container(
                    width: 24,
                    height: 1,
                    color: theme.dividerColor.withValues(alpha: 0.4),
                  ),
                  IconButton(
                    tooltip: 'Thu nhỏ',
                    onPressed: onZoomOut,
                    icon: const Icon(Icons.remove),
                  ),
                ],
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const _TrailToggleFab(),
                const _GpsCenterFab(),
                _DirectionsFab(onPressed: onOpenDirections),
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        _BottomContextCards(
          onOpenDirections: onOpenDirections,
          onCycleSimSpeed: onCycleSimSpeed,
          onSavePlace: onSavePlace,
        ),
      ],
    );
  }
}

class _TrailToggleFab extends StatelessWidget {
  const _TrailToggleFab();

  @override
  Widget build(BuildContext context) {
    final (isNavigating, showMyTrail) = context.select<AppState, (bool, bool)>(
      (s) => (s.isNavigating, s.showMyTrail),
    );
    if (isNavigating) return const SizedBox.shrink();

    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: FloatingActionButton.small(
        heroTag: 'trail_toggle_fab',
        tooltip: showMyTrail
            ? 'Ẩn vết di chuyển hôm nay'
            : 'Hiện vết di chuyển hôm nay',
        shape: const CircleBorder(),
        backgroundColor: showMyTrail
            ? const Color(0xFF00C853)
            : theme.colorScheme.surface,
        foregroundColor: showMyTrail
            ? Colors.white
            : theme.colorScheme.onSurface,
        onPressed: () => context.read<AppState>().toggleShowMyTrail(),
        child: const Icon(Icons.timeline),
      ),
    );
  }
}

class _GpsCenterFab extends StatelessWidget {
  const _GpsCenterFab();

  @override
  Widget build(BuildContext context) {
    final (followUser, isLocating) = context.select<AppState, (bool, bool)>(
      (s) => (s.followUser, s.isLocating),
    );
    final theme = Theme.of(context);
    return FloatingActionButton.small(
      heroTag: 'gps_btn',
      tooltip: 'Vị trí của tôi',
      shape: const CircleBorder(),
      backgroundColor: theme.colorScheme.surface,
      foregroundColor: followUser
          ? const Color(0xFF1A73E8)
          : theme.colorScheme.onSurface,
      onPressed: () => context.read<AppState>().centerOnUser(),
      child: isLocating
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.my_location),
    );
  }
}

class _DirectionsFab extends StatelessWidget {
  const _DirectionsFab({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final (isNavigating, isRouting) = context.select<AppState, (bool, bool)>(
      (s) => (s.isNavigating, s.isRouting),
    );
    if (isNavigating) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: FloatingActionButton(
        heroTag: 'route_btn',
        tooltip: 'Chỉ đường',
        backgroundColor: const Color(0xFF1A73E8),
        foregroundColor: Colors.white,
        onPressed: onPressed,
        child: isRouting
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.directions),
      ),
    );
  }
}

class _BottomContextCards extends StatelessWidget {
  const _BottomContextCards({
    required this.onOpenDirections,
    required this.onCycleSimSpeed,
    required this.onSavePlace,
  });

  final VoidCallback onOpenDirections;
  final VoidCallback onCycleSimSpeed;
  final ValueChanged<SelectedPin> onSavePlace;

  @override
  Widget build(BuildContext context) {
    final (
      isNavigating,
      viewingTrailOwnerName,
      replayingTrack,
      selectedUser,
      selectedPin,
      activeRoute,
    ) = context.select<
      AppState,
      (bool, String?, RecordedTrack?, AppUser?, SelectedPin?, RouteResult?)
    >(
      (s) => (
        s.isNavigating,
        s.viewingTrailOwnerName,
        s.replayingTrack,
        s.selectedUser,
        s.selectedPin,
        s.activeRoute,
      ),
    );

    final state = context.read<AppState>();
    if (isNavigating) {
      return _NavigationBottomHud(
        onTapSimSpeed: onCycleSimSpeed,
        onExit: state.stopNavigation,
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (viewingTrailOwnerName != null)
          Card(
            color: Colors.pink.shade50,
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.timeline, color: Color(0xFFE91E63)),
              title: Text(
                'Đang xem vết hôm nay: $viewingTrailOwnerName',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  color: Colors.black87,
                ),
              ),
              trailing: IconButton(
                icon: const Icon(Icons.close, color: Colors.black54),
                onPressed: state.clearViewingUserTrail,
              ),
            ),
          ),
        if (replayingTrack != null)
          Card(
            color: Colors.orange.shade50,
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.history, color: Colors.deepOrange),
              title: Text(
                'Đang xem lại: ${replayingTrack.name}',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  color: Colors.black87,
                ),
              ),
              subtitle: Text(
                '${Formatters.distance(replayingTrack.distanceMeters)} • '
                '${Formatters.duration(replayingTrack.durationSeconds)}',
                style: const TextStyle(color: Colors.black54),
              ),
              trailing: IconButton(
                icon: const Icon(Icons.close, color: Colors.black54),
                onPressed: state.clearReplayTrack,
              ),
            ),
          ),
        if (selectedUser != null)
          _SelectedUserCard(
            user: selectedUser,
            onDirections: () => state.routeToUser(selectedUser),
            onViewTrail: () => state.viewTrailForUser(selectedUser),
            onClose: state.clearSelectedUser,
          )
        else if (selectedPin != null)
          _SelectedPinCard(
            pin: selectedPin,
            onDirections: state.routeToSelectedPin,
            onSavePlace: () => onSavePlace(selectedPin),
            onClose: state.clearSelectedPin,
          )
        else if (activeRoute != null)
          _ActiveRouteCard(
            route: activeRoute,
            onEditOriginDest: onOpenDirections,
            onTapSteps: onOpenDirections,
            onStartNavigation: state.startNavigation,
            onClear: state.clearRoute,
          ),
      ],
    );
  }
}

class _SelectedUserCard extends StatelessWidget {
  const _SelectedUserCard({
    required this.user,
    required this.onDirections,
    required this.onViewTrail,
    required this.onClose,
  });

  final AppUser user;
  final VoidCallback onDirections;
  final VoidCallback onViewTrail;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final myLoc = context.select<AppState, GeoPoint?>((s) => s.currentLocation);
    final pt = user.locationPoint;
    final dist = (myLoc != null && pt != null)
        ? DijkstraSolver.distanceMeters(myLoc, pt)
        : null;

    return Card(
      elevation: 6,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: Color(user.avatarColor),
                  child: Text(
                    user.avatarEmoji,
                    style: const TextStyle(fontSize: 24),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        '@${user.username}'
                        '${dist != null ? ' • Cách bạn ${Formatters.distance(dist)}' : ''}',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            user.isMoving ? Icons.speed : Icons.pause_circle,
                            size: 15,
                            color: user.isMoving
                                ? Colors.deepOrange
                                : Colors.grey,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            user.isMoving
                                ? 'Đang di chuyển • ${Formatters.speed(user.speedKmh)}'
                                : 'Đang đứng yên • 0.0 km/h',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: user.isMoving
                                  ? Colors.deepOrange
                                  : Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Đóng',
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: onClose,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF1A73E8),
                    ),
                    onPressed: onDirections,
                    icon: const Icon(Icons.directions, size: 18),
                    label: const Text('Chỉ đường tới đây'),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: onViewTrail,
                  icon: const Icon(Icons.timeline, size: 18),
                  label: const Text('Vết hôm nay'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LiveSpeedAndTrailPill extends StatelessWidget {
  const _LiveSpeedAndTrailPill({required this.onTapSimSpeed});

  final VoidCallback onTapSimSpeed;

  @override
  Widget build(BuildContext context) {
    final (speedRound, distRound, isSimulating, isSimMoving, simSpeedRound) =
        context.select<AppState, (int, int, bool, bool, int)>(
          (s) => (
            s.currentSpeedKmh.round(),
            s.todayDistanceMeters.round(),
            s.isSimulating,
            s.isSimMoving,
            s.simulatedSpeedKmh.round(),
          ),
        );
    final speedText = '$speedRound km/h';
    final distText = Formatters.distance(distRound.toDouble());
    final modeText = isSimulating
        ? (isSimMoving
              ? 'Chạy thử $simSpeedRound km/h ↻'
              : 'Chạy thử • Chọn đích B')
        : 'GPS thực';

    return Align(
      alignment: Alignment.centerLeft,
      child: Material(
        elevation: 3,
        borderRadius: BorderRadius.circular(22),
        color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.95),
        child: InkWell(
          onTap: isSimulating ? onTapSimSpeed : null,
          borderRadius: BorderRadius.circular(22),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: speedRound >= 40
                        ? const Color(0xFFFF3D00)
                        : (speedRound >= 3
                              ? const Color(0xFF0F9D58)
                              : Colors.blueGrey),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    speedText,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Hôm nay $distText • $modeText',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavigationTopBanner extends StatelessWidget {
  const _NavigationTopBanner();

  @override
  Widget build(BuildContext context) {
    final (
      hasArrived,
      step,
      next,
      distToTurnRound,
      destLabel,
      navNotice,
    ) = context.select<
      AppState,
      (bool, RouteStep?, RouteStep?, int, String?, String?)
    >(
      (s) => (
        s.hasArrived,
        s.currentStep,
        s.nextStep,
        s.distanceToNextTurnMeters.round(),
        s.destinationLabel,
        s.navigationNotice,
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            elevation: 6,
            borderRadius: BorderRadius.circular(18),
            color: const Color(0xFF0F7B4B),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Icon(
                    hasArrived
                        ? Icons.flag
                        : iconForManeuver(
                            step?.maneuverType ?? 'continue',
                            step?.modifier ?? 'straight',
                          ),
                    color: Colors.white,
                    size: 40,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          hasArrived
                              ? 'Đã tới nơi'
                              : Formatters.distance(distToTurnRound.toDouble()),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          hasArrived
                              ? (destLabel ?? 'Điểm đích')
                              : (step?.instruction ?? 'Tiếp tục di chuyển'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (next != null && !hasArrived)
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                margin: const EdgeInsets.only(left: 12),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: const BoxDecoration(
                  color: Color(0xFF0A5C38),
                  borderRadius: BorderRadius.vertical(
                    bottom: Radius.circular(12),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Tiếp theo: ',
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                    Icon(
                      iconForManeuver(next.maneuverType, next.modifier),
                      color: Colors.white,
                      size: 16,
                    ),
                    const SizedBox(width: 4),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 230),
                      child: Text(
                        next.instruction,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (navNotice != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Material(
                elevation: 3,
                borderRadius: BorderRadius.circular(12),
                color: Colors.amber.shade700,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Text(
                    navNotice,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _NavigationBottomHud extends StatelessWidget {
  const _NavigationBottomHud({
    required this.onTapSimSpeed,
    required this.onExit,
  });

  final VoidCallback onTapSimSpeed;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final (
      speedRound,
      remDurSec,
      remDistRound,
      isSimulating,
      autoTrackEnabled,
    ) = context.select<AppState, (int, int, int, bool, bool)>(
      (s) => (
        s.currentSpeedKmh.round(),
        s.remainingDurationSeconds.round(),
        s.remainingDistanceMeters.round(),
        s.isSimulating,
        s.autoTrackEnabled,
      ),
    );
    final eta = DateTime.now().add(Duration(seconds: remDurSec));
    final etaText = DateFormat('HH:mm').format(eta);

    return Card(
      elevation: 6,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            InkWell(
              onTap: isSimulating ? onTapSimSpeed : null,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: isSimulating
                      ? Colors.amber.withValues(alpha: 0.2)
                      : Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '$speedRound',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      isSimulating ? 'km/h ↻' : 'km/h',
                      style: const TextStyle(fontSize: 10),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    Formatters.duration(remDurSec),
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F9D58),
                    ),
                  ),
                  Text(
                    '${Formatters.distance(remDistRound.toDouble())} • Đến lúc $etaText'
                    '${autoTrackEnabled ? ' • Tự lưu vết' : ''}',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.redAccent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
              onPressed: onExit,
              child: const Text('Thoát'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectedPinCard extends StatelessWidget {
  const _SelectedPinCard({
    required this.pin,
    required this.onDirections,
    required this.onSavePlace,
    required this.onClose,
  });

  final SelectedPin pin;
  final VoidCallback onDirections;
  final VoidCallback onSavePlace;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final userLoc = context.select<AppState, GeoPoint?>(
      (s) => s.currentLocation,
    );
    final straightMeters = userLoc != null
        ? DijkstraSolver.distanceMeters(userLoc, pin.point)
        : null;

    return Card(
      elevation: 5,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.location_on,
                  color: Color(0xFFEA4335),
                  size: 26,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        pin.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        pin.subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (straightMeters != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          'Cách bạn ${Formatters.distance(straightMeters)}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF1A73E8),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Đóng ghim',
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: onClose,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF1A73E8),
                    ),
                    onPressed: onDirections,
                    icon: const Icon(Icons.directions, size: 18),
                    label: const Text('Chỉ đường'),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: onSavePlace,
                  icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                  label: const Text('Lưu'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ActiveRouteCard extends StatelessWidget {
  const _ActiveRouteCard({
    required this.route,
    required this.onEditOriginDest,
    required this.onTapSteps,
    required this.onStartNavigation,
    required this.onClear,
  });

  final RouteResult route;
  final VoidCallback onEditOriginDest;
  final VoidCallback onTapSteps;
  final VoidCallback onStartNavigation;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final (
      isSimMoving,
      remDurSec,
      remDistRound,
      simSpeedRound,
      originLabel,
      destinationLabel,
      travelMode,
      routes,
      selectedRouteIndex,
    ) = context.select<
      AppState,
      (
        bool,
        int,
        int,
        int,
        String,
        String?,
        TravelMode,
        List<RouteResult>,
        int,
      )
    >(
      (s) => (
        s.isSimMoving,
        s.remainingDurationSeconds.round(),
        s.remainingDistanceMeters.round(),
        s.simulatedSpeedKmh.round(),
        s.originLabel,
        s.destinationLabel,
        s.travelMode,
        s.routes,
        s.selectedRouteIndex,
      ),
    );
    final state = context.read<AppState>();
    final theme = Theme.of(context);
    final shownDuration = isSimMoving
        ? remDurSec
        : route.durationSeconds.round();
    final shownDistance = isSimMoving
        ? remDistRound.toDouble()
        : route.distanceMeters;

    return Card(
      elevation: 5,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: onEditOriginDest,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        '$originLabel  →  ${destinationLabel ?? "Điểm đích"}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Đảo điểm đi & điểm đến',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.swap_horiz, size: 20),
                  onPressed: state.swapOriginAndDestination,
                ),
                IconButton(
                  tooltip: 'Đóng tuyến đường',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: onClear,
                ),
              ],
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  Formatters.duration(shownDuration),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0F9D58),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '(${Formatters.distance(shownDistance)})',
                  style: TextStyle(
                    fontSize: 14,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            Text(
              isSimMoving
                  ? 'Đang chạy thử ($simSpeedRound km/h)'
                  : route.summary,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: TravelMode.values.map((mode) {
                  final selected = travelMode == mode;
                  final icon = switch (mode) {
                    TravelMode.driving => Icons.directions_car,
                    TravelMode.cycling => Icons.directions_bike,
                    TravelMode.walking => Icons.directions_walk,
                  };
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      avatar: Icon(icon, size: 15),
                      label: Text(
                        mode.label,
                        style: const TextStyle(fontSize: 12),
                      ),
                      selected: selected,
                      onSelected: (_) => state.setTravelMode(mode),
                    ),
                  );
                }).toList(),
              ),
            ),
            if (routes.length > 1) ...[
              const SizedBox(height: 4),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: List.generate(routes.length, (i) {
                    final r = routes[i];
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(
                          'Tuyến ${i + 1}: ${Formatters.duration(r.durationSeconds.round())} • '
                          '${Formatters.distance(r.distanceMeters)}',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        selected: selectedRouteIndex == i,
                        onSelected: (_) => state.selectRoute(i),
                      ),
                    );
                  }),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF1A73E8),
                    ),
                    onPressed: onStartNavigation,
                    icon: const Icon(Icons.navigation, size: 18),
                    label: const Text('Bắt đầu'),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: onTapSteps,
                  icon: const Icon(Icons.list_alt, size: 18),
                  label: Text('${route.steps.length} bước'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _WarningBanner extends StatelessWidget {
  const _WarningBanner({
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 2,
      borderRadius: BorderRadius.circular(12),
      color: Colors.amber.shade50,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: Colors.orange),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(fontSize: 12, color: Colors.black87),
              ),
            ),
            TextButton(onPressed: onAction, child: Text(actionLabel)),
          ],
        ),
      ),
    );
  }
}

class _SavePlaceDialog extends StatefulWidget {
  const _SavePlaceDialog({required this.initialName});

  final String initialName;

  @override
  State<_SavePlaceDialog> createState() => _SavePlaceDialogState();
}

class _SavePlaceDialogState extends State<_SavePlaceDialog> {
  late final TextEditingController _ctrl;
  SavedPlaceCategory _category = SavedPlaceCategory.favorite;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Lưu địa điểm'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _ctrl,
            decoration: const InputDecoration(
              labelText: 'Tên địa điểm',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          SegmentedButton<SavedPlaceCategory>(
            segments: const [
              ButtonSegment(
                value: SavedPlaceCategory.home,
                label: Text('Nhà'),
                icon: Icon(Icons.home, size: 16),
              ),
              ButtonSegment(
                value: SavedPlaceCategory.work,
                label: Text('Công ty'),
                icon: Icon(Icons.work, size: 16),
              ),
              ButtonSegment(
                value: SavedPlaceCategory.favorite,
                label: Text('Thích'),
                icon: Icon(Icons.star, size: 16),
              ),
            ],
            selected: {_category},
            onSelectionChanged: (set) => setState(() => _category = set.first),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Huỷ'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            (name: _ctrl.text.trim(), category: _category),
          ),
          child: const Text('Lưu'),
        ),
      ],
    );
  }
}
