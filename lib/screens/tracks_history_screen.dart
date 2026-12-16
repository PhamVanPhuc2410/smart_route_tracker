import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/geo_point.dart';
import '../providers/app_state.dart';
import '../utils/formatters.dart';

class TracksHistoryScreen extends StatelessWidget {
  const TracksHistoryScreen({super.key, required this.onOpenMapTab});

  final VoidCallback onOpenMapTab;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Đã lưu'),
          actions: [
            if (state.replayingTrack != null)
              TextButton.icon(
                onPressed: state.clearReplayTrack,
                icon: const Icon(Icons.layers_clear),
                label: const Text('Ẩn vết'),
              ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.timeline), text: 'Hành trình'),
              Tab(icon: Icon(Icons.bookmark_border), text: 'Địa điểm'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _TracksTab(state: state, onOpenMapTab: onOpenMapTab),
            _SavedPlacesTab(state: state, onOpenMapTab: onOpenMapTab),
          ],
        ),
      ),
    );
  }
}

class _TracksTab extends StatelessWidget {
  const _TracksTab({required this.state, required this.onOpenMapTab});

  final AppState state;
  final VoidCallback onOpenMapTab;

  @override
  Widget build(BuildContext context) {
    final tracks = state.savedTracks;
    if (tracks.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.route_outlined, size: 64, color: Colors.grey.shade400),
              const SizedBox(height: 12),
              const Text(
                'Chưa có hành trình nào được lưu',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Text(
                'Khi bật Tự động lưu vết, ứng dụng sẽ tự ghi lại toàn bộ hành trình mỗi ngày của bạn tại đây.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey.shade600),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: tracks.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final track = tracks[index];
        final isReplaying = state.replayingTrack?.id == track.id;
        return Card(
          elevation: isReplaying ? 3 : 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: isReplaying
                ? const BorderSide(color: Colors.deepOrange, width: 1.5)
                : BorderSide.none,
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        track.name,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Đổi tên',
                      icon: const Icon(Icons.edit_outlined, size: 20),
                      onPressed: () => _showRenameDialog(context, state, track),
                    ),
                    IconButton(
                      tooltip: 'Xoá',
                      icon: const Icon(
                        Icons.delete_outline,
                        size: 20,
                        color: Colors.red,
                      ),
                      onPressed: () => _confirmDelete(context, state, track),
                    ),
                  ],
                ),
                Text(
                  '${Formatters.dateTime(track.startedAt)} • ${track.totalPoints} điểm GPS',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  children: [
                    _StatChip(
                      icon: Icons.straighten,
                      label: Formatters.distance(track.distanceMeters),
                    ),
                    _StatChip(
                      icon: Icons.timer_outlined,
                      label: Formatters.duration(track.durationSeconds),
                    ),
                    _StatChip(
                      icon: Icons.speed,
                      label: 'TB ${Formatters.speed(track.avgSpeedKmh)}',
                    ),
                    _StatChip(
                      icon: Icons.flash_on_outlined,
                      label: 'Max ${Formatters.speed(track.maxSpeedKmh)}',
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () async {
                          await state.replayTrack(track);
                          onOpenMapTab();
                        },
                        icon: const Icon(Icons.map_outlined),
                        label: Text(
                          isReplaying ? 'Đang hiển thị' : 'Xem trên bản đồ',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () => _showGpxDialog(context, state, track),
                      icon: const Icon(Icons.code),
                      label: const Text('GPX'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showRenameDialog(
    BuildContext context,
    AppState state,
    RecordedTrack track,
  ) async {
    if (track.id == null) return;
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _RenameTrackDialog(initialName: track.name),
    );
    if (result != null && result.isNotEmpty) {
      await state.renameTrack(track.id!, result);
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    AppState state,
    RecordedTrack track,
  ) async {
    if (track.id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xoá hành trình?'),
        content: Text('Bạn có chắc muốn xoá "${track.name}" không?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Huỷ'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xoá'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await state.deleteTrack(track.id!);
    }
  }

  Future<void> _showGpxDialog(
    BuildContext context,
    AppState state,
    RecordedTrack summary,
  ) async {
    final fullTrack = await state.loadFullTrack(summary);
    if (!context.mounted) return;
    final gpx = fullTrack.toGpx();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Xuất GPX — ${fullTrack.name}'),
        content: SizedBox(
          width: double.maxFinite,
          height: 280,
          child: SingleChildScrollView(
            child: SelectableText(
              gpx,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đóng'),
          ),
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: gpx));
              if (ctx.mounted) {
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Đã sao chép nội dung GPX.')),
                );
              }
            },
            icon: const Icon(Icons.copy),
            label: const Text('Sao chép GPX'),
          ),
        ],
      ),
    );
  }
}

class _SavedPlacesTab extends StatelessWidget {
  const _SavedPlacesTab({required this.state, required this.onOpenMapTab});

  final AppState state;
  final VoidCallback onOpenMapTab;

  @override
  Widget build(BuildContext context) {
    final places = state.savedPlaces;
    if (places.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.bookmark_add_outlined,
                size: 64,
                color: Colors.grey.shade400,
              ),
              const SizedBox(height: 12),
              const Text(
                'Chưa có địa điểm đã lưu',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Text(
                'Chạm vào bất kỳ vị trí nào trên bản đồ rồi nhấn "Lưu" để gắn nhãn Nhà riêng, Công ty hoặc Yêu thích.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey.shade600),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: places.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final place = places[index];
        final (icon, color) = switch (place.category) {
          SavedPlaceCategory.home => (Icons.home, const Color(0xFF1A73E8)),
          SavedPlaceCategory.work => (Icons.work, const Color(0xFF7B1FA2)),
          SavedPlaceCategory.favorite => (Icons.star, const Color(0xFF0F9D58)),
        };

        return Card(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: color.withValues(alpha: 0.14),
                      child: Icon(icon, color: color, size: 20),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            place.name,
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            place.category.label,
                            style: TextStyle(fontSize: 12, color: color),
                          ),
                        ],
                      ),
                    ),
                    if (place.id != null)
                      IconButton(
                        tooltip: 'Xoá địa điểm',
                        icon: const Icon(
                          Icons.delete_outline,
                          color: Colors.red,
                          size: 20,
                        ),
                        onPressed: () => state.deleteSavedPlace(place.id!),
                      ),
                  ],
                ),
                if (place.address.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    place.address,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF1A73E8),
                        ),
                        onPressed: () async {
                          await state.setDestination(
                            place.toGeoPoint(),
                            label: place.name,
                          );
                          onOpenMapTab();
                        },
                        icon: const Icon(Icons.directions, size: 18),
                        label: const Text('Chỉ đường'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () {
                        state.selectMapPin(
                          place.toGeoPoint(),
                          title: place.name,
                          subtitle: place.address,
                        );
                        state.moveCameraTo(place.toGeoPoint());
                        onOpenMapTab();
                      },
                      icon: const Icon(Icons.place_outlined, size: 18),
                      label: const Text('Xem'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _RenameTrackDialog extends StatefulWidget {
  const _RenameTrackDialog({required this.initialName});

  final String initialName;

  @override
  State<_RenameTrackDialog> createState() => _RenameTrackDialogState();
}

class _RenameTrackDialogState extends State<_RenameTrackDialog> {
  late final TextEditingController _ctrl;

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
      title: const Text('Đổi tên hành trình'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        decoration: const InputDecoration(border: OutlineInputBorder()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Huỷ'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _ctrl.text.trim()),
          child: const Text('Lưu'),
        ),
      ],
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 15,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }
}
