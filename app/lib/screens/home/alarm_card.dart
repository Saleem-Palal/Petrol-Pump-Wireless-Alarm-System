import 'package:flutter/material.dart';
import 'package:petrol_pump_alarm/config.dart';
import 'package:petrol_pump_alarm/models/station_data.dart';
import 'package:petrol_pump_alarm/services/station_controller.dart';
import 'package:petrol_pump_alarm/widgets/app_style.dart';

/// The dark card: is there an alarm, how long is left, and Stop Siren.
class AlarmCard extends StatefulWidget {
  const AlarmCard({required this.controller, super.key});

  final StationController controller;

  /// Creates the part that remembers if the stop question is open.
  @override
  State<AlarmCard> createState() => _AlarmCardState();
}

class _AlarmCardState extends State<AlarmCard> {
  /// The alarm number the user is being asked about. Null means no question
  /// is open. A new alarm closes the question.
  int? _askingSeq;

  /// A short way to reach the station's data.
  StationController get _controller => widget.controller;

  /// Runs when Stop Siren is pressed. Asks first if that setting is on.
  void _pressStop() {
    final int seq = _controller.alarm.seq;
    if (_controller.settings.confirmStop) {
      setState(() => _askingSeq = seq);
    } else {
      _controller.stopSiren(seq);
    }
  }

  /// Sends the stop for the alarm the person agreed to, and no other.
  void _confirm(int seq) {
    setState(() => _askingSeq = null);
    _controller.stopSiren(seq);
  }

  /// Draws the dark card with the alarm, timer, speakers, and Stop.
  @override
  Widget build(BuildContext context) {
    final AlarmInfo alarm = _controller.alarm;
    final bool on = _controller.alarmOn;
    final bool drill = on ? alarm.drill : _controller.station.drillMode;
    final String? error = _controller.stopError;
    final bool asking = on && !_controller.stopping && _askingSeq == alarm.seq;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFF1B2230), Color(0xFF10141C)],
        ),
      ),
      child: Container(
        padding: const EdgeInsets.all(20),
        // The orange glow in the corner.
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: RadialGradient(
            center: const Alignment(0.7, -0.6),
            radius: 0.9,
            colors: <Color>[
              AppColors.orange.withValues(alpha: 0.35),
              AppColors.orange.withValues(alpha: 0),
            ],
          ),
        ),
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: Colors.white),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  _statePill(on, drill),
                  const SizedBox(width: 12),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'seq #${alarm.seq}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontFamily: 'monospace',
                          color: Colors.white70,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Text(
                'Active Siren Status',
                style: TextStyle(fontSize: 12, color: Colors.white70),
              ),
              const SizedBox(height: 2),
              Text(
                !on
                    ? 'No Active Alarm'
                    : alarm.buttonLabel.isEmpty
                    ? 'Alarm'
                    : alarm.buttonLabel,
                style: const TextStyle(
                  fontSize: 29,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                on
                    ? 'A new press starts the 5 minutes again.'
                    : 'Horns stop after 5 minutes. Central ESP32 controls stop.',
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
              const SizedBox(height: 18),
              _timerAndSpeakers(on),
              const SizedBox(height: 16),
              _stopButton(on),
              if (asking) _question(alarm.seq),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    error,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFFFDBA74),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Draws the small label that says alarm, drill, or all clear.
  Widget _statePill(bool on, bool drill) {
    final String text = on
        ? (drill ? 'Drill Active' : 'Alarm Active')
        : (drill
              ? 'Drill Ready'
              : _controller.link == LinkState.offline
              ? 'Not Connected'
              : 'Idle • All Clear');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: on ? AppColors.orange : Colors.white.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }

  /// Draws the countdown next to the two speakers.
  Widget _timerAndSpeakers(bool on) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  'Auto-stop timer',
                  style: TextStyle(fontSize: 11, color: Colors.white70),
                ),
                Text(
                  _timeLeft(on),
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              const Text(
                'Speakers',
                style: TextStyle(fontSize: 11, color: Colors.white70),
              ),
              const SizedBox(height: 2),
              _speakerText(1, on),
              _speakerText(2, on),
            ],
          ),
        ],
      ),
    );
  }

  /// Shows the time left as minutes and seconds.
  String _timeLeft(bool on) {
    if (!on) {
      return '05:00';
    }
    final DateTime? end = _controller.alarm.endsAt;
    if (end == null) {
      return '--:--';
    }
    Duration left = end.difference(DateTime.now());
    if (left > alarmLength) {
      left = alarmLength;
    }
    final String minutes = left.inMinutes.toString().padLeft(2, '0');
    final String seconds = (left.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  /// Shows what one speaker is doing right now.
  Widget _speakerText(int id, bool on) {
    final SpeakerInfo? speaker = _controller.station.speakers
        .where((SpeakerInfo s) => s.id == id)
        .firstOrNull;
    final bool good;
    final String text;
    if (on) {
      good = _controller.alarm.speakerPlaying[id - 1];
      text = good ? 'Playing' : 'No answer yet';
    } else {
      good = speaker?.ready ?? false;
      text = speaker == null
          ? 'Unknown'
          : good
          ? 'Ready'
          : speaker.online
          ? 'SD card problem'
          : 'Offline';
    }
    return Text(
      'S$id $text',
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: good ? const Color(0xFF6EE7B7) : const Color(0xFFFDBA74),
      ),
    );
  }

  /// Draws Stop Siren. It is locked when idle or while a stop is under way.
  Widget _stopButton(bool on) {
    final bool stopping = _controller.stopping;
    return FilledButton(
      onPressed: on && !stopping ? _pressStop : null,
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.orange,
        foregroundColor: Colors.white,
        disabledBackgroundColor: Colors.white.withValues(alpha: 0.15),
        disabledForegroundColor: Colors.white60,
        minimumSize: const Size.fromHeight(52),
      ),
      child: Text(stopping ? 'Sending Stop...' : 'Stop Siren'),
    );
  }

  /// Asks if the person really wants to stop this alarm.
  Widget _question(int seq) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: <Widget>[
          Text(
            'Ask the Central ESP32 to stop alarm #$seq?',
            style: const TextStyle(fontSize: 13),
          ),
          Row(
            spacing: 8,
            children: <Widget>[
              Expanded(
                child: FilledButton(
                  onPressed: () => _confirm(seq),
                  child: const Text('Confirm Stop'),
                ),
              ),
              FilledButton(
                onPressed: () => setState(() => _askingSeq = null),
                style: FilledButton.styleFrom(backgroundColor: Colors.white24),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
