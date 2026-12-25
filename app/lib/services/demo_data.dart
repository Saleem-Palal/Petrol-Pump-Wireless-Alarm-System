import 'package:petrol_pump_alarm/config.dart';
import 'package:petrol_pump_alarm/models/station_data.dart';

/// Sample data, so every screen can be tried before the boards are ready.
/// It is shown only when the user turns on "Try with sample data".
class DemoData {
  DemoData() {
    final DateTime now = DateTime.now();
    station = StationInfo(
      buttons: <ButtonInfo>[
        _button(1, 'Office', 88, now.subtract(const Duration(seconds: 10))),
        _button(2, 'Button 2', 19, now.subtract(const Duration(seconds: 15))),
        _button(3, 'Button 3', 74, now),
        _button(4, 'Button 4', 45, now.subtract(const Duration(minutes: 9))),
        _button(5, 'Button 5', 8, now.subtract(const Duration(seconds: 22))),
      ],
      speakers: const <SpeakerInfo>[
        SpeakerInfo(id: 1, online: true, sdOk: true, version: '1.1.0'),
        SpeakerInfo(id: 2, online: true, sdOk: true, version: '1.1.0'),
      ],
      history: <HistoryItem>[
        HistoryItem(
          seq: 1,
          buttonName: 'Office',
          pressedAt: now.subtract(const Duration(hours: 5)),
          stoppedAt: now.subtract(const Duration(hours: 4, minutes: 57)),
          stoppedBy: 'manager@example.com',
        ),
      ],
      centralVersion: '1.1.0',
    );
  }

  late StationInfo station;
  AlarmInfo alarm = const AlarmInfo(seq: 1);

  /// Makes one sample button.
  static ButtonInfo _button(int id, String name, int percent, DateTime seen) {
    return ButtonInfo(
      id: id,
      name: name,
      batteryReported: true,
      batteryPercent: percent,
      lastSeen: seen,
      lastPress: seen,
    );
  }

  /// Acts like a real button press, so people can practise.
  void press(int buttonId) {
    final DateTime now = DateTime.now();
    final String name = station.buttons[buttonId - 1].name;
    alarm = AlarmInfo(
      active: true,
      drill: station.drillMode,
      seq: alarm.seq + 1,
      buttonLabel: name,
      endsAt: now.add(alarmLength),
      speakerPlaying: const <bool>[true, true],
    );
    _change(
      history: <HistoryItem>[
        HistoryItem(
          seq: alarm.seq,
          buttonName: name,
          drill: alarm.drill,
          pressedAt: now,
        ),
        ...station.history,
      ],
    );
  }

  /// Copies what the Central ESP32 does with the same orders.
  void send(String path, Map<String, Object?> body) {
    switch (path) {
      case '/stop':
        alarm = AlarmInfo(seq: alarm.seq);
        _change(
          history: <HistoryItem>[
            for (final HistoryItem item in station.history)
              item.stoppedBy.isNotEmpty
                  ? item
                  : HistoryItem(
                      seq: item.seq,
                      buttonName: item.buttonName,
                      drill: item.drill,
                      pressedAt: item.pressedAt,
                      stoppedAt: DateTime.now(),
                      stoppedBy: '${body['by']}',
                    ),
          ],
        );
      case '/drill':
        _change(drillMode: body['id'] == 1);
      case '/horns':
        _change(volume: readInt(body['volume']));
      case '/buttons/name':
        _rename((int id) => id == body['id'] ? '${body['name']}' : null);
      case '/buttons/reset':
        _rename((int id) => 'Button $id');
    }
  }

  /// Gives the sample buttons new names.
  void _rename(String? Function(int id) newName) {
    _change(
      buttons: <ButtonInfo>[
        for (final ButtonInfo old in station.buttons)
          _button(
            old.id,
            newName(old.id) ?? old.name,
            old.batteryPercent!,
            old.lastSeen!,
          ),
      ],
    );
  }

  /// Replaces only the parts that changed.
  void _change({
    List<ButtonInfo>? buttons,
    List<HistoryItem>? history,
    bool? drillMode,
    int? volume,
  }) {
    station = StationInfo(
      buttons: buttons ?? station.buttons,
      speakers: station.speakers,
      history: history ?? station.history,
      volume: volume ?? station.volume,
      drillMode: drillMode ?? station.drillMode,
      centralVersion: station.centralVersion,
    );
  }
}
