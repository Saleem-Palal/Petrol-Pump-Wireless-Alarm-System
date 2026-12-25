import 'package:flutter/material.dart';
import 'package:petrol_pump_alarm/screens/settings/settings_card.dart';
import 'package:petrol_pump_alarm/services/settings_store.dart';
import 'package:petrol_pump_alarm/services/station_controller.dart';
import 'package:petrol_pump_alarm/widgets/app_style.dart';
import 'package:petrol_pump_alarm/widgets/common.dart';

/// Choose Wi-Fi or internet, and the Central ESP32's Wi-Fi address.
class ConnectionSection extends StatefulWidget {
  const ConnectionSection({required this.controller, super.key});

  final StationController controller;

  /// Creates the part that remembers the typed address.
  @override
  State<ConnectionSection> createState() => _ConnectionSectionState();
}

class _ConnectionSectionState extends State<ConnectionSection> {
  late final TextEditingController _host = TextEditingController(
    text: widget.controller.settings.centralHost,
  );

  /// Clears the typed text when the screen closes.
  @override
  void dispose() {
    _host.dispose();
    super.dispose();
  }

  /// Saves the Central ESP32 address and tries it right away.
  void _saveHost() {
    FocusScope.of(context).unfocus();
    widget.controller.settings.centralHost = _host.text;
    _host.text = widget.controller.settings.centralHost;
    widget.controller.settingsChanged();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Address saved.')));
  }

  /// Draws the connection choice, the address, and the sample switch.
  @override
  Widget build(BuildContext context) {
    final StationController controller = widget.controller;
    return SettingsCard(
      title: 'Connection',
      children: <Widget>[
        SegmentedButton<ConnectionMode>(
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
            selectedBackgroundColor: AppColors.ink,
            selectedForegroundColor: Colors.white,
            textStyle: const TextStyle(fontSize: 12),
          ),
          segments: const <ButtonSegment<ConnectionMode>>[
            ButtonSegment<ConnectionMode>(
              value: ConnectionMode.auto,
              label: Text('Auto'),
            ),
            ButtonSegment<ConnectionMode>(
              value: ConnectionMode.wifiOnly,
              label: Text('Direct Wi-Fi Only'),
            ),
            ButtonSegment<ConnectionMode>(
              value: ConnectionMode.internetOnly,
              label: Text('Internet Only'),
            ),
          ],
          selected: <ConnectionMode>{controller.settings.mode},
          onSelectionChanged: (Set<ConnectionMode> picked) {
            controller.settings.mode = picked.first;
            controller.settingsChanged();
          },
        ),
        const Text(
          'Auto tries the station Wi-Fi first, then the internet.',
          style: AppText.small,
        ),
        Row(
          spacing: 8,
          children: <Widget>[
            Expanded(
              child: TextField(
                controller: _host,
                keyboardType: TextInputType.url,
                autocorrect: false,
                onSubmitted: (_) => _saveHost(),
                decoration: const InputDecoration(
                  labelText: 'Central ESP32 Wi-Fi address',
                ),
              ),
            ),
            FilledButton(onPressed: _saveHost, child: const Text('Save')),
          ],
        ),
        const Text(
          'If the name does not work, type the IP address, such as 192.168.1.50.',
          style: AppText.small,
        ),
        SwitchRow(
          title: 'Try with sample data',
          note: 'Shows made-up data. Turns off when the app closes.',
          value: controller.demoOn,
          onChanged: controller.setDemo,
        ),
        if (controller.demoOn)
          const Pill(
            'Sample data is on',
            color: AppColors.red,
            fill: AppColors.orangeSoft,
          ),
      ],
    );
  }
}
