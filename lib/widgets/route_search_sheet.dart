import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/geo_point.dart';
import '../providers/app_state.dart';
import '../utils/formatters.dart';

enum _SearchTarget { origin, destination }

class RouteSearchSheet extends StatefulWidget {
  const RouteSearchSheet({
    super.key,
    this.initialDisplayQuery,
    this.initialSearchQuery,
    this.boundedSearch = false,
    this.openInDirectionsMode = false,
  });

  final String? initialDisplayQuery;
  final String? initialSearchQuery;
  final bool boundedSearch;
  final bool openInDirectionsMode;

  @override
  State<RouteSearchSheet> createState() => _RouteSearchSheetState();
}

class _RouteSearchSheetState extends State<RouteSearchSheet> {
  late final TextEditingController _originController;
  late final TextEditingController _destController;
  final FocusNode _originFocus = FocusNode();
  final FocusNode _destFocus = FocusNode();

  _SearchTarget _activeTarget = _SearchTarget.destination;
  List<PlaceSuggestion> _suggestions = const [];
  bool _searching = false;
  String? _searchError;
  Timer? _debounce;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _originController = TextEditingController();
    _destController = TextEditingController(
      text: widget.initialDisplayQuery ?? widget.initialSearchQuery ?? '',
    );
    _originFocus.addListener(() {
      if (_originFocus.hasFocus && mounted) {
        setState(() => _activeTarget = _SearchTarget.origin);
      }
    });
    _destFocus.addListener(() {
      if (_destFocus.hasFocus && mounted) {
        setState(() => _activeTarget = _SearchTarget.destination);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      final state = context.read<AppState>();
      _originController.text = state.customOriginPoint != null
          ? state.originLabel
          : '';
      if (_destController.text.isEmpty && state.destinationLabel != null) {
        _destController.text = state.destinationLabel!;
      }

      final autoQuery =
          (widget.initialSearchQuery ?? widget.initialDisplayQuery ?? '')
              .trim();
      if (autoQuery.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _performSearch(
            overrideQuery: autoQuery,
            bounded: widget.boundedSearch,
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _originController.dispose();
    _destController.dispose();
    _originFocus.dispose();
    _destFocus.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value, _SearchTarget target) {
    setState(() => _activeTarget = target);
    _debounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.length < 2) {
      setState(() {
        _suggestions = const [];
        _searchError = null;
      });
      return;
    }
    _debounce = Timer(
      const Duration(milliseconds: 450),
      () => _performSearch(overrideQuery: trimmed),
    );
  }

  Future<void> _performSearch({
    String? overrideQuery,
    bool bounded = false,
  }) async {
    final activeText = _activeTarget == _SearchTarget.origin
        ? _originController.text
        : _destController.text;
    final q = (overrideQuery ?? activeText).trim();
    if (q.isEmpty) return;

    setState(() {
      _searching = true;
      _searchError = null;
    });
    try {
      final results = await context.read<AppState>().searchPlaces(
        q,
        bounded: bounded,
      );
      if (!mounted) return;
      setState(() {
        _suggestions = results;
        if (results.isEmpty) {
          _searchError = 'Không tìm thấy địa điểm phù hợp.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _searchError = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _selectPlace({
    required String title,
    required String address,
    required GeoPoint point,
  }) async {
    final state = context.read<AppState>();
    await state.recordSearchSelection(
      title: title,
      address: address,
      point: point,
    );

    if (_activeTarget == _SearchTarget.origin) {
      _originController.text = title;
      setState(() {
        _suggestions = const [];
        _activeTarget = _SearchTarget.destination;
      });
      await state.setOrigin(point, label: title);
      if (state.destinationPoint != null && mounted) {
        Navigator.pop(context);
      } else {
        _destFocus.requestFocus();
      }
      return;
    }

    await state.setDestination(point, label: title);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);
    final route = state.activeRoute;
    final showDualInputs =
        widget.openInDirectionsMode ||
        state.destinationPoint != null ||
        state.customOriginPoint != null;

    return DraggableScrollableSheet(
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          ),
          child: ListView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade400,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      showDualInputs ? 'Chỉ đường A → B' : 'Tìm kiếm địa điểm',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  if (_searching)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                ],
              ),
              const SizedBox(height: 12),

              // Ô nhập Điểm đi (A) & Điểm đến (B) + Nút đảo chiều A ↔ B
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        if (showDualInputs) ...[
                          TextField(
                            controller: _originController,
                            focusNode: _originFocus,
                            textInputAction: TextInputAction.search,
                            onChanged: (v) =>
                                _onQueryChanged(v, _SearchTarget.origin),
                            onSubmitted: (_) => _performSearch(),
                            decoration: InputDecoration(
                              hintText: 'Vị trí của bạn (Điểm đi A)',
                              prefixIcon: const Icon(
                                Icons.my_location,
                                color: Color(0xFF0F9D58),
                                size: 20,
                              ),
                              suffixIcon: _originController.text.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(Icons.close, size: 18),
                                      onPressed: () {
                                        _originController.clear();
                                        state.setOrigin(null);
                                        setState(() {});
                                      },
                                    )
                                  : null,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        TextField(
                          controller: _destController,
                          focusNode: _destFocus,
                          textInputAction: TextInputAction.search,
                          onChanged: (v) =>
                              _onQueryChanged(v, _SearchTarget.destination),
                          onSubmitted: (_) => _performSearch(),
                          decoration: InputDecoration(
                            hintText: showDualInputs
                                ? 'Chọn điểm đến (B)...'
                                : 'Nhập địa chỉ, quán ăn, bệnh viện...',
                            prefixIcon: const Icon(
                              Icons.location_on,
                              color: Color(0xFFEA4335),
                              size: 20,
                            ),
                            suffixIcon: IconButton(
                              tooltip: 'Tìm kiếm',
                              icon: const Icon(Icons.search),
                              onPressed: () => _performSearch(),
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            isDense: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (showDualInputs) ...[
                    const SizedBox(width: 6),
                    IconButton.filledTonal(
                      tooltip: 'Đảo điểm đi & điểm đến',
                      onPressed: state.destinationPoint == null
                          ? null
                          : () async {
                              await state.swapOriginAndDestination();
                              if (!mounted) return;
                              _originController.text =
                                  state.customOriginPoint != null
                                  ? state.originLabel
                                  : '';
                              _destController.text =
                                  state.destinationLabel ?? '';
                            },
                      icon: const Icon(Icons.swap_vert),
                    ),
                  ],
                ],
              ),

              if (_searchError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _searchError!,
                  style: const TextStyle(color: Colors.red, fontSize: 12.5),
                ),
              ],

              // Gợi ý kết quả tìm kiếm (Autocomplete)
              if (_suggestions.isNotEmpty) ...[
                const SizedBox(height: 8),
                ..._suggestions.map(
                  (place) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(
                      Icons.place,
                      color: Color(0xFFEA4335),
                    ),
                    title: Text(
                      place.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      place.displayName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12),
                    ),
                    onTap: () => _selectPlace(
                      title: place.title,
                      address: place.displayName,
                      point: place.toGeoPoint(),
                    ),
                  ),
                ),
                const Divider(),
              ] else ...[
                // Địa điểm đã lưu (Nhà riêng / Công ty / Yêu thích)
                if (state.savedPlaces.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Địa điểm đã lưu',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: state.savedPlaces.map((place) {
                        final icon = switch (place.category) {
                          SavedPlaceCategory.home => Icons.home,
                          SavedPlaceCategory.work => Icons.work,
                          SavedPlaceCategory.favorite => Icons.star,
                        };
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ActionChip(
                            avatar: Icon(icon, size: 16),
                            label: Text(place.name),
                            onPressed: () => _selectPlace(
                              title: place.name,
                              address: place.address,
                              point: place.toGeoPoint(),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],

                // Lịch sử tìm kiếm gần đây
                if (state.searchHistory.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Gần đây',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: state.clearSearchHistory,
                        child: const Text('Xoá lịch sử'),
                      ),
                    ],
                  ),
                  ...state.searchHistory.take(5).map(
                    (item) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.history, size: 20),
                      title: Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: item.address.isNotEmpty
                          ? Text(
                              item.address,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            )
                          : null,
                      onTap: () => _selectPlace(
                        title: item.title,
                        address: item.address,
                        point: item.toGeoPoint(),
                      ),
                    ),
                  ),
                ],
              ],

              const SizedBox(height: 12),
              const Text(
                'Phương tiện di chuyển',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
              ),
              const SizedBox(height: 8),
              SegmentedButton<TravelMode>(
                segments: const [
                  ButtonSegment(
                    value: TravelMode.driving,
                    label: Text('Ô tô'),
                    icon: Icon(Icons.directions_car),
                  ),
                  ButtonSegment(
                    value: TravelMode.cycling,
                    label: Text('Xe đạp'),
                    icon: Icon(Icons.directions_bike),
                  ),
                  ButtonSegment(
                    value: TravelMode.walking,
                    label: Text('Đi bộ'),
                    icon: Icon(Icons.directions_walk),
                  ),
                ],
                selected: {state.travelMode},
                onSelectionChanged: (set) => state.setTravelMode(set.first),
              ),

              // Điểm dừng trung gian (nếu người dùng nhấn giữ trên bản đồ)
              if (state.waypoints.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'Điểm dừng trung gian (${state.waypoints.length})',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                  ),
                ),
                const SizedBox(height: 6),
                ...List.generate(state.waypoints.length, (i) {
                  final wp = state.waypoints[i];
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      radius: 13,
                      backgroundColor: const Color(0xFFFBBC04),
                      child: Text(
                        '${i + 1}',
                        style: const TextStyle(
                          color: Colors.black87,
                          fontSize: 11,
                        ),
                      ),
                    ),
                    title: Text(
                      '${wp.latitude.toStringAsFixed(5)}, ${wp.longitude.toStringAsFixed(5)}',
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => state.removeWaypointAt(i),
                    ),
                  );
                }),
              ],

              // Các tuyến thay thế & chi tiết từng bước rẽ
              if (route != null) ...[
                const Divider(height: 24),
                if (state.routes.length > 1) ...[
                  const Text(
                    'Chọn tuyến đường',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: List.generate(state.routes.length, (i) {
                      final r = state.routes[i];
                      return ChoiceChip(
                        label: Text(
                          '${Formatters.duration(r.durationSeconds.round())} • '
                          '${Formatters.distance(r.distanceMeters)}',
                        ),
                        selected: state.selectedRouteIndex == i,
                        onSelected: (_) => state.selectRoute(i),
                      );
                    }),
                  ),
                  const SizedBox(height: 10),
                ],
                Row(
                  children: [
                    const Icon(Icons.alt_route, color: Color(0xFF1A73E8)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${Formatters.duration(route.durationSeconds.round())} '
                            '(${Formatters.distance(route.distanceMeters)})',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            route.summary,
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey.shade600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        state.clearRoute();
                        Navigator.pop(context);
                      },
                      child: const Text('Xoá tuyến'),
                    ),
                  ],
                ),
                if (route.note != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    route.note!,
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.orange.shade800,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                const Text(
                  'Chỉ dẫn từng chặng',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                ),
                const SizedBox(height: 6),
                ...List.generate(route.steps.length, (i) {
                  final step = route.steps[i];
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      radius: 13,
                      backgroundColor: theme.colorScheme.primaryContainer,
                      child: Icon(
                        iconForManeuver(step.maneuverType, step.modifier),
                        size: 15,
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                    title: Text(
                      step.instruction,
                      style: const TextStyle(fontSize: 13),
                    ),
                    trailing: Text(
                      Formatters.distance(step.distanceMeters),
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  );
                }),
              ],
            ],
          ),
        );
      },
    );
  }
}

IconData iconForManeuver(String type, String modifier) {
  if (type == 'arrive') return Icons.flag;
  if (type == 'depart') return Icons.trip_origin;
  if (type == 'roundabout' || type == 'rotary') return Icons.roundabout_right;
  return switch (modifier) {
    'left' => Icons.turn_left,
    'right' => Icons.turn_right,
    'sharp left' => Icons.turn_sharp_left,
    'sharp right' => Icons.turn_sharp_right,
    'slight left' => Icons.turn_slight_left,
    'slight right' => Icons.turn_slight_right,
    'uturn' => Icons.u_turn_left,
    _ => Icons.straight,
  };
}
