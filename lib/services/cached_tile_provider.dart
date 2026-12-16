import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

// TileProvider tự lưu cache xuống bộ nhớ đệm đĩa + tái sử dụng kết nối HTTP Keep-Alive,
// giúp bản đồ load gần như tức thì khi kéo/zoom lại vùng cũ hoặc mở lại app.
class DiskCachedTileProvider extends TileProvider {
  DiskCachedTileProvider({
    required this.cacheKey,
    http.Client? client,
    super.headers,
  }) : _client = client ?? _sharedClient;

  final String cacheKey;
  final http.Client _client;

  static final http.Client _sharedClient = http.Client();
  static Future<Directory>? _rootCacheDirFuture;
  static final Map<String, Future<Directory>> _cacheDirs = {};
  static const Duration _cacheTtl = Duration(days: 7);

  static Future<Directory> _getCacheDir(String key) {
    return _cacheDirs.putIfAbsent(key, () async {
      _rootCacheDirFuture ??= getTemporaryDirectory();
      final root = await _rootCacheDirFuture!;
      final dir = Directory(p.join(root.path, 'map_tiles', key));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    });
  }

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    final url = getTileUrl(coordinates, options);
    final fileName = '${coordinates.z}_${coordinates.x}_${coordinates.y}.tile';
    final effectiveHeaders = Map<String, String>.from(headers);
    effectiveHeaders.putIfAbsent(
      'User-Agent',
      () => 'com.smartroute.smart_route_tracker/1.0',
    );
    return _DiskCachedTileImage(
      url: url,
      cacheKey: cacheKey,
      fileName: fileName,
      client: _client,
      headers: effectiveHeaders,
    );
  }

  @override
  void dispose() {
    // Không đóng _sharedClient vì được tái sử dụng giữ kết nối Keep-Alive giữa các lớp bản đồ
    super.dispose();
  }
}

@immutable
class _DiskCachedTileImage extends ImageProvider<_DiskCachedTileImage> {
  const _DiskCachedTileImage({
    required this.url,
    required this.cacheKey,
    required this.fileName,
    required this.client,
    required this.headers,
  });

  final String url;
  final String cacheKey;
  final String fileName;
  final http.Client client;
  final Map<String, String> headers;

  @override
  Future<_DiskCachedTileImage> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<_DiskCachedTileImage>(this);
  }

  @override
  ImageStreamCompleter loadImage(
    _DiskCachedTileImage key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(decode),
      scale: 1.0,
      debugLabel: url,
    );
  }

  Future<ui.Codec> _loadAsync(ImageDecoderCallback decode) async {
    File? cacheFile;
    if (!kIsWeb) {
      try {
        final dir = await DiskCachedTileProvider._getCacheDir(cacheKey);
        cacheFile = File(p.join(dir.path, fileName));
        if (await cacheFile.exists()) {
          final stat = await cacheFile.stat();
          final age = DateTime.now().difference(stat.modified);
          if (age < DiskCachedTileProvider._cacheTtl && stat.size > 100) {
            final bytes = await cacheFile.readAsBytes();
            final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
            return await decode(buffer);
          }
        }
      } catch (_) {}
    }

    final response = await client
        .get(Uri.parse(url), headers: headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
      throw Exception('Tile HTTP ${response.statusCode}');
    }

    final bytes = response.bodyBytes;
    if (cacheFile != null) {
      unawaited(cacheFile.writeAsBytes(bytes, flush: false).catchError((_) => cacheFile!));
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return decode(buffer);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is _DiskCachedTileImage &&
          other.url == url &&
          other.cacheKey == cacheKey);

  @override
  int get hashCode => Object.hash(url, cacheKey);
}
