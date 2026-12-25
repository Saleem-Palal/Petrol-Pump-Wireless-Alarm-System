import 'package:flutter/material.dart';
import 'package:petrol_pump_alarm/models/station_data.dart';
import 'package:petrol_pump_alarm/services/station_controller.dart';
import 'package:petrol_pump_alarm/widgets/app_style.dart';
import 'package:petrol_pump_alarm/widgets/common.dart';

class AlertsScreen extends StatelessWidget {
  const AlertsScreen({required this.controller, super.key});

  final StationController controller;

  /// Draws one card for each problem, worst first.
  @override
  Widget build(BuildContext context) {
    final List<StationAlert> alerts = controller.alerts;
    return Column(
      spacing: 12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const ScreenTitle('System Alerts', note: 'Battery & Link'),
        if (alerts.isEmpty) const EmptyCard('No problems right now.'),
        for (final StationAlert alert in alerts)
          WhiteCard(
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(alert.title, style: AppText.title),
                      const SizedBox(height: 2),
                      Text(alert.detail, style: AppText.small),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Dot(alertColor(alert.level), size: 10),
              ],
            ),
          ),
      ],
    );
  }
}
