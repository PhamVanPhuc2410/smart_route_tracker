import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/app_state.dart';
import '../services/dijkstra_solver.dart';
import '../utils/formatters.dart';

class PeopleScreen extends StatelessWidget {
  const PeopleScreen({super.key, required this.onOpenMapTab});

  final VoidCallback onOpenMapTab;

  String _timeAgo(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 45) return 'Vừa xong';
    if (diff.inMinutes < 60) return '${diff.inMinutes} phút trước';
    if (diff.inHours < 24) return '${diff.inHours} giờ trước';
    return Formatters.dateTime(dt);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final users = state.otherUsers;
    final me = state.currentUser;
    final myLoc = state.currentLocation;

    return Scaffold(
      appBar: AppBar(
        title: Text('Mọi người trên bản đồ (${users.length})'),
        actions: [
          if (me != null)
            IconButton(
              tooltip: me.isGhostMode
                  ? 'Đang ẩn vị trí (Ghost Mode)'
                  : 'Đang hiện vị trí của bạn',
              onPressed: state.toggleGhostMode,
              icon: Icon(
                me.isGhostMode ? Icons.visibility_off : Icons.visibility,
                color: me.isGhostMode ? Colors.amber.shade700 : null,
              ),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          if (me != null)
            Card(
              color: Theme.of(context).colorScheme.primaryContainer,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: Color(me.avatarColor),
                  child: Text(
                    me.avatarEmoji,
                    style: const TextStyle(fontSize: 20),
                  ),
                ),
                title: Text(
                  '${me.displayName} (Bạn)',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  '${Formatters.speed(state.currentSpeedKmh)} • '
                  'Hôm nay ${Formatters.distance(state.todayDistanceMeters)}'
                  '${me.isGhostMode ? ' • Đang ẩn vị trí' : ''}',
                ),
                trailing: IconButton(
                  tooltip: 'Về vị trí của tôi',
                  icon: const Icon(Icons.my_location),
                  onPressed: () {
                    state.centerOnUser(zoom: 16.0);
                    onOpenMapTab();
                  },
                ),
              ),
            ),
          const SizedBox(height: 10),
          if (users.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Center(
                child: Text(
                  'Chưa có người dùng nào khác đang hiện trên bản đồ.',
                  style: TextStyle(color: Colors.grey.shade600),
                ),
              ),
            )
          else
            ...users.map((user) {
              final pt = user.locationPoint;
              final dist = (myLoc != null && pt != null)
                  ? DijkstraSolver.distanceMeters(myLoc, pt)
                  : null;
              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Stack(
                            clipBehavior: Clip.none,
                            children: [
                              CircleAvatar(
                                radius: 22,
                                backgroundColor: Color(user.avatarColor),
                                child: Text(
                                  user.avatarEmoji,
                                  style: const TextStyle(fontSize: 22),
                                ),
                              ),
                              if (user.isRecentlyActive)
                                Positioned(
                                  right: -1,
                                  bottom: -1,
                                  child: Container(
                                    width: 13,
                                    height: 13,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF0F9D58),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: Colors.white,
                                        width: 2,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        user.displayName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '@${user.username}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Colors.grey.shade600,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${dist != null ? 'Cách ${Formatters.distance(dist)} • ' : ''}'
                                  '${_timeAgo(user.updatedAt)}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey.shade600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: user.isMoving
                                  ? Colors.orange.withValues(alpha: 0.16)
                                  : Colors.grey.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Text(
                              user.isMoving
                                  ? '${user.speedKmh.round()} km/h'
                                  : 'Đứng yên',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: user.isMoving
                                    ? Colors.deepOrange
                                    : Colors.grey.shade700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.tonalIcon(
                              onPressed: () {
                                state.selectUser(user);
                                onOpenMapTab();
                              },
                              icon: const Icon(Icons.place_outlined, size: 17),
                              label: const Text('Xem vị trí'),
                            ),
                          ),
                          const SizedBox(width: 6),
                          OutlinedButton.icon(
                            onPressed: () async {
                              await state.viewTrailForUser(user);
                              onOpenMapTab();
                            },
                            icon: const Icon(Icons.timeline, size: 17),
                            label: const Text('Vết'),
                          ),
                          const SizedBox(width: 6),
                          IconButton.filled(
                            tooltip: 'Chỉ đường tới bạn này',
                            style: IconButton.styleFrom(
                              backgroundColor: const Color(0xFF1A73E8),
                              foregroundColor: Colors.white,
                            ),
                            onPressed: () async {
                              await state.routeToUser(user);
                              onOpenMapTab();
                            },
                            icon: const Icon(Icons.directions, size: 19),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}
