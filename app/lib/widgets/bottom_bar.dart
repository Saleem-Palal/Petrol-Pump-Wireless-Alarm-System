import 'package:flutter/material.dart';
import 'package:petrol_pump_alarm/widgets/app_style.dart';

/// The five tabs. The open tab has a dark circle.
class BottomBar extends StatelessWidget {
  const BottomBar({required this.selected, required this.onSelect, super.key});

  final int selected;
  final ValueChanged<int> onSelect;

  static const List<(IconData, String)> _tabs = <(IconData, String)>[
    (Icons.home_outlined, 'Home'),
    (Icons.grid_view_outlined, 'Nodes'),
    (Icons.notifications_none, 'Alerts'),
    (Icons.schedule, 'History'),
    (Icons.settings_outlined, 'Settings'),
  ];

  /// Draws the five tabs.
  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card,
      shape: const Border(top: BorderSide(color: AppColors.line)),
      child: SafeArea(
        top: false,
        child: Row(
          children: <Widget>[
            for (int i = 0; i < _tabs.length; i++) Expanded(child: _tab(i)),
          ],
        ),
      ),
    );
  }

  /// Draws one tab. The open one has a dark circle.
  Widget _tab(int index) {
    final (IconData icon, String label) = _tabs[index];
    final bool active = index == selected;
    return Semantics(
      selected: active,
      button: true,
      child: InkWell(
        onTap: () => onSelect(index),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: active ? AppColors.ink : Colors.transparent,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  icon,
                  size: 20,
                  color: active ? Colors.white : AppColors.muted,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  color: active ? AppColors.ink : AppColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
