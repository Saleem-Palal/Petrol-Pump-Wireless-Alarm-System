import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:petrol_pump_alarm/services/settings_store.dart';
import 'package:petrol_pump_alarm/services/station_controller.dart';
import 'package:petrol_pump_alarm/services/station_error.dart';
import 'package:petrol_pump_alarm/services/wifi_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pretends to be the Central ESP32.
class FakeCentral {
  bool reachable = true;
  bool active = false;
  int seq = 0;
  int stopStatus = 200;
  final List<(String, Object?)> orders = <(String, Object?)>[];

  Future<http.Response> answer(http.Request request) async {
    if (!reachable) {
      throw http.ClientException('no answer');
    }
    if (request.method == 'POST') {
      orders.add((request.url.path, jsonDecode(request.body)));
      return http.Response('That alarm is no longer sounding.', stopStatus);
    }
    if (request.url.path == '/alarm') {
      return http.Response(
        jsonEncode(<String, Object?>{
          'active': active,
          'seq': seq,
          'buttonLabel': 'Shop',
          'remainingMs': active ? 300000 : 0,
        }),
        200,
      );
    }
    return http.Response('{"buttons":[]}', 200);
  }
}

void main() {
  late FakeCentral central;
  late StationController controller;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    central = FakeCentral();
    controller = StationController(
      settings: await SettingsStore.load(),
      wifi: WifiService(client: MockClient(central.answer)),
    );
  });
  tearDown(() => controller.dispose());

  test('stop sends the alarm number and waits for the Central ESP32', () async {
    central
      ..active = true
      ..seq = 7;
    await controller.pollWifi();
    expect(controller.link, LinkState.directWifi);
    expect(controller.alarmOn, isTrue);

    await controller.stopSiren(7);
    expect(central.orders.single.$1, '/stop');
    expect((central.orders.single.$2! as Map<String, Object?>)['alarmSeq'], 7);
    // Sent, but the horns are still on until the Central ESP32 says so.
    await pumpEventQueue();
    expect(controller.alarmOn, isTrue);
    expect(controller.stopping, isTrue);

    // A second tap must not send again.
    await controller.stopSiren(7);
    expect(central.orders, hasLength(1));

    central.active = false;
    await controller.pollWifi();
    expect(controller.alarmOn, isFalse);
    expect(controller.stopping, isFalse);
  });

  test('a stop for an old alarm is not sent', () async {
    central
      ..active = true
      ..seq = 8;
    await controller.pollWifi();
    await controller.stopSiren(7);
    expect(central.orders, isEmpty);
    expect(controller.stopError, contains('new alarm'));
  });

  test('a new press during a stop unlocks the Stop button', () async {
    central
      ..active = true
      ..seq = 7;
    await controller.pollWifi();
    await controller.stopSiren(7);
    await pumpEventQueue();
    central.seq = 9;
    await controller.pollWifi();
    expect(controller.alarmOn, isTrue);
    expect(controller.stopping, isFalse);
    expect(controller.stopError, contains('new alarm'));
  });

  test('a refused stop shows the reason and unlocks', () async {
    central
      ..active = true
      ..seq = 7
      ..stopStatus = 409;
    await controller.pollWifi();
    await controller.stopSiren(7);
    expect(controller.stopping, isFalse);
    expect(controller.stopError, contains('no longer sounding'));
  });

  test('losing Wi-Fi keeps the alarm on screen and shows offline', () async {
    central
      ..active = true
      ..seq = 7;
    await controller.pollWifi();
    central.reachable = false;
    await controller.pollWifi();
    expect(controller.link, LinkState.directWifi);
    await controller.pollWifi();
    expect(controller.link, LinkState.offline);
    expect(controller.alarmOn, isTrue);
    await controller.stopSiren(7);
    expect(controller.stopping, isFalse);
    expect(controller.stopError, contains('offline'));
  });

  test('orders fail loudly when nothing is connected', () async {
    central.reachable = false;
    await controller.pollWifi();
    await expectLater(controller.setVolume(20), throwsA(isA<StationError>()));
  });

  test('a real alarm replaces sample data', () async {
    controller.setDemo(true);
    await pumpEventQueue();
    expect(controller.demoOn, isTrue);
    central
      ..active = true
      ..seq = 5;
    await controller.pollWifi();
    expect(controller.demoOn, isFalse);
    expect(controller.alarm.seq, 5);
  });

  test('a pasted web address is cleaned', () {
    controller.settings.centralHost = ' http://192.168.1.50/station ';
    expect(controller.settings.centralHost, '192.168.1.50');
    controller.settings.centralHost = '';
    expect(controller.settings.centralHost, 'pump-alarm.local');
  });
}
