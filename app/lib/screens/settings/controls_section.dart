import 'package:flutter/material.dart';
import 'package:petrol_pump_alarm/screens/settings/settings_card.dart';
import 'package:petrol_pump_alarm/services/settings_store.dart';
import 'package:petrol_pump_alarm/services/station_controller.dart';
import 'package:petrol_pump_alarm/widgets/common.dart';

/// Warning levels, stop confirmation, and drill mode.
class ControlsSection extends StatefulWidget {
  const ControlsSection({required this.controller, super.key});

  final StationController controller;

  /// Creates the part that redraws the switches after a change.
  @override
  State<ControlsSection> createState() => _ControlsSectionState();
}

class _ControlsSectionState extends State<ControlsSection> {
  bool _sendingDrill = false;

  /// Asks the Central ESP32 to switch drill mode on or off.
  Future<void> _setDrill(bool on) async {
    setState(() => _sendingDrill = true);
    await tryAction(context, () => widget.controller.setDrillMode(on));
    if (mounted) {
      setState(() => _sendingDrill = false);
    }
  }

  /// Saves a choice and uses it at once.
  void _save(VoidCallback change) {
    setState(change);
    widget.controller.settingsChanged();
  }

  /// Draws the battery, offline, stop, and drill choices.
  @override
  Widget build(BuildContext context) {
    final SettingsStore settings = widget.controller.settings;
    return SettingsCard(
      title: 'Alarm Controls',
      children: <Widget>[
        ChoiceRow(
          title: 'Low battery warning',
          value: settings.lowBattery,
          choices: const <int>[20, 25, 30, 40],
          unit: '%',
          onChanged: (int value) => _save(() => settings.lowBattery = value),
        ),
        ChoiceRow(
          title: 'Battery about to die',
          value: settings.urgentBattery,
          choices: const <int>[5, 10, 15],
          unit: '%',
          onChanged: (int value) => _save(() => settings.urgentBattery = value),
        ),
        ChoiceRow(
          title: 'Wait before showing "offline"',
          value: settings.graceMinutes,
          choices: const <int>[1, 2, 5, 10],
          unit: ' min',
          onChanged: (int value) => _save(() => settings.graceMinutes = value),
        ),
        SwitchRow(
          title: 'Confirm Before Stop',
          value: settings.confirmStop,
          onChanged: (bool value) => _save(() => settings.confirmStop = value),
        ),
        SwitchRow(
          title: 'Silent Drill Mode',
          note:
              'Presses are marked as a drill and phones do not ring loudly. '
              'The horns still sound. Turns off after 30 minutes.',
          value: widget.controller.station.drillMode,
          onChanged: _sendingDrill ? null : _setDrill,
        ),
      ],
    );
  }
}
