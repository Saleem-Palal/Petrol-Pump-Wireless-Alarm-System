import 'package:flutter/material.dart';
import 'package:petrol_pump_alarm/screens/settings/account_section.dart';
import 'package:petrol_pump_alarm/screens/settings/audio_section.dart';
import 'package:petrol_pump_alarm/screens/settings/connection_section.dart';
import 'package:petrol_pump_alarm/screens/settings/controls_section.dart';
import 'package:petrol_pump_alarm/screens/settings/names_section.dart';
import 'package:petrol_pump_alarm/screens/settings/update_section.dart';
import 'package:petrol_pump_alarm/services/station_controller.dart';

/// Each card is in its own small file in this folder.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({required this.controller, super.key});

  final StationController controller;

  /// Draws all settings groups in order.
  @override
  Widget build(BuildContext context) {
    return Column(
      spacing: 14,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ConnectionSection(controller: controller),
        AccountSection(controller: controller),
        NamesSection(controller: controller),
        AudioSection(controller: controller),
        UpdateSection(controller: controller),
        ControlsSection(controller: controller),
      ],
    );
  }
}
