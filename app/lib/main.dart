import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:petrol_pump_alarm/firebase_options.dart';
import 'package:petrol_pump_alarm/models/station_data.dart';
import 'package:petrol_pump_alarm/screens/alerts/alerts_screen.dart';
import 'package:petrol_pump_alarm/screens/history/history_screen.dart';
import 'package:petrol_pump_alarm/screens/home/home_screen.dart';
import 'package:petrol_pump_alarm/screens/nodes/nodes_screen.dart';
import 'package:petrol_pump_alarm/screens/settings/settings_screen.dart';
import 'package:petrol_pump_alarm/services/firebase_service.dart';
import 'package:petrol_pump_alarm/services/notification_service.dart';
import 'package:petrol_pump_alarm/services/settings_store.dart';
import 'package:petrol_pump_alarm/services/station_controller.dart';
import 'package:petrol_pump_alarm/services/update_service.dart';
import 'package:petrol_pump_alarm/widgets/app_style.dart';
import 'package:petrol_pump_alarm/widgets/bottom_bar.dart';
import 'package:petrol_pump_alarm/widgets/header_bar.dart';

/// Android runs this when a push arrives and the app is closed.
@pragma('vm:entry-point')
Future<void> onBackgroundPush(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.start();
  await NotificationService.handlePush(message);
}

/// Starts the app. Alerts and Firebase are optional, so a problem there never
/// blocks the Wi-Fi link.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await NotificationService.start();
  } catch (error) {
    debugPrint('Notifications are not ready: $error');
  }
  // Direct Wi-Fi works without Firebase. Run `flutterfire configure` to turn
  // on the internet link and push alerts.
  FirebaseService? firebase;
  if (DefaultFirebaseOptions.isConfigured) {
    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
      FirebaseMessaging.onBackgroundMessage(onBackgroundPush);
      firebase = FirebaseService();
    } catch (error) {
      debugPrint('Firebase did not start: $error');
    }
  }
  final StationController controller = StationController(
    settings: await SettingsStore.load(),
    firebase: firebase,
  );
  controller.start();
  runApp(PumpAlarmApp(controller: controller));
  await NotificationService.askPermission();
}

class PumpAlarmApp extends StatelessWidget {
  const PumpAlarmApp({required this.controller, super.key});

  final StationController controller;

  /// Sets the app's name, colors, and first page.
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Petrol Pump Alarm',
      theme: buildAppTheme(),
      home: MainPage(controller: controller),
    );
  }
}

/// The header, the open screen, and the bottom bar.
class MainPage extends StatefulWidget {
  const MainPage({required this.controller, super.key});

  final StationController controller;

  /// Creates the part that remembers which tab is open.
  @override
  State<MainPage> createState() => _MainPageState();
}

class _MainPageState extends State<MainPage> {
  static const int _homeTab = 0;
  static const int _alertsTab = 2;

  int _tab = _homeTab;
  int _shownAlarm = 0;

  /// Starts watching for new alarms and checks for updates once.
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_openHomeOnAlarm);
    _checkUpdates();
  }

  /// Stops watching when the page closes.
  @override
  void dispose() {
    widget.controller.removeListener(_openHomeOnAlarm);
    super.dispose();
  }

  /// Every new alarm opens Home once, so Stop Siren is right there.
  void _openHomeOnAlarm() {
    final AlarmInfo alarm = widget.controller.alarm;
    if (widget.controller.alarmOn && alarm.seq != _shownAlarm) {
      _shownAlarm = alarm.seq;
      setState(() => _tab = _homeTab);
    }
  }

  /// Says so when a part with its update switch on has a new version.
  Future<void> _checkUpdates() async {
    try {
      final Map<String, NewestVersion> newest = await UpdateService().check();
      final String app = (await PackageInfo.fromPlatform()).version;
      // Give the Central ESP32 time to report the board versions.
      await Future<void>.delayed(const Duration(seconds: 10));
      final StationController controller = widget.controller;
      final List<String> ready = <String>[
        for (final MapEntry<String, NewestVersion> part in newest.entries)
          if (controller.settings.autoUpdate(part.key))
            if (installedVersion(part.key, app, controller.station)
                case final String installed
                when installed.isNotEmpty &&
                    isNewer(part.value.version, installed))
              updateParts[part.key]!,
      ];
      if (mounted && ready.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'New version for: ${ready.join(', ')}. See Settings.',
            ),
          ),
        );
      }
    } catch (_) {
      // No update link or no internet. Settings shows the reason when asked.
    }
  }

  /// Draws the header, the open screen, and the bottom bar.
  @override
  Widget build(BuildContext context) {
    final StationController controller = widget.controller;
    return ListenableBuilder(
      listenable: controller,
      builder: (BuildContext context, _) {
        return Scaffold(
          body: SafeArea(
            child: Column(
              children: <Widget>[
                HeaderBar(link: controller.link),
                Expanded(
                  child: SingleChildScrollView(
                    key: ValueKey<int>(_tab),
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    child: _screen(controller),
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: BottomBar(
            selected: _tab,
            onSelect: (int tab) => setState(() => _tab = tab),
          ),
        );
      },
    );
  }

  /// Picks the screen that belongs to the open tab.
  Widget _screen(StationController controller) => switch (_tab) {
    _homeTab => HomeScreen(
      controller: controller,
      openAlerts: () => setState(() => _tab = _alertsTab),
    ),
    1 => NodesScreen(controller: controller),
    _alertsTab => AlertsScreen(controller: controller),
    3 => HistoryScreen(controller: controller),
    _ => SettingsScreen(controller: controller),
  };
}
