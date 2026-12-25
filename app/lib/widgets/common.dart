import 'package:flutter/material.dart';
import 'package:petrol_pump_alarm/models/station_data.dart';
import 'package:petrol_pump_alarm/services/station_error.dart';
import 'package:petrol_pump_alarm/widgets/app_style.dart';

/// A white rounded card.
class WhiteCard extends StatelessWidget {
  const WhiteCard({required this.child, super.key});

  final Widget child;

  /// Draws the white box around its content.
  @override
  Widget build(BuildContext context) {
    // Material, not a plain box, so switches and lists inside show touches.
    return Material(
      color: AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: const BorderSide(color: AppColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    );
  }
}

/// The title line at the top of a screen.
class ScreenTitle extends StatelessWidget {
  const ScreenTitle(this.title, {this.note = '', super.key});

  final String title;
  final String note;

  /// Draws the title with a small note on the right.
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
      child: Row(
        children: <Widget>[
          Expanded(child: Text(title, style: AppText.title)),
          Text(note, style: AppText.small),
        ],
      ),
    );
  }
}

/// A small colored label such as "Connected".
class Pill extends StatelessWidget {
  const Pill(this.text, {required this.color, required this.fill, super.key});

  final String text;
  final Color color;
  final Color fill;

  /// Draws the label in its two colors.
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class Dot extends StatelessWidget {
  const Dot(this.color, {this.size = 9, super.key});

  final Color color;
  final double size;

  /// Draws one small round spot.
  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

/// A thin bar from 0.0 (empty) to 1.0 (full).
class ThinBar extends StatelessWidget {
  const ThinBar(
    this.value, {
    this.color = AppColors.ink,
    this.fill = AppColors.background,
    super.key,
  });

  final double value;
  final Color color;
  final Color fill;

  /// Draws the bar filled up to its value.
  @override
  Widget build(BuildContext context) {
    return LinearProgressIndicator(
      value: value,
      minHeight: 6,
      borderRadius: BorderRadius.circular(6),
      color: color,
      backgroundColor: fill,
    );
  }
}

/// A card for an empty list.
class EmptyCard extends StatelessWidget {
  const EmptyCard(this.text, {super.key});

  final String text;

  /// Draws one short message in a card.
  @override
  Widget build(BuildContext context) {
    return WhiteCard(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text(text, style: AppText.small, textAlign: TextAlign.center),
        ),
      ),
    );
  }
}

/// Picks the color for how serious an alert is.
Color alertColor(AlertLevel level) => switch (level) {
  AlertLevel.urgent => AppColors.red,
  AlertLevel.warning => AppColors.orange,
  AlertLevel.info => AppColors.grey,
};

/// "10s ago", "9m ago", "3h ago", "12 days ago".
String timeAgo(DateTime time) {
  final Duration gap = DateTime.now().difference(time);
  if (gap.inSeconds < 5) {
    return 'now';
  }
  if (gap.inMinutes < 1) {
    return '${gap.inSeconds}s ago';
  }
  if (gap.inHours < 1) {
    return '${gap.inMinutes}m ago';
  }
  if (gap.inDays < 1) {
    return '${gap.inHours}h ago';
  }
  return gap.inDays == 1 ? '1 day ago' : '${gap.inDays} days ago';
}

/// Writes a time as hours and minutes.
String clockText(DateTime time) =>
    '${time.hour.toString().padLeft(2, '0')}:'
    '${time.minute.toString().padLeft(2, '0')}';

/// "Today, 01:12", "Yesterday, 21:05", or "24/12/2026, 21:05".
String dateText(DateTime time) {
  final DateTime now = DateTime.now();
  final int days = DateTime(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime(time.year, time.month, time.day)).inHours;
  final String day = days < 12
      ? 'Today'
      : days < 36
      ? 'Yesterday'
      : '${time.day}/${time.month}/${time.year}';
  return '$day, ${clockText(time)}';
}

/// Runs [action] and shows a short message if it fails.
Future<bool> tryAction(
  BuildContext context,
  Future<void> Function() action, {
  String? done,
}) async {
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  String? message = done;
  bool ok = true;
  try {
    await action();
  } on StationError catch (error) {
    message = error.message;
    ok = false;
  } catch (error) {
    debugPrint('$error');
    message = 'Something went wrong. Try again.';
    ok = false;
  }
  if (message != null) {
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
  return ok;
}
