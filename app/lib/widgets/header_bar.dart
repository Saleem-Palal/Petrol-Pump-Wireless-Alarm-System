import 'package:flutter/material.dart';
import 'package:petrol_pump_alarm/services/station_controller.dart';
import 'package:petrol_pump_alarm/widgets/app_style.dart';
import 'package:petrol_pump_alarm/widgets/common.dart';

/// The app title and how the phone is connected.
class HeaderBar extends StatelessWidget {
  const HeaderBar({required this.link, super.key});

  final LinkState link;

  /// Draws the title and the connection label.
  @override
  Widget build(BuildContext context) {
    final (Color color, String text) = switch (link) {
      LinkState.directWifi => (AppColors.greenDot, 'Direct Wi-Fi'),
      LinkState.internet => (AppColors.blue, 'Online (Internet)'),
      LinkState.offline => (AppColors.red, 'ESP Offline'),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 16, 14),
      child: Row(
        children: <Widget>[
          const Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                'Petrol Pump Alarm',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.line),
            ),
            child: Row(
              children: <Widget>[
                Dot(color, size: 10),
                const SizedBox(width: 8),
                Text(
                  text,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
