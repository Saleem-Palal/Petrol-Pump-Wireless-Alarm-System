import 'package:flutter/material.dart';
import 'package:petrol_pump_alarm/models/station_data.dart';
import 'package:petrol_pump_alarm/services/station_controller.dart';
import 'package:petrol_pump_alarm/widgets/app_style.dart';
import 'package:petrol_pump_alarm/widgets/common.dart';

class NodesScreen extends StatelessWidget {
  const NodesScreen({required this.controller, super.key});

  final StationController controller;

  /// Draws all five buttons and both speakers.
  @override
  Widget build(BuildContext context) {
    final StationInfo station = controller.station;
    final bool sleeping = station.buttons.any(
      (ButtonInfo b) => b.lastSeen == null,
    );
    return Column(
      spacing: 12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const ScreenTitle(
          'Button Nodes & Speakers',
          note: 'Defaults: Button 1–5',
        ),
        for (final ButtonInfo button in station.buttons)
          _ButtonCard(button: button, controller: controller),
        Row(
          spacing: 12,
          children: <Widget>[
            for (int id = 1; id <= 2; id++) Expanded(child: _speakerCard(id)),
          ],
        ),
        if (sleeping)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              'Buttons sleep to save battery. They send their battery state '
              'only when pressed, so test each one every month.',
              style: AppText.small,
            ),
          ),
      ],
    );
  }

  /// Shows if one speaker is ready to sound.
  Widget _speakerCard(int id) {
    final SpeakerInfo? speaker = controller.station.speakers
        .where((SpeakerInfo s) => s.id == id)
        .firstOrNull;
    final (String text, Color color) = switch (speaker) {
      null => ('Unknown', AppColors.muted),
      SpeakerInfo(online: false) => ('Offline', AppColors.red),
      SpeakerInfo(sdOk: false) => ('Online • SD problem', AppColors.red),
      _ => ('Ready • SD OK', AppColors.green),
    };
    return WhiteCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('Speaker $id', style: AppText.small),
          const SizedBox(height: 4),
          Text(
            text,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _ButtonCard extends StatelessWidget {
  const _ButtonCard({required this.button, required this.controller});

  final ButtonInfo button;
  final StationController controller;

  /// Draws one button with its state and battery.
  @override
  Widget build(BuildContext context) {
    final BatteryLevel level = controller.batteryOf(button);
    final int? percent = button.batteryPercent;
    final Color color = switch (level) {
      BatteryLevel.urgent => AppColors.red,
      BatteryLevel.low => AppColors.orange,
      _ => AppColors.ink,
    };
    return WhiteCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(button.name, style: AppText.title),
                    Text(
                      _note(level),
                      style: level == BatteryLevel.urgent
                          ? AppText.small.copyWith(
                              color: AppColors.red,
                              fontWeight: FontWeight.w600,
                            )
                          : AppText.small,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _statusPill(),
            ],
          ),
          if (percent != null)
            Row(
              children: <Widget>[
                Expanded(child: ThinBar(percent / 100, color: color)),
                SizedBox(
                  width: 48,
                  child: Text(
                    '$percent%',
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            )
          else
            Text(switch (level) {
              BatteryLevel.urgent => 'Battery: charge now',
              BatteryLevel.unknown => 'Battery: known after the first press',
              _ => 'Battery: OK at the last press',
            }, style: AppText.body.copyWith(color: color)),
        ],
      ),
    );
  }

  /// Picks the most useful line to show under the button's name.
  String _note(BatteryLevel level) {
    if (level == BatteryLevel.urgent) {
      return 'Battery about to die';
    }
    if (level == BatteryLevel.low) {
      return 'Low battery warning';
    }
    final DateTime? seen = button.lastSeen;
    if (seen != null) {
      return 'Seen ${timeAgo(seen)}';
    }
    final DateTime? press = button.lastPress;
    return press == null ? 'Not pressed yet' : 'Last press ${timeAgo(press)}';
  }

  /// Draws the small label with the button's state.
  Widget _statusPill() {
    final bool? connected = button.isConnected(
      DateTime.now(),
      controller.grace,
    );
    if (connected == true) {
      return const Pill(
        'Connected',
        color: AppColors.green,
        fill: AppColors.greenSoft,
      );
    }
    return Pill(
      connected == false
          ? 'Offline'
          : button.lastPress == null
          ? 'Not tested'
          : 'Sleeping',
      color: AppColors.muted,
      fill: AppColors.background,
    );
  }
}
