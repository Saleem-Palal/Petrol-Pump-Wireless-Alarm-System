import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:petrol_pump_alarm/models/station_data.dart';
import 'package:petrol_pump_alarm/services/demo_data.dart';
import 'package:petrol_pump_alarm/services/firebase_service.dart';
import 'package:petrol_pump_alarm/services/notification_service.dart';
import 'package:petrol_pump_alarm/services/settings_store.dart';
import 'package:petrol_pump_alarm/services/station_error.dart';
import 'package:petrol_pump_alarm/services/wifi_service.dart';

/// How the phone is talking to the Central ESP32 right now.
enum LinkState { directWifi, internet, offline }

/// The one place all screens read from and send orders through.
///
/// The phone never switches the horns off by itself. It asks the Central
/// ESP32, and shows "stopped" only after the Central ESP32 says so.
class StationController extends ChangeNotifier {
  StationController({required this.settings, WifiService? wifi, this.firebase})
    : _wifi = wifi ?? WifiService();

  final SettingsStore settings;

  /// Null until the app is connected to a Firebase project.
  final FirebaseService? firebase;
  final WifiService _wifi;

  AlarmInfo alarm = const AlarmInfo();
  StationInfo station = StationInfo.empty;
  DemoData? _demo;

  /// The alarm number a stop was sent for. Null when no stop is under way.
  int? _stoppingSeq;
  String? stopError;

  bool _wifiOk = false;
  bool _wasOnline = false;
  bool _polling = false;
  bool _closed = false;
  int _wifiMisses = 0;
  DateTime? _offlineSince;
  Timer? _pollTimer;
  Timer? _clockTimer;
  Timer? _stopTimer;
  final Set<String> _noticed = <String>{};

  /// Starts asking for news every two seconds and keeps the countdown moving.
  void start() {
    firebase?.onChange = _readFirebase;
    firebase?.start();
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) => pollWifi());
    // Moves the countdown and the "seen 10s ago" texts.
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
    unawaited(pollWifi());
  }

  /// Stops all timers when the app closes.
  @override
  void dispose() {
    _closed = true;
    firebase?.onChange = () {};
    _pollTimer?.cancel();
    _clockTimer?.cancel();
    _stopTimer?.cancel();
    super.dispose();
  }

  /// An answer can still arrive after the app has closed this object.
  @override
  void notifyListeners() {
    if (!_closed) {
      super.notifyListeners();
    }
  }

  // ---------------------------- What screens show ----------------------------

  /// True while sample data is on screen.
  bool get demoOn => _demo != null;

  /// True while an alarm is running.
  bool get alarmOn => alarm.isOn(DateTime.now());

  /// True while a stop is on its way.
  bool get stopping => _stoppingSeq != null;

  /// How long to wait before calling something offline.
  Duration get grace => Duration(minutes: settings.graceMinutes);

  /// Works out how the phone reaches the Central ESP32. Wi-Fi comes first.
  LinkState get link {
    if (demoOn) {
      return LinkState.directWifi;
    }
    if (settings.mode != ConnectionMode.internetOnly && _wifiOk) {
      return LinkState.directWifi;
    }
    if (settings.mode != ConnectionMode.wifiOnly &&
        (firebase?.centralOnline(DateTime.now(), grace) ?? false)) {
      return LinkState.internet;
    }
    return LinkState.offline;
  }

  /// Checks one battery against the levels chosen in Settings.
  BatteryLevel batteryOf(ButtonInfo button) => button.battery(
    lowAt: settings.lowBattery,
    urgentAt: settings.urgentBattery,
  );

  /// Everything that needs attention, worst first.
  List<StationAlert> get alerts {
    final DateTime now = DateTime.now();
    final List<StationAlert> list = <StationAlert>[];
    final DateTime? offlineSince = _offlineSince;
    if (offlineSince != null && now.difference(offlineSince) >= grace) {
      list.add(
        StationAlert(
          key: 'central',
          title: 'Central ESP32 is offline',
          detail: 'Check its power, Wi-Fi and your connection.',
          level: AlertLevel.urgent,
          shortNote: 'Offline',
          // No notice on a phone that has not been connected yet.
          notify: _wasOnline,
        ),
      );
    }
    for (final ButtonInfo button in station.buttons) {
      final BatteryLevel level = batteryOf(button);
      final String note = button.batteryPercent == null
          ? 'Charge now'
          : '${button.batteryPercent}% left';
      if (level == BatteryLevel.urgent) {
        list.add(
          StationAlert(
            key: 'button-${button.id}-battery',
            title: '${button.name}: battery about to die',
            detail: 'Charge it now.',
            level: AlertLevel.urgent,
            shortNote: note,
          ),
        );
      } else if (level == BatteryLevel.low) {
        list.add(
          StationAlert(
            key: 'button-${button.id}-battery',
            title: '${button.name}: low battery',
            detail: 'Charge it soon.',
            level: AlertLevel.warning,
            shortNote: note,
          ),
        );
      }
    }
    for (final SpeakerInfo speaker in station.speakers) {
      if (!speaker.ready) {
        list.add(
          StationAlert(
            key: 'speaker-${speaker.id}',
            title: speaker.online
                ? 'Speaker ${speaker.id}: SD card problem'
                : 'Speaker ${speaker.id} is offline',
            detail: speaker.online
                ? 'It cannot play the siren. Check the SD card.'
                : 'Check its power.',
            level: AlertLevel.urgent,
            shortNote: speaker.online ? 'SD card' : 'Offline',
          ),
        );
      }
    }
    for (final ButtonInfo button in station.buttons) {
      if (button.isConnected(now, grace) == false) {
        list.add(
          StationAlert(
            key: 'button-${button.id}-offline',
            title: '${button.name} is offline',
            detail: 'It has stopped checking in.',
            level: AlertLevel.info,
            shortNote: 'Offline',
          ),
        );
      }
    }
    // Sleeping buttons cannot report a problem, so remind people to test them.
    final List<String> untested = <String>[
      for (final ButtonInfo button in station.buttons)
        if (button.lastSeen == null && !testedLately(button)) button.name,
    ];
    if (untested.isNotEmpty && station != StationInfo.empty) {
      list.add(
        StationAlert(
          key: 'untested',
          title: 'Test your buttons',
          detail: 'Not pressed for 30 days: ${untested.join(', ')}',
          level: AlertLevel.info,
          shortNote: '${untested.length} to test',
          notify: false,
        ),
      );
    }
    return list;
  }

  /// True when this button was pressed in the last 30 days.
  bool testedLately(ButtonInfo button) {
    final DateTime? press = button.lastPress;
    return press != null &&
        DateTime.now().difference(press) < const Duration(days: 30);
  }

  // ------------------------------ Orders to send ------------------------------

  /// Asks the Central ESP32 to stop alarm number [seq]. The button stays
  /// locked until the Central ESP32 reports that the alarm is over.
  Future<void> stopSiren(int seq) async {
    if (stopping) {
      return;
    }
    if (!alarmOn || seq != alarm.seq) {
      stopError = 'A new alarm has started. Check it and press Stop again.';
      notifyListeners();
      return;
    }
    _stoppingSeq = seq;
    stopError = null;
    notifyListeners();
    _stopTimer?.cancel();
    _stopTimer = Timer(const Duration(seconds: 15), () {
      _finishStop(
        'No answer from the Central ESP32. The horns may still be on. Try again.',
      );
    });
    try {
      await _send('/stop', <String, Object?>{
        'alarmSeq': seq,
        'by': firebase?.email ?? 'Phone',
      });
    } on StationError catch (error) {
      if (_stoppingSeq == seq) {
        _finishStop(error.message);
      }
    }
    unawaited(pollWifi());
  }

  /// Gives a button a new name. An empty name goes back to the default.
  Future<void> renameButton(int id, String name) =>
      _order('/buttons/name', <String, Object?>{
        'id': id,
        'name': name.trim().isEmpty ? 'Button $id' : name.trim(),
      });

  /// Puts all five default names back.
  Future<void> resetNames() =>
      _order('/buttons/reset', const <String, Object?>{});

  /// Changes how loud the horns are.
  Future<void> setVolume(int volume) =>
      _order('/horns', <String, Object?>{'volume': volume});

  /// Turns drill mode on or off for the whole station.
  Future<void> setDrillMode(bool on) =>
      _order('/drill', <String, Object?>{'id': on ? 1 : 0});

  /// Asks for a short test sound from both horns.
  Future<void> testHorns() => _order('/test', const <String, Object?>{});

  /// Sends an order, then reads the result so the screen is right.
  Future<void> _order(String path, Map<String, Object?> body) async {
    await _send(path, body);
    await pollWifi();
  }

  /// Sends by Wi-Fi when it works, otherwise by internet.
  Future<void> _send(String path, Map<String, Object?> body) async {
    final DemoData? demo = _demo;
    if (demo != null) {
      await Future<void>.delayed(const Duration(milliseconds: 400));
      demo.send(path, body);
      _show(demo.alarm, demo.station);
      return;
    }
    if (link == LinkState.directWifi) {
      try {
        await _wifi.send(settings.centralHost, path, body);
        return;
      } on NoAnswerError {
        // The phone may have just left the Wi-Fi. Try the internet next.
        if (settings.mode == ConnectionMode.wifiOnly) {
          rethrow;
        }
      }
    }
    final FirebaseService? cloud = firebase;
    if (settings.mode == ConnectionMode.wifiOnly ||
        cloud == null ||
        cloud.email == null ||
        !cloud.centralOnline(DateTime.now(), grace)) {
      throw const StationError(
        'The Central ESP32 is offline. The order was not sent.',
      );
    }
    await cloud.send(
      path == '/stop'
          ? <String, Object?>{'action': 'stop', ...body}
          : <String, Object?>{'action': path, 'body': body},
    );
  }

  /// Call after a setting has changed.
  void settingsChanged() {
    _wifiOk = false;
    _wifiMisses = 0;
    _readFirebase();
    unawaited(pollWifi());
  }

  /// Shows or hides the sample data.
  void setDemo(bool on) {
    final DemoData? demo = on ? DemoData() : null;
    _demo = demo;
    _show(demo?.alarm ?? const AlarmInfo(), demo?.station ?? StationInfo.empty);
    settingsChanged();
  }

  /// Presses a pretend button. Works only with sample data.
  void demoPress(int buttonId) {
    final DemoData? demo = _demo;
    if (demo != null) {
      demo.press(buttonId);
      _show(demo.alarm, demo.station);
    }
  }

  // ------------------------------ Incoming news ------------------------------

  /// Asks the Central ESP32 for its status over Wi-Fi.
  Future<void> pollWifi() async {
    if (_closed || _polling || settings.mode == ConnectionMode.internetOnly) {
      return;
    }
    _polling = true;
    final String host = settings.centralHost;
    final AlarmInfo? newAlarm = AlarmInfo.parse(
      await _wifi.read(host, '/alarm'),
      DateTime.now(),
    );
    final StationInfo? newStation = newAlarm == null
        ? null
        : StationInfo.parse(await _wifi.read(host, '/station'));
    _polling = false;
    if (_closed ||
        settings.mode == ConnectionMode.internetOnly ||
        host != settings.centralHost) {
      return;
    }
    if (newAlarm == null) {
      // One lost answer is normal. Two in a row means the link is down.
      _wifiMisses++;
      if (_wifiMisses >= 2 && _wifiOk) {
        _wifiOk = false;
        _readFirebase();
      }
      return;
    }
    _wifiMisses = 0;
    _wifiOk = true;
    _showReal(newAlarm, newStation);
  }

  /// Uses the internet data, but only when Wi-Fi is not working.
  void _readFirebase() {
    final FirebaseService? cloud = firebase;
    if (cloud == null || link != LinkState.internet) {
      _refresh();
      return;
    }
    _showReal(
      AlarmInfo.parse(
        cloud.alarm,
        DateTime.now(),
        serverOffsetMs: cloud.serverOffsetMs,
      ),
      StationInfo.parse(cloud.station),
    );
  }

  /// Shows real data. A real alarm closes the sample data.
  void _showReal(AlarmInfo? newAlarm, StationInfo? newStation) {
    if (demoOn) {
      // A real alarm always wins over sample data.
      if (newAlarm == null || !newAlarm.isOn(DateTime.now())) {
        return;
      }
      _demo = null;
    }
    _show(newAlarm ?? alarm, newStation ?? station);
  }

  /// Puts new data on screen, and rings or goes quiet to match it.
  void _show(AlarmInfo newAlarm, StationInfo newStation) {
    alarm = newAlarm;
    station = newStation;
    if (alarmOn) {
      unawaited(
        NotificationService.ring(
          alarm.seq,
          alarm.buttonLabel,
          drill: alarm.drill,
        ),
      );
    } else {
      unawaited(NotificationService.stopRing());
    }
    _refresh();
  }

  /// Checks if a stop has finished and if anything went offline, then redraws.
  void _refresh() {
    if (_stoppingSeq != null) {
      if (!alarmOn) {
        _finishStop(null);
      } else if (alarm.seq != _stoppingSeq) {
        _finishStop('A new alarm has started. Press Stop again to stop it.');
      }
    }
    if (stopError != null && !alarmOn) {
      stopError = null;
    }
    if (link == LinkState.offline) {
      _offlineSince ??= DateTime.now();
    } else {
      _offlineSince = null;
      _wasOnline = true;
    }
    _sendNotices();
    notifyListeners();
  }

  /// Unlocks the Stop button and keeps the reason if the stop failed.
  void _finishStop(String? error) {
    _stopTimer?.cancel();
    _stoppingSeq = null;
    stopError = error;
    notifyListeners();
  }

  /// Shows a quiet notice the first time a problem appears.
  void _sendNotices() {
    if (demoOn) {
      return;
    }
    final Set<String> now = <String>{};
    for (final StationAlert alert in alerts) {
      if (!alert.notify) {
        continue;
      }
      now.add(alert.key);
      if (!_noticed.contains(alert.key)) {
        unawaited(
          NotificationService.notice(alert.key, alert.title, alert.detail),
        );
      }
    }
    _noticed
      ..clear()
      ..addAll(now);
  }
}
