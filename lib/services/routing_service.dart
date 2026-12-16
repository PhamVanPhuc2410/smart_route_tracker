import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/geo_point.dart';
import 'dijkstra_solver.dart';

class RoutingService {
  RoutingService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const _headers = {
    'User-Agent': 'SmartRouteTracker/1.0 (Flutter Android)',
    'Accept-Language': 'vi,en;q=0.8',
  };

  // Tìm kiếm địa điểm bằng Nominatim; khi bounded=true ưu tiên tìm quanh vị trí hiện tại.
  Future<List<PlaceSuggestion>> searchPlaces(
    String query, {
    GeoPoint? near,
    bool bounded = false,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    Future<List<PlaceSuggestion>> runQuery({required bool useBounded}) async {
      final params = <String, String>{
        'q': trimmed,
        'format': 'jsonv2',
        'limit': '8',
        'addressdetails': '1',
      };

      if (near != null) {
        const delta = 0.15;
        params['viewbox'] =
            '${near.longitude - delta},${near.latitude + delta},'
            '${near.longitude + delta},${near.latitude - delta}';
        if (useBounded) {
          params['bounded'] = '1';
        }
      }

      final uri = Uri.https('nominatim.openstreetmap.org', '/search', params);
      final response = await _client
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 10));

      if (response.statusCode != 200) {
        throw Exception('Tìm kiếm địa điểm thất bại (${response.statusCode})');
      }

      final list = jsonDecode(response.body) as List<dynamic>;
      return list.map((item) {
        final map = item as Map<String, dynamic>;
        return PlaceSuggestion(
          displayName: map['display_name'] as String? ?? 'Địa điểm',
          shortName: map['name'] as String?,
          latitude: double.parse(map['lat'] as String),
          longitude: double.parse(map['lon'] as String),
        );
      }).toList();
    }

    final primary = await runQuery(useBounded: bounded);
    if (primary.isNotEmpty || !bounded) return primary;
    return runQuery(useBounded: false);
  }

  // Dịch ngược tọa độ sang tiêu đề địa điểm và địa chỉ đầy đủ.
  Future<({String title, String address})?> reverseGeocodeDetail(
    GeoPoint point,
  ) async {
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
        'lat': point.latitude.toString(),
        'lon': point.longitude.toString(),
        'format': 'jsonv2',
      });
      final response = await _client
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 6));
      if (response.statusCode != 200) return null;

      final json = jsonDecode(response.body) as Map<String, dynamic>;
      final name = (json['name'] as String? ?? '').trim();
      final display = (json['display_name'] as String? ?? '').trim();
      if (name.isEmpty && display.isEmpty) return null;

      final title = name.isNotEmpty ? name : display.split(',').first.trim();
      return (title: title, address: display);
    } catch (_) {
      return null;
    }
  }

  // Tự động tìm tuyến đường tối ưu và các tuyến thay thế (alternatives=true),
  // tự chuyển sang tuyến offline nếu không có kết nối mạng.
  Future<List<RouteResult>> findRoutes({
    required GeoPoint origin,
    required GeoPoint destination,
    List<GeoPoint> waypoints = const [],
    TravelMode mode = TravelMode.driving,
  }) async {
    final orderedStops = waypoints.isEmpty
        ? [origin, destination]
        : DijkstraSolver.optimizeStopOrder(
            origin: origin,
            destination: destination,
            waypoints: waypoints,
          );

    try {
      return await _fetchFossgisOsrmRoutes(
        orderedStops,
        mode,
        includeAlternatives: waypoints.isEmpty,
      );
    } catch (_) {
      try {
        return await _fetchFallbackOsrmRoutes(
          orderedStops,
          mode,
          includeAlternatives: waypoints.isEmpty,
        );
      } catch (_) {
        return [
          DijkstraSolver.solveShortestRoute(
            origin: origin,
            destination: destination,
            waypoints: waypoints,
            mode: mode,
          ),
        ];
      }
    }
  }

  Future<List<RouteResult>> _fetchFossgisOsrmRoutes(
    List<GeoPoint> stops,
    TravelMode mode, {
    required bool includeAlternatives,
  }) async {
    final servicePath = switch (mode) {
      TravelMode.driving => '/routed-car/route/v1/driving',
      TravelMode.cycling => '/routed-bike/route/v1/driving',
      TravelMode.walking => '/routed-foot/route/v1/driving',
    };
    final coords = stops.map((p) => '${p.longitude},${p.latitude}').join(';');
    final uri = Uri.https('routing.openstreetmap.de', '$servicePath/$coords', {
      'overview': 'full',
      'geometries': 'geojson',
      'steps': 'true',
      if (includeAlternatives) 'alternatives': 'true',
    });
    return _requestAndParseOsrm(uri, stops.length, mode);
  }

  Future<List<RouteResult>> _fetchFallbackOsrmRoutes(
    List<GeoPoint> stops,
    TravelMode mode, {
    required bool includeAlternatives,
  }) async {
    final coords = stops.map((p) => '${p.longitude},${p.latitude}').join(';');
    final uri = Uri.https(
      'router.project-osrm.org',
      '/route/v1/driving/$coords',
      {
        'overview': 'full',
        'geometries': 'geojson',
        'steps': 'true',
        if (includeAlternatives) 'alternatives': 'true',
      },
    );
    final results = await _requestAndParseOsrm(uri, stops.length, mode);
    if (mode == TravelMode.driving) return results;

    final speedMs = mode == TravelMode.cycling ? 4.5 : 1.35;
    return results
        .map(
          (r) => RouteResult(
            points: r.points,
            distanceMeters: r.distanceMeters,
            durationSeconds: r.distanceMeters / speedMs,
            summary: r.summary,
            steps: r.steps,
            note: r.note,
          ),
        )
        .toList();
  }

  Future<List<RouteResult>> _requestAndParseOsrm(
    Uri uri,
    int stopCount,
    TravelMode mode,
  ) async {
    final response = await _client
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode != 200) {
      throw Exception('OSRM error ${response.statusCode}');
    }

    final json = jsonDecode(response.body) as Map<String, dynamic>;
    if (json['code'] != 'Ok') {
      throw Exception('Không tìm thấy tuyến đường (${json['code']})');
    }

    final rawRoutes = json['routes'] as List<dynamic>;
    if (rawRoutes.isEmpty) throw Exception('Không có tuyến đường phù hợp');

    final now = DateTime.now();
    final parsed = <RouteResult>[];

    for (var idx = 0; idx < rawRoutes.length && idx < 3; idx++) {
      final item = rawRoutes[idx] as Map<String, dynamic>;
      final geometry = item['geometry'] as Map<String, dynamic>;
      final rawCoords = geometry['coordinates'] as List<dynamic>;

      final points = rawCoords.map((c) {
        final pair = c as List<dynamic>;
        return GeoPoint(
          latitude: (pair[1] as num).toDouble(),
          longitude: (pair[0] as num).toDouble(),
          timestamp: now,
        );
      }).toList();

      final steps = <RouteStep>[];
      final legs = item['legs'] as List<dynamic>? ?? const [];
      String mainSummary = '';

      for (final leg in legs) {
        final legMap = leg as Map<String, dynamic>;
        final legSummary = (legMap['summary'] as String? ?? '').trim();
        if (mainSummary.isEmpty && legSummary.isNotEmpty) {
          mainSummary = legSummary;
        }
        final rawSteps = legMap['steps'] as List<dynamic>? ?? const [];
        for (final s in rawSteps) {
          final sMap = s as Map<String, dynamic>;
          final maneuver =
              sMap['maneuver'] as Map<String, dynamic>? ?? const {};
          final type = maneuver['type'] as String? ?? 'turn';
          final modifier = maneuver['modifier'] as String? ?? '';
          final locRaw = maneuver['location'] as List<dynamic>?;
          final maneuverLoc = (locRaw != null && locRaw.length >= 2)
              ? GeoPoint(
                  latitude: (locRaw[1] as num).toDouble(),
                  longitude: (locRaw[0] as num).toDouble(),
                  timestamp: now,
                )
              : null;
          final roadName = (sMap['name'] as String? ?? '').trim();
          steps.add(
            RouteStep(
              instruction: _formatManeuver(type, modifier, roadName),
              distanceMeters: (sMap['distance'] as num?)?.toDouble() ?? 0,
              durationSeconds: (sMap['duration'] as num?)?.toDouble() ?? 0,
              maneuverLocation: maneuverLoc,
              maneuverType: type,
              modifier: modifier,
            ),
          );
        }
      }

      final label = mainSummary.isNotEmpty
          ? 'Qua $mainSummary'
          : (idx == 0 ? 'Tuyến nhanh nhất' : 'Tuyến thay thế ${idx + 1}');

      parsed.add(
        RouteResult(
          points: points,
          distanceMeters: (item['distance'] as num).toDouble(),
          durationSeconds: (item['duration'] as num).toDouble(),
          summary: label,
          steps: steps,
          note: stopCount > 2
              ? 'Đã tự tối ưu thứ tự ${stopCount - 2} điểm dừng.'
              : null,
        ),
      );
    }

    return parsed;
  }

  static String _formatManeuver(String type, String modifier, String road) {
    final roadSuffix = road.isEmpty ? '' : ' vào $road';
    if (type == 'depart') return 'Xuất phát$roadSuffix';
    if (type == 'arrive') return 'Đã tới điểm đích';
    if (type == 'roundabout' || type == 'rotary') {
      return 'Đi vào vòng xuyến$roadSuffix';
    }
    final modVi = switch (modifier) {
      'left' => 'Rẽ trái',
      'right' => 'Rẽ phải',
      'sharp left' => 'Rẽ gắt sang trái',
      'sharp right' => 'Rẽ gắt sang phải',
      'slight left' => 'Chếch sang trái',
      'slight right' => 'Chếch sang phải',
      'uturn' => 'Quay đầu',
      _ => 'Đi thẳng',
    };
    return '$modVi$roadSuffix';
  }
}
