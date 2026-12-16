import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'providers/app_state.dart';
import 'screens/auth_screen.dart';
import 'screens/home_screen.dart';
import 'screens/people_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/tracks_history_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Supabase.initialize(
      url: 'https://smckdrziialkiyfmwmws.supabase.co',
      publishableKey: 'sb_publishable_ng5lLyOEcq2V6jftxFTDVQ_HQ9ek3gt',
      debug: false,
    );
  } catch (_) {}
  runApp(const SmartRouteTrackerApp());
}

class SmartRouteTrackerApp extends StatelessWidget {
  const SmartRouteTrackerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => AppState()..initialize(),
      child: Selector<AppState, bool>(
        selector: (_, s) => s.darkModeEnabled,
        builder: (_, darkMode, _) => MaterialApp(
          title: 'Bản đồ Live & Dẫn đường',
          debugShowCheckedModeBanner: false,
          themeMode: darkMode ? ThemeMode.dark : ThemeMode.light,
          theme: ThemeData(
            colorSchemeSeed: const Color(0xFF1A73E8),
            brightness: Brightness.light,
            useMaterial3: true,
          ),
          darkTheme: ThemeData(
            colorSchemeSeed: const Color(0xFF1A73E8),
            brightness: Brightness.dark,
            useMaterial3: true,
          ),
          home: const _RootGate(),
        ),
      ),
    );
  }
}

class _RootGate extends StatelessWidget {
  const _RootGate();

  @override
  Widget build(BuildContext context) {
    final ready = context.select<AppState, bool>((s) => s.isAuthReady);
    final loggedIn = context.select<AppState, bool>((s) => s.isLoggedIn);

    if (!ready) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    return loggedIn ? const MainShell() : const AuthScreen();
  }
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> with WidgetsBindingObserver {
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      context.read<AppState>().onAppResumed();
    }
  }

  @override
  Widget build(BuildContext context) {
    final peopleCount = context.select<AppState, int>(
      (s) => s.otherUsers.length,
    );
    final savedCount = context.select<AppState, int>(
      (s) => s.savedTracks.length + s.savedPlaces.length,
    );
    final isNavigating = context.select<AppState, bool>((s) => s.isNavigating);

    return Scaffold(
      body: IndexedStack(
        index: _tabIndex,
        children: [
          const HomeScreen(),
          _tabIndex == 1
              ? PeopleScreen(
                  onOpenMapTab: () => setState(() => _tabIndex = 0),
                )
              : const SizedBox.shrink(),
          _tabIndex == 2
              ? TracksHistoryScreen(
                  onOpenMapTab: () => setState(() => _tabIndex = 0),
                )
              : const SizedBox.shrink(),
          _tabIndex == 3
              ? const SettingsScreen()
              : const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: isNavigating
          ? null
          : NavigationBar(
              selectedIndex: _tabIndex,
              onDestinationSelected: (i) => setState(() => _tabIndex = i),
              destinations: [
                const NavigationDestination(
                  icon: Icon(Icons.map_outlined),
                  selectedIcon: Icon(Icons.map),
                  label: 'Bản đồ',
                ),
                NavigationDestination(
                  icon: Badge(
                    isLabelVisible: peopleCount > 0,
                    label: Text('$peopleCount'),
                    child: const Icon(Icons.people_outline),
                  ),
                  selectedIcon: const Icon(Icons.people),
                  label: 'Mọi người',
                ),
                NavigationDestination(
                  icon: Badge(
                    isLabelVisible: savedCount > 0,
                    label: Text('$savedCount'),
                    child: const Icon(Icons.bookmark_border),
                  ),
                  selectedIcon: const Icon(Icons.bookmark),
                  label: 'Đã lưu',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.tune_outlined),
                  selectedIcon: Icon(Icons.tune),
                  label: 'Cài đặt',
                ),
              ],
            ),
    );
  }
}
