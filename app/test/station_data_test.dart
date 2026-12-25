import 'package:flutter_test/flutter_test.dart';
import 'package:petrol_pump_alarm/models/station_data.dart';
import 'package:petrol_pump_alarm/services/update_service.dart';

void main() {
  final DateTime now = DateTime(2026, 1, 1, 12);

  test('Direct Wi-Fi uses the time left, so no internet clock is needed', () {
    final AlarmInfo? alarm = AlarmInfo.parse(<String, Object?>{
      'active': true,
      'seq': 42,
      'buttonLabel': 'Shop',
      'remainingMs': 60000,
      'endsAt': 0,
      'speaker1Ok': true,
    }, now);
    expect(alarm!.seq, 42);
    expect(alarm.endsAt, now.add(const Duration(minutes: 1)));
    expect(alarm.speakerPlaying, <bool>[true, false]);
  });

  test('Firebase time is corrected for a wrong phone clock', () {
    final int realEnd = now.millisecondsSinceEpoch + 90000;
    final AlarmInfo? alarm = AlarmInfo.parse(
      <String, Object?>{'active': true, 'seq': 1, 'endsAt': realEnd.toDouble()},
      now,
      serverOffsetMs: 30000,
    );
    expect(alarm!.endsAt, now.add(const Duration(minutes: 1)));
  });

  test('an alarm is over when its 5 minutes are over', () {
    final AlarmInfo alarm = AlarmInfo(active: true, endsAt: now);
    expect(alarm.isOn(now.subtract(const Duration(seconds: 1))), isTrue);
    expect(alarm.isOn(now), isFalse);
    expect(const AlarmInfo(active: true).isOn(now), isTrue);
  });

  test('broken data is refused, not read as "no alarm"', () {
    expect(AlarmInfo.parse(null, now), isNull);
    expect(AlarmInfo.parse(<String, Object?>{'seq': 1}, now), isNull);
    expect(StationInfo.parse('nope'), isNull);
  });

  test('battery warning levels', () {
    BatteryLevel level(ButtonInfo b) => b.battery(lowAt: 20, urgentAt: 10);
    ButtonInfo at(int percent) =>
        ButtonInfo(id: 1, name: 'A', batteryPercent: percent);
    expect(level(at(21)), BatteryLevel.ok);
    expect(level(at(20)), BatteryLevel.low);
    expect(level(at(10)), BatteryLevel.urgent);
    expect(
      level(const ButtonInfo(id: 1, name: 'A', batteryLow: true)),
      BatteryLevel.urgent,
    );
    expect(level(const ButtonInfo(id: 1, name: 'A')), BatteryLevel.unknown);
  });

  test('version numbers are compared as numbers', () {
    expect(isNewer('1.10.0', '1.9.0'), isTrue);
    expect(isNewer('1.1.0', '1.1.0'), isFalse);
    expect(isNewer('1.0.9', '1.1.0'), isFalse);
  });
}
