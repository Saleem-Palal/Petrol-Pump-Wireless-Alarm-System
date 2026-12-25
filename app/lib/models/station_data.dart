/// The information the Central ESP32 sends. Direct Wi-Fi and Firebase use
/// the same format, so both are read here.
library;

/// The alarm that is on now, or the last one.
class AlarmInfo {
  const AlarmInfo({
    this.active = false,
    this.drill = false,
    this.seq = 0,
    this.buttonLabel = '',
    this.endsAt,
    this.speakerPlaying = const <bool>[false, false],
  });

  final bool active;
  final bool drill;

  /// Every press has its own number. A stop must carry the right one.
  final int seq;
  final String buttonLabel;

  /// When the 5 minutes are over, in this phone's time. Null if not known.
  final DateTime? endsAt;

  /// True when that speaker has answered that it is playing.
  final List<bool> speakerPlaying;

  /// The alarm is really on: active, and the 5 minutes are not over. This
  /// matters if the Central ESP32 lost power before it could report the end.
  bool isOn(DateTime now) {
    final DateTime? end = endsAt;
    return active && (end == null || now.isBefore(end));
  }

  /// Returns null if the data is broken, so the last good status can stay.
  ///
  /// [serverOffsetMs] is how far Firebase's clock is ahead of this phone.
  /// It is null for Direct Wi-Fi, where the time left is always fresh.
  static AlarmInfo? parse(Object? raw, DateTime now, {int? serverOffsetMs}) {
    if (raw is! Map || raw['active'] is! bool) {
      return null;
    }
    final bool active = raw['active'] == true;
    DateTime? endsAt;
    if (active && serverOffsetMs == null) {
      endsAt = now.add(Duration(milliseconds: readInt(raw['remainingMs'])));
    } else if (active && readInt(raw['endsAt']) > 0) {
      endsAt = DateTime.fromMillisecondsSinceEpoch(
        readInt(raw['endsAt']) - serverOffsetMs!,
      );
    }
    return AlarmInfo(
      active: active,
      drill: raw['drill'] == true,
      seq: readInt(raw['seq']),
      buttonLabel: readText(raw['buttonLabel']),
      endsAt: endsAt,
      speakerPlaying: <bool>[
        raw['speaker1Ok'] == true,
        raw['speaker2Ok'] == true,
      ],
    );
  }
}

enum BatteryLevel { unknown, ok, low, urgent }

/// One of the five buttons.
class ButtonInfo {
  const ButtonInfo({
    required this.id,
    required this.name,
    this.lastPress,
    this.batteryReported = false,
    this.batteryLow = false,
    this.batteryPercent,
    this.lastSeen,
  });

  final int id;
  final String name;
  final DateTime? lastPress;

  /// True after the button has sent its battery state at least once.
  final bool batteryReported;

  /// The button's own "almost empty" warning.
  final bool batteryLow;

  /// Null today: an ESP-01 cannot measure a percentage without extra parts.
  /// The screens show it if the Central ESP32 ever sends it.
  final int? batteryPercent;

  /// Null today: the buttons sleep and only speak when pressed.
  final DateTime? lastSeen;

  /// Decides how worried to be about this battery.
  BatteryLevel battery({required int lowAt, required int urgentAt}) {
    final int? percent = batteryPercent;
    if (batteryLow || (percent != null && percent <= urgentAt)) {
      return BatteryLevel.urgent;
    }
    if (percent != null) {
      return percent <= lowAt ? BatteryLevel.low : BatteryLevel.ok;
    }
    return batteryReported ? BatteryLevel.ok : BatteryLevel.unknown;
  }

  /// Null when the button does not check in, so the app cannot know.
  bool? isConnected(DateTime now, Duration grace) {
    final DateTime? seen = lastSeen;
    return seen == null ? null : now.difference(seen) <= grace;
  }
}

/// One of the two horn speakers.
class SpeakerInfo {
  const SpeakerInfo({
    required this.id,
    this.online = false,
    this.sdOk = false,
    this.version = '',
  });

  final int id;
  final bool online;
  final bool sdOk;
  final String version;

  /// A speaker is ready only when it has power and can read its SD card.
  bool get ready => online && sdOk;
}

/// One line in the alarm history.
class HistoryItem {
  const HistoryItem({
    required this.seq,
    required this.buttonName,
    this.drill = false,
    this.pressedAt,
    this.stoppedAt,
    this.stoppedBy = '',
  });

  final int seq;
  final String buttonName;
  final bool drill;
  final DateTime? pressedAt;
  final DateTime? stoppedAt;
  final String stoppedBy;
}

/// Everything about the station except the live alarm.
class StationInfo {
  const StationInfo({
    this.buttons = const <ButtonInfo>[],
    this.speakers = const <SpeakerInfo>[],
    this.history = const <HistoryItem>[],
    this.volume = 20,
    this.drillMode = false,
    this.centralVersion = '',
  });

  final List<ButtonInfo> buttons;
  final List<SpeakerInfo> speakers;
  final List<HistoryItem> history;
  final int volume;
  final bool drillMode;
  final String centralVersion;

  /// What the app shows before the Central ESP32 has answered.
  static final StationInfo empty = StationInfo(
    buttons: <ButtonInfo>[
      for (int id = 1; id <= 5; id++) ButtonInfo(id: id, name: 'Button $id'),
    ],
  );

  /// Returns null if the data is broken, so the last good status can stay.
  static StationInfo? parse(Object? raw) {
    if (raw is! Map || raw['buttons'] is! List) {
      return null;
    }
    final Object? horns = raw['horns'];
    return StationInfo(
      buttons: <ButtonInfo>[
        for (final Map<Object?, Object?> item in readList(raw['buttons']))
          ButtonInfo(
            id: readInt(item['id']),
            name: readText(item['name']).isEmpty
                ? 'Button ${readInt(item['id'])}'
                : readText(item['name']),
            lastPress: readTime(item['lastPressMs']),
            batteryReported: readInt(item['millivolts']) > 0,
            batteryLow: item['batteryLow'] == true,
            batteryPercent: item['batteryPercent'] == null
                ? null
                : readInt(item['batteryPercent']).clamp(0, 100),
            lastSeen: readTime(item['lastSeenMs']),
          ),
      ],
      speakers: <SpeakerInfo>[
        for (final Map<Object?, Object?> item in readList(raw['speakers']))
          SpeakerInfo(
            id: readInt(item['id']),
            online: item['online'] == true,
            sdOk: item['sdOk'] == true,
            version: readText(item['version']),
          ),
      ],
      history: <HistoryItem>[
        for (final Map<Object?, Object?> item in readList(raw['history']))
          HistoryItem(
            seq: readInt(item['seq']),
            buttonName: readText(item['buttonName']),
            drill: item['drill'] == true,
            pressedAt: readTime(item['pressedAt']),
            stoppedAt: readTime(item['stoppedAt']),
            stoppedBy: readText(item['stoppedBy']),
          ),
      ],
      volume: horns is Map ? readInt(horns['volume']) : 20,
      drillMode: raw['drillMode'] == true,
      centralVersion: readText(raw['centralVersion']),
    );
  }
}

/// One line on the Alerts screen.
class StationAlert {
  const StationAlert({
    required this.key,
    required this.title,
    required this.detail,
    required this.level,
    this.shortNote = '',
    this.notify = true,
  });

  /// The same problem always has the same key.
  final String key;
  final String title;
  final String detail;
  final AlertLevel level;
  final String shortNote;

  /// False for reminders that should not make a phone notification.
  final bool notify;
}

enum AlertLevel { urgent, warning, info }

// Small readers. Firebase may send a number as an int, a double, or text.

/// Reads a whole number. Anything else becomes 0.
int readInt(Object? value) {
  if (value is num) {
    return value.round();
  }
  return value is String ? (num.tryParse(value)?.round() ?? 0) : 0;
}

/// Reads a text. Anything else becomes empty.
String readText(Object? value) => value is String ? value : '';

/// Reads a date and time. Empty when none was sent.
DateTime? readTime(Object? value) {
  final int ms = readInt(value);
  return ms <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(ms);
}

/// Reads a list and skips entries that make no sense.
List<Map<Object?, Object?>> readList(Object? value) {
  if (value is! List) {
    return const <Map<Object?, Object?>>[];
  }
  return <Map<Object?, Object?>>[
    for (final Object? item in value)
      if (item is Map) Map<Object?, Object?>.from(item),
  ];
}
