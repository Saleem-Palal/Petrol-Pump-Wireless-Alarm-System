import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:petrol_pump_alarm/main.dart';
import 'package:petrol_pump_alarm/services/settings_store.dart';
import 'package:petrol_pump_alarm/services/station_controller.dart';
import 'package:petrol_pump_alarm/services/wifi_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<StationController> open(
    WidgetTester tester, {
    bool demo = false,
    double textScale = 1,
  }) async {
    // A small phone, to catch text that does not fit.
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final StationController controller = StationController(
      settings: await SettingsStore.load(),
      wifi: WifiService(
        client: MockClient((_) => throw http.ClientException('off')),
      ),
    );
    addTearDown(controller.dispose);
    if (demo) {
      controller.setDemo(true);
    }
    await tester.pumpWidget(PumpAlarmApp(controller: controller));
    return controller;
  }

  testWidgets('says so when nothing is connected', (WidgetTester tester) async {
    await open(tester);
    expect(find.text('ESP Offline'), findsOneWidget);
    expect(find.text('Not Connected'), findsOneWidget);
    expect(find.text('Idle • All Clear'), findsNothing);
  });

  for (final double scale in <double>[1, 1.3]) {
    testWidgets('all tabs fit on a small phone, text x$scale', (
      WidgetTester tester,
    ) async {
      await open(tester, demo: true, textScale: scale);
      for (final (String tab, String text) in <(String, String)>[
        ('Nodes', 'Button Nodes & Speakers'),
        ('Alerts', 'System Alerts'),
        ('History', 'Alarm History'),
        ('Settings', 'Button Names'),
        ('Home', 'Active Siren Status'),
      ]) {
        await tester.tap(find.text(tab).last);
        await tester.pump();
        expect(find.text(text), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets('stop asks first, locks, then ends', (WidgetTester tester) async {
    final StationController controller = await open(tester, demo: true);
    controller.demoPress(3);
    await tester.pump();
    expect(find.text('Alarm Active'), findsOneWidget);

    Future<void> tap(String text) async {
      await tester.ensureVisible(find.text(text));
      await tester.tap(find.text(text));
      await tester.pump();
    }

    await tap('Stop Siren');
    expect(controller.alarmOn, isTrue);
    await tap('Confirm Stop');
    expect(find.text('Sending Stop...'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('No Active Alarm'), findsOneWidget);
  });

  testWidgets('a new alarm closes an open stop question', (
    WidgetTester tester,
  ) async {
    final StationController controller = await open(tester, demo: true);
    controller.demoPress(1);
    await tester.pump();
    await tester.ensureVisible(find.text('Stop Siren'));
    await tester.tap(find.text('Stop Siren'));
    await tester.pump();
    expect(find.text('Confirm Stop'), findsOneWidget);
    controller.demoPress(3);
    await tester.pump();
    expect(find.text('Confirm Stop'), findsNothing);
  });

  testWidgets('a drill is clearly marked', (WidgetTester tester) async {
    final StationController controller = await open(tester, demo: true);
    controller.setDrillMode(true);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Drill Ready'), findsOneWidget);
    controller.demoPress(1);
    await tester.pump();
    expect(find.text('Drill Active'), findsOneWidget);
  });
}
