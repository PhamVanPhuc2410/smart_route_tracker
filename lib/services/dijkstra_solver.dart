import 'dart:collection';
import 'dart:math' as math;

import 'package:latlong2/latlong.dart' as ll;

import '../models/geo_point.dart';

// Thuật toán Dijkstra / A* tìm đường ngắn nhất dựa trên khoảng cách trắc địa (latlong2).
class DijkstraSolver {
  static const ll.Distance _geodesic = ll.Distance();

  static double distanceMeters(GeoPoint a, GeoPoint b) {
    return _geodesic.as(ll.LengthUnit.Meter, a.toLatLng2(), b.toLatLng2());
  }

  static double pathLengthMeters(List<GeoPoint> points) {
    if (points.length < 2) return 0;
    double total = 0;
    for (var i = 1; i < points.length; i++) {
      total += distanceMeters(points[i - 1], points[i]);
    }
    return total;
  }

  // Tính góc phương vị (0..360 độ) từ điểm a tới điểm b.
  static double bearingDegrees(GeoPoint a, GeoPoint b) {
    final lat1 = a.latitude * math.pi / 180;
    final lat2 = b.latitude * math.pi / 180;
    final dLon = (b.longitude - a.longitude) * math.pi / 180;
    final y = math.sin(dLon) * math.cos(lat2);
    final x =
        math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
    return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
  }

  // Tìm đường đi ngắn nhất từ startIndex tới goalIndex trên đồ thị nodes/edges.
  static List<int> shortestPathIndices({
    required List<GeoPoint> nodes,
    required Map<int, List<int>> edges,
    required int startIndex,
    required int goalIndex,
    bool useAStarHeuristic = true,
  }) {
    if (startIndex == goalIndex) return [startIndex];
    if (nodes.isEmpty ||
        startIndex < 0 ||
        goalIndex < 0 ||
        startIndex >= nodes.length ||
        goalIndex >= nodes.length) {
      return const [];
    }

    final gScore = List<double>.filled(nodes.length, double.infinity);
    final fScore = List<double>.filled(nodes.length, double.infinity);
    final previous = List<int?>.filled(nodes.length, null);
    final visited = List<bool>.filled(nodes.length, false);

    gScore[startIndex] = 0;
    fScore[startIndex] = useAStarHeuristic
        ? distanceMeters(nodes[startIndex], nodes[goalIndex])
        : 0;

    final open = SplayTreeSet<int>((a, b) {
      final cmp = fScore[a].compareTo(fScore[b]);
      return cmp != 0 ? cmp : a.compareTo(b);
    });
    open.add(startIndex);

    while (open.isNotEmpty) {
      final current = open.first;
      open.remove(current);

      if (current == goalIndex) {
        final path = <int>[];
        int? cursor = current;
        while (cursor != null) {
          path.add(cursor);
          cursor = previous[cursor];
        }
        return path.reversed.toList();
      }

      if (visited[current]) continue;
      visited[current] = true;

      for (final neighbor in edges[current] ?? const <int>[]) {
        if (visited[neighbor]) continue;
        final weight = distanceMeters(nodes[current], nodes[neighbor]);
        final tentativeG = gScore[current] + weight;
        if (tentativeG < gScore[neighbor]) {
          open.remove(neighbor);
          previous[neighbor] = current;
          gScore[neighbor] = tentativeG;
          final h = useAStarHeuristic
              ? distanceMeters(nodes[neighbor], nodes[goalIndex])
              : 0.0;
          fScore[neighbor] = tentativeG + h;
          open.add(neighbor);
        }
      }
    }

    return const [];
  }

  // Dự phòng khi không có Internet: dựng tuyến ngắn nhất qua đồ thị tọa độ.
  static RouteResult solveShortestRoute({
    required GeoPoint origin,
    required GeoPoint destination,
    List<GeoPoint> waypoints = const [],
    TravelMode mode = TravelMode.driving,
  }) {
    final orderedStops = waypoints.isEmpty
        ? [origin, destination]
        : optimizeStopOrder(
            origin: origin,
            destination: destination,
            waypoints: waypoints,
          );

    if (waypoints.isNotEmpty) {
      final totalDist = pathLengthMeters(orderedStops);
      final speedMs = _speedForMode(mode);
      return RouteResult(
        points: orderedStops,
        distanceMeters: totalDist,
        durationSeconds: totalDist / speedMs,
        summary: 'Tuyến offline (${mode.label})',
        steps: _buildSteps(orderedStops, speedMs),
        note: 'Không có mạng — đã tự tối ưu thứ tự ${waypoints.length} điểm dừng.',
        isOfflineFallback: true,
      );
    }

    final nodes = <GeoPoint>[origin];
    final edges = <int, List<int>>{0: []};

    const cols = 4;
    const rows = 3;
    final dLat = destination.latitude - origin.latitude;
    final dLng = destination.longitude - origin.longitude;
    final perpLat = -dLng * 0.14;
    final perpLng = dLat * 0.14;

    final grid = List.generate(cols - 1, (_) => List<int>.filled(rows, -1));
    final now = DateTime.now();

    for (var c = 1; c < cols; c++) {
      final t = c / cols;
      for (var r = 0; r < rows; r++) {
        final offset = (r - 1).toDouble();
        final lat = origin.latitude + dLat * t + perpLat * offset;
        final lng = origin.longitude + dLng * t + perpLng * offset;
        final idx = nodes.length;
        nodes.add(GeoPoint(latitude: lat, longitude: lng, timestamp: now));
        edges[idx] = [];
        grid[c - 1][r] = idx;
      }
    }

    final goalIdx = nodes.length;
    nodes.add(destination);
    edges[goalIdx] = [];

    void connect(int u, int v) {
      edges[u]!.add(v);
      edges[v]!.add(u);
    }

    for (var r = 0; r < rows; r++) {
      connect(0, grid[0][r]);
    }
    for (var c = 0; c < cols - 2; c++) {
      for (var r = 0; r < rows; r++) {
        final u = grid[c][r];
        if (r + 1 < rows) connect(u, grid[c][r + 1]);
        for (var nr = math.max(0, r - 1);
            nr <= math.min(rows - 1, r + 1);
            nr++) {
          connect(u, grid[c + 1][nr]);
        }
      }
    }
    for (var r = 0; r < rows; r++) {
      connect(grid[cols - 2][r], goalIdx);
    }

    final pathIndices = shortestPathIndices(
      nodes: nodes,
      edges: edges,
      startIndex: 0,
      goalIndex: goalIdx,
    );
    final routePoints = pathIndices.map((i) => nodes[i]).toList();
    final totalDist = pathLengthMeters(routePoints);
    final speedMs = _speedForMode(mode);

    return RouteResult(
      points: routePoints,
      distanceMeters: totalDist,
      durationSeconds: totalDist / speedMs,
      summary: 'Tuyến offline (${mode.label})',
      steps: _buildSteps(routePoints, speedMs),
      note: 'Mất kết nối mạng — đang hiển thị tuyến ước lượng offline.',
      isOfflineFallback: true,
    );
  }

  // Sắp xếp lại thứ tự các điểm dừng trung gian bằng Nearest-Neighbor + 2-Opt.
  static List<GeoPoint> optimizeStopOrder({
    required GeoPoint origin,
    required GeoPoint destination,
    required List<GeoPoint> waypoints,
  }) {
    if (waypoints.isEmpty) return [origin, destination];

    final remaining = List<GeoPoint>.from(waypoints);
    final ordered = <GeoPoint>[origin];
    var current = origin;

    while (remaining.isNotEmpty) {
      var bestIdx = 0;
      var bestDist = double.infinity;
      for (var i = 0; i < remaining.length; i++) {
        final d = distanceMeters(current, remaining[i]);
        if (d < bestDist) {
          bestDist = d;
          bestIdx = i;
        }
      }
      current = remaining.removeAt(bestIdx);
      ordered.add(current);
    }
    ordered.add(destination);

    var improved = true;
    while (improved && ordered.length > 4) {
      improved = false;
      for (var i = 1; i < ordered.length - 2; i++) {
        for (var j = i + 1; j < ordered.length - 1; j++) {
          final before =
              distanceMeters(ordered[i - 1], ordered[i]) +
              distanceMeters(ordered[j], ordered[j + 1]);
          final after =
              distanceMeters(ordered[i - 1], ordered[j]) +
              distanceMeters(ordered[i], ordered[j + 1]);
          if (after + 0.5 < before) {
            final reversed = ordered.sublist(i, j + 1).reversed.toList();
            ordered.replaceRange(i, j + 1, reversed);
            improved = true;
          }
        }
      }
    }

    return ordered;
  }

  static double _speedForMode(TravelMode mode) {
    switch (mode) {
      case TravelMode.driving:
        return 11.1;
      case TravelMode.cycling:
        return 4.5;
      case TravelMode.walking:
        return 1.4;
    }
  }

  static List<RouteStep> _buildSteps(List<GeoPoint> points, double speedMs) {
    final steps = <RouteStep>[];
    for (var i = 1; i < points.length; i++) {
      final segDist = distanceMeters(points[i - 1], points[i]);
      final bearing = bearingDegrees(points[i - 1], points[i]);
      final dir = _compassDirection(bearing);
      final isLast = i == points.length - 1;
      steps.add(
        RouteStep(
          instruction: isLast
              ? 'Đi hướng $dir tới điểm đích'
              : 'Đi thẳng hướng $dir qua chặng $i',
          distanceMeters: segDist,
          durationSeconds: segDist / speedMs,
          maneuverLocation: points[i - 1],
          maneuverType: isLast ? 'arrive' : 'continue',
          modifier: 'straight',
        ),
      );
    }
    return steps;
  }

  static String _compassDirection(double bearing) {
    const dirs = [
      'Bắc',
      'Đông Bắc',
      'Đông',
      'Đông Nam',
      'Nam',
      'Tây Nam',
      'Tây',
      'Tây Bắc',
    ];
    return dirs[((bearing + 22.5) ~/ 45) % 8];
  }
}
