import 'package:flutter/material.dart';
import 'package:petrol_pump_alarm/models/station_data.dart';
import 'package:petrol_pump_alarm/services/station_controller.dart';
import 'package:petrol_pump_alarm/widgets/app_style.dart';
import 'package:petrol_pump_alarm/widgets/common.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({required this.controller, super.key});

  final StationController controller;

  /// Draws the last button presses.
  @override
  Widget build(BuildContext context) {
    final List<HistoryItem> history = controller.station.history;
    return Column(
      spacing: 12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const ScreenTitle('Alarm History', note: 'Last 16 presses'),
        if (history.isEmpty) const EmptyCard('No alarms yet.'),
        for (final HistoryItem item in history) _HistoryCard(item: item),
      ],
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.item});

  final HistoryItem item;

  /// Draws one press: who, when, and how it ended.
  @override
  Widget build(BuildContext context) {
    final DateTime? pressed = item.pressedAt;
    return WhiteCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(
                'seq #${item.seq}',
                style: AppText.small.copyWith(fontFamily: 'monospace'),
              ),
              // The Central ESP32 learns the time from the internet.
              Text(
                pressed == null ? 'Time not known' : dateText(pressed),
                style: AppText.small,
              ),
            ],
          ),
          Text(
            '${item.buttonName} started ${item.drill ? 'a drill' : 'the alarm'}',
            style: AppText.title,
          ),
          Text(_ending(), style: AppText.small),
        ],
      ),
    );
  }

  /// Says in words how this alarm ended.
  String _ending() {
    if (item.stoppedBy.isEmpty) {
      return 'Still sounding';
    }
    final DateTime? stopped = item.stoppedAt;
    final String at = stopped == null ? '' : ' at ${clockText(stopped)}';
    return switch (item.stoppedBy) {
      'five-minute timer' => 'Stopped by the 5-minute timer$at',
      'power loss' => 'Central ESP32 lost power during this alarm',
      _ => 'Stopped by ${item.stoppedBy}$at',
    };
  }
}
