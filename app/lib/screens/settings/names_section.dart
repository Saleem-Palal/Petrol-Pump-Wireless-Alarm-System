import 'package:flutter/material.dart';
import 'package:petrol_pump_alarm/models/station_data.dart';
import 'package:petrol_pump_alarm/screens/settings/settings_card.dart';
import 'package:petrol_pump_alarm/services/station_controller.dart';
import 'package:petrol_pump_alarm/widgets/app_style.dart';
import 'package:petrol_pump_alarm/widgets/common.dart';

/// Tap a name to change it. The Central ESP32 saves it for all phones.
class NamesSection extends StatelessWidget {
  const NamesSection({required this.controller, super.key});

  final StationController controller;

  /// Asks for a new name and sends it to the Central ESP32.
  Future<void> _rename(BuildContext context, ButtonInfo button) async {
    final String? name = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(button: button),
    );
    if (name != null && context.mounted) {
      await tryAction(
        context,
        () => controller.renameButton(button.id, name),
        done: 'Name sent.',
      );
    }
  }

  /// Draws the five names and Reset Default.
  @override
  Widget build(BuildContext context) {
    return SettingsCard(
      title: 'Button Names',
      action: TextButton(
        onPressed: () =>
            tryAction(context, controller.resetNames, done: 'Names reset.'),
        child: const Text('Reset Default'),
      ),
      children: <Widget>[
        for (final ButtonInfo button in controller.station.buttons)
          ListTile(
            dense: true,
            tileColor: AppColors.background,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            leading: Text('#${button.id}', style: AppText.small),
            title: Text(button.name, style: AppText.body),
            trailing: const Icon(Icons.edit_outlined, size: 18),
            onTap: () => _rename(context, button),
          ),
      ],
    );
  }
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.button});

  final ButtonInfo button;

  /// Creates the part that remembers the typed name.
  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.button.name,
  );

  /// Clears the typed text when the box closes.
  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// Draws the box where the new name is typed.
  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Name for Button ${widget.button.id}'),
      content: TextField(
        controller: _name,
        autofocus: true,
        // The Central ESP32 has room for 23 letters.
        maxLength: 23,
        onSubmitted: (String text) => Navigator.pop(context, text),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _name.text),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
