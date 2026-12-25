import 'package:flutter/material.dart';
import 'package:petrol_pump_alarm/widgets/app_style.dart';
import 'package:petrol_pump_alarm/widgets/common.dart';

/// A white card with a title, used by every part of Settings.
class SettingsCard extends StatelessWidget {
  const SettingsCard({
    required this.title,
    required this.children,
    this.action,
    super.key,
  });

  final String title;
  final Widget? action;
  final List<Widget> children;

  /// Draws a white card with a title, used by every settings group.
  @override
  Widget build(BuildContext context) {
    return WhiteCard(
      child: Column(
        spacing: 10,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(child: Text(title, style: AppText.title)),
              ?action,
            ],
          ),
          ...children,
        ],
      ),
    );
  }
}

/// A line with a switch at the end.
class SwitchRow extends StatelessWidget {
  const SwitchRow({
    required this.title,
    required this.value,
    required this.onChanged,
    this.note,
    super.key,
  });

  final String title;
  final String? note;
  final bool value;
  final ValueChanged<bool>? onChanged;

  /// Draws one line with a switch.
  @override
  Widget build(BuildContext context) {
    final String? text = note;
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(title, style: AppText.body),
      subtitle: text == null ? null : Text(text, style: AppText.small),
      value: value,
      onChanged: onChanged,
    );
  }
}

/// A line with a small drop-down list of numbers.
class ChoiceRow extends StatelessWidget {
  const ChoiceRow({
    required this.title,
    required this.value,
    required this.choices,
    required this.unit,
    required this.onChanged,
    super.key,
  });

  final String title;
  final int value;
  final List<int> choices;
  final String unit;
  final ValueChanged<int> onChanged;

  /// Draws one line with a list to choose from.
  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(child: Text(title, style: AppText.body)),
        DropdownButton<int>(
          value: value,
          underline: const SizedBox.shrink(),
          style: AppText.body.copyWith(fontWeight: FontWeight.w600),
          items: <DropdownMenuItem<int>>[
            for (final int choice in choices)
              DropdownMenuItem<int>(value: choice, child: Text('$choice$unit')),
          ],
          onChanged: (int? picked) {
            if (picked != null) {
              onChanged(picked);
            }
          },
        ),
      ],
    );
  }
}
