import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/geo_point.dart';
import '../providers/app_state.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static const _speedPresets = [40.0, 80.0, 150.0, 250.0];

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final me = state.currentUser;
    final isSim = state.trackingMode == TrackingMode.simulation;

    return Scaffold(
      appBar: AppBar(title: const Text('Tài khoản & Cài đặt')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (me != null) ...[
            Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 26,
                          backgroundColor: Color(me.avatarColor),
                          child: Text(
                            me.avatarEmoji,
                            style: const TextStyle(fontSize: 26),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                me.displayName,
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                '@${me.username}',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.grey.shade600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: state.logoutAccount,
                          icon: const Icon(Icons.logout, size: 17),
                          label: const Text('Đăng xuất'),
                        ),
                      ],
                    ),
                    const Divider(height: 20),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Ẩn vị trí (Ghost Mode)'),
                      subtitle: const Text(
                        'Ẩn vị trí của bạn với người dùng khác trên bản đồ chung.',
                      ),
                      value: me.isGhostMode,
                      onChanged: (_) => state.toggleGhostMode(),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],

          const Text(
            'Chế độ định vị',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          SegmentedButton<TrackingMode>(
            segments: const [
              ButtonSegment(
                value: TrackingMode.realGps,
                label: Text('Thực tế (GPS)'),
                icon: Icon(Icons.gps_fixed),
              ),
              ButtonSegment(
                value: TrackingMode.simulation,
                label: Text('Chạy thử'),
                icon: Icon(Icons.science_outlined),
              ),
            ],
            selected: {state.trackingMode},
            onSelectionChanged: (set) => state.setTrackingMode(set.first),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              isSim
                  ? 'Chế độ Chạy thử (Demo): Lấy 1 lần GPS thật lúc bắt đầu chuyển sang chế độ này làm điểm xuất phát A, sau đó chỉ mô phỏng di chuyển khi bạn chọn đích B.'
                  : 'Chế độ Thực tế: Luồng GPS cập nhật liên tục thời gian thực mỗi 1 giây theo vị trí & tốc độ thực trên điện thoại.',
              style: const TextStyle(fontSize: 12.5),
            ),
          ),
          if (isSim) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () async {
                await state.recaptureInitialGpsForDemo();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Đã lấy lại vị trí GPS hiện tại làm điểm xuất phát A.',
                      ),
                    ),
                  );
                }
              },
              icon: const Icon(Icons.my_location, size: 18),
              label: const Text('Lấy lại GPS hiện tại làm điểm A'),
            ),
            const SizedBox(height: 14),
            Text(
              'Tốc độ xe chạy thử: ${state.simulatedSpeedKmh.round()} km/h',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            Slider(
              min: 10,
              max: 300,
              divisions: 29,
              value: state.simulatedSpeedKmh.clamp(10, 300),
              label: '${state.simulatedSpeedKmh.round()} km/h',
              onChanged: state.setSimulatedSpeedKmh,
            ),
            Wrap(
              spacing: 8,
              children: _speedPresets.map((speed) {
                final selected = (state.simulatedSpeedKmh - speed).abs() < 5;
                return ChoiceChip(
                  label: Text('${speed.round()} km/h'),
                  selected: selected,
                  onSelected: (_) => state.setSimulatedSpeedKmh(speed),
                );
              }).toList(),
            ),
          ],

          const Divider(height: 28),
          const Text(
            'Tự động lưu vết & Bản đồ',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Tự động lưu vết hành trình'),
            subtitle: const Text(
              'Đi tới đâu tự động ghi vết tới đó và lưu theo từng ngày.',
            ),
            value: state.autoTrackEnabled,
            onChanged: state.setAutoTrackEnabled,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Chế độ ban đêm (Dark Mode)'),
            subtitle: const Text('Giao diện tối và bản đồ ban đêm dịu mắt.'),
            value: state.darkModeEnabled,
            onChanged: state.setDarkMode,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Tự động bám theo vị trí'),
            subtitle: const Text('Camera tự di chuyển theo avatar của bạn.'),
            value: state.followUser,
            onChanged: state.setFollowUser,
          ),

          const Divider(height: 28),
          Text(
            'Khoảng cách tối thiểu ghi điểm lưu vết: ${state.distanceFilterMeters} m',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          Slider(
            min: 1,
            max: 25,
            divisions: 24,
            value: state.distanceFilterMeters.toDouble(),
            label: '${state.distanceFilterMeters} m',
            onChanged: (v) => state.updateDistanceFilter(v.round()),
          ),

          const Divider(height: 28),
          const Text(
            'Quyền & dịch vụ hệ thống',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () async {
              if (state.trackingMode != TrackingMode.realGps) {
                await state.setTrackingMode(TrackingMode.realGps);
              } else {
                await state.refreshLocationAndStream(forceHardwareGps: true);
              }
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Đã bật & đồng bộ GPS realtime của thiết bị.'),
                  ),
                );
              }
            },
            icon: const Icon(Icons.my_location),
            label: const Text('Đồng bộ ngay với GPS thật của máy'),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: state.openSystemLocationSettings,
                  icon: const Icon(Icons.gps_fixed),
                  label: const Text('Cài đặt GPS'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: state.openAppPermissionSettings,
                  icon: const Icon(Icons.security),
                  label: const Text('Quyền vị trí'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
