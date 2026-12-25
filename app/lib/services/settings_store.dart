import 'package:petrol_pump_alarm/config.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum ConnectionMode { auto, wifiOnly, internetOnly }

/// The settings saved on this phone.
class SettingsStore {
  SettingsStore(this._prefs);

  /// Opens the choices saved on this phone.
  static Future<SettingsStore> load() async {
    return SettingsStore(await SharedPreferences.getInstance());
  }

  final SharedPreferences _prefs;

  /// How the person wants to connect. Auto if they never chose.
  ConnectionMode get mode {
    final String name = _prefs.getString('mode') ?? '';
    return ConnectionMode.values.asNameMap()[name] ?? ConnectionMode.auto;
  }

  /// Saves how the person wants to connect.
  set mode(ConnectionMode value) => _prefs.setString('mode', value.name);

  /// The Central ESP32's local Wi-Fi name or IP address.
  String get centralHost => _prefs.getString('host') ?? defaultCentralHost;

  /// Saves the Central ESP32 address.
  set centralHost(String value) {
    // Accept a pasted web address too, such as http://192.168.1.50/
    final String host = value
        .trim()
        .replaceFirst(RegExp('^https?://'), '')
        .split('/')
        .first;
    _prefs.setString('host', host.isEmpty ? defaultCentralHost : host);
  }

  /// If the app should ask before it sends a stop.
  bool get confirmStop => _prefs.getBool('confirmStop') ?? true;

  /// Saves the ask-before-stop choice.
  set confirmStop(bool value) => _prefs.setBool('confirmStop', value);

  /// The battery percent that gives a low battery warning.
  int get lowBattery => _prefs.getInt('lowBattery') ?? 20;

  /// Saves the low battery percent.
  set lowBattery(int value) => _prefs.setInt('lowBattery', value);

  /// The battery percent that means it is about to die.
  int get urgentBattery => _prefs.getInt('urgentBattery') ?? 10;

  /// Saves the about-to-die percent.
  set urgentBattery(int value) => _prefs.setInt('urgentBattery', value);

  /// Minutes of silence before something counts as offline.
  int get graceMinutes => _prefs.getInt('graceMinutes') ?? 2;

  /// Saves the minutes before offline.
  set graceMinutes(int value) => _prefs.setInt('graceMinutes', value);

  /// Check this part for updates when the app opens. Part names are in
  /// update_service.dart.
  bool autoUpdate(String part) => _prefs.getBool('auto_$part') ?? true;

  /// Saves if one part should be checked for updates.
  void setAutoUpdate(String part, bool value) =>
      _prefs.setBool('auto_$part', value);

  /// Sound files the user added. They stay on this phone.
  List<String> get audioPaths =>
      _prefs.getStringList('audioPaths') ?? const <String>[];

  /// Saves the list of added sounds.
  set audioPaths(List<String> value) =>
      _prefs.setStringList('audioPaths', value);
}
