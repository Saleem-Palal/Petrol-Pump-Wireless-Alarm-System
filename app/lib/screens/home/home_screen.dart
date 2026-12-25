import 'package:flutter/material.dart';
import 'package:petrol_pump_alarm/models/station_data.dart';
import 'package:petrol_pump_alarm/screens/home/alarm_card.dart';
import 'package:petrol_pump_alarm/services/station_controller.dart';
import 'package:petrol_pump_alarm/widgets/app_style.dart';
import 'package:petrol_pump_alarm/widgets/common.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    required this.controller,
    required this.openAlerts,
    super.key,
  });

  final StationController controller;
  final VoidCallback openAlerts;

  /// Draws the Home screen from top to bottom.
  @override
  Widget build(BuildContext context) {
    return Column(
      spacing: 14,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (controller.demoOn) _DemoBar(controller: controller),
        if (controller.link == LinkState.offline)
          const _OfflineNote()
        else if (controller.station.drillMode)
          const _DrillNote(),
        AlarmCard(controller: controller),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: <Widget>[
              Expanded(child: _buttonsCard()),
              Expanded(child: _batteryCard()),
            ],
          ),
        ),
        _AlertsCard(alerts: controller.alerts, onTap: openAlerts),
      ],
    );
  }

  /// Shows how many of the five buttons are fine.
  Widget _buttonsCard() {
    final List<ButtonInfo> buttons = controller.station.buttons;
    final DateTime now = DateTime.now();
    // Sleeping buttons are never "online", so count the tested ones instead.
    final bool checksIn = buttons.any((ButtonInfo b) => b.lastSeen != null);
    final int good = buttons
        .where(
          (ButtonInfo b) =>
              b.isConnected(now, controller.grace) ??
              controller.testedLately(b),
        )
        .length;
    return WhiteCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            checksIn ? 'Buttons Online' : 'Buttons Tested (30 days)',
            style: AppText.small,
          ),
          const SizedBox(height: 4),
          Text(
            '$good / ${buttons.length}',
            style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          ThinBar(buttons.isEmpty ? 0 : good / buttons.length),
        ],
      ),
    );
  }

  /// Shows how many buttons need charging.
  Widget _batteryCard() {
    final List<ButtonInfo> buttons = controller.station.buttons;
    final int low = buttons.where((ButtonInfo b) {
      final BatteryLevel level = controller.batteryOf(b);
      return level == BatteryLevel.low || level == BatteryLevel.urgent;
    }).length;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.orange,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            'Low Battery',
            style: TextStyle(fontSize: 12, color: Colors.white),
          ),
          const SizedBox(height: 4),
          Text(
            '$low',
            style: const TextStyle(
              fontSize: 25,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          const Spacer(),
          const SizedBox(height: 10),
          ThinBar(
            buttons.isEmpty ? 0 : low / buttons.length,
            color: Colors.white,
            fill: Colors.white30,
          ),
        ],
      ),
    );
  }
}

class _OfflineNote extends StatelessWidget {
  const _OfflineNote();

  /// Tells people that the data on screen may be old.
  @override
  Widget build(BuildContext context) {
    return const WhiteCard(
      child: Text(
        'This phone cannot reach the Central ESP32. What you see may be old. '
        'Join the station Wi-Fi, or sign in under Settings to use the internet.',
        style: AppText.body,
      ),
    );
  }
}

class _DrillNote extends StatelessWidget {
  const _DrillNote();

  /// Reminds people that drill mode is on.
  @override
  Widget build(BuildContext context) {
    return const WhiteCard(
      child: Text(
        'Drill mode is on. Phones do not ring loudly, but the horns still sound.',
        style: AppText.body,
      ),
    );
  }
}

/// Shown only with sample data, so nobody takes it for the real station.
class _DemoBar extends StatelessWidget {
  const _DemoBar({required this.controller});

  final StationController controller;

  /// Draws the sample data warning and its practice buttons.
  @override
  Widget build(BuildContext context) {
    return WhiteCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            'SAMPLE DATA. This is not your real station.',
            style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.red),
          ),
          Wrap(
            spacing: 4,
            children: <Widget>[
              TextButton(
                onPressed: () => controller.demoPress(1),
                child: const Text('Press Button 1'),
              ),
              TextButton(
                onPressed: () => controller.demoPress(3),
                child: const Text('Press Button 3'),
              ),
              TextButton(
                onPressed: () => controller.setDemo(false),
                child: const Text('Close sample'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AlertsCard extends StatelessWidget {
  const _AlertsCard({required this.alerts, required this.onTap});

  final List<StationAlert> alerts;
  final VoidCallback onTap;

  /// Draws the first few alerts. A tap opens the full list.
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: WhiteCard(
        child: Column(
          spacing: 12,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Expanded(child: Text('Alerts', style: AppText.title)),
                if (alerts.isNotEmpty)
                  CircleAvatar(
                    radius: 13,
                    backgroundColor: AppColors.orange,
                    child: Text(
                      '${alerts.length}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
              ],
            ),
            if (alerts.isEmpty)
              const Text('No problems.', style: AppText.small),
            for (final StationAlert alert in alerts.take(3))
              Row(
                children: <Widget>[
                  Dot(alertColor(alert.level)),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      alert.title,
                      style: AppText.body.copyWith(fontWeight: FontWeight.w500),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    alert.shortNote,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: alert.level == AlertLevel.info
                          ? AppColors.muted
                          : alertColor(alert.level),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
