import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Makes the phone ring for an alarm and shows quiet notices for batteries
/// and offline parts. Works with the app open, in the background, or closed.
class NotificationService {
  NotificationService._();

  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static int _rungSeq = 0;

  static const int _sirenId = 1;
  static const RawResourceAndroidNotificationSound _sirenSound =
      RawResourceAndroidNotificationSound('siren');

  // Android remembers a channel's sound for good. To change the sound later,
  // give the channel a new id.
  static const AndroidNotificationChannel _siren = AndroidNotificationChannel(
    'pump_siren_v1',
    'Pump alarm',
    description: 'Loud ring when a button is pressed',
    importance: Importance.max,
    sound: _sirenSound,
    // Uses the phone's alarm volume, so it rings in silent mode too.
    audioAttributesUsage: AudioAttributesUsage.alarm,
  );
  static const AndroidNotificationChannel _notices = AndroidNotificationChannel(
    'pump_notices',
    'Battery, offline and drill',
    description: 'Quiet notices',
    importance: Importance.defaultImportance,
  );

  /// The Android part of the notification tool.
  static AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  /// Prepares the loud siren alert and the quiet notices.
  static Future<void> start() async {
    await _plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
    await _android?.createNotificationChannel(_siren);
    await _android?.createNotificationChannel(_notices);
    _ready = true;
  }

  /// Asks the person to allow alerts. Without this the phone cannot ring.
  static Future<void> askPermission() async {
    if (_ready) {
      await _android?.requestNotificationsPermission();
    }
  }

  /// Rings once for each alarm number. It repeats until the alarm ends, or
  /// until someone opens or swipes the notification. A drill is quiet.
  static Future<void> ring(int seq, String button, {bool drill = false}) async {
    if (seq == _rungSeq) {
      return;
    }
    _rungSeq = seq;
    final String name = button.isEmpty ? 'A button' : button;
    if (drill) {
      await _show(_sirenId, 'DRILL (not a real alarm)', '$name was pressed');
    } else {
      await _show(
        _sirenId,
        'PETROL PUMP ALARM',
        '$name was pressed',
        loud: true,
      );
    }
  }

  /// Stops this phone's ringing. It does not touch the horns.
  static Future<void> stopRing() async {
    if (_ready) {
      await _plugin.cancel(_sirenId);
    }
  }

  /// The same key replaces the older notice instead of adding another one.
  static Future<void> notice(String key, String title, String body) {
    final int id = key.codeUnits.fold(
      7,
      (int sum, int unit) => (sum * 31 + unit) & 0x3fffffff,
    );
    return _show(id + 100, title, body);
  }

  /// Handles a push message from the cloud function.
  static Future<void> handlePush(RemoteMessage message) async {
    final Map<String, dynamic> data = message.data;
    switch (data['type']) {
      case 'alarm_start':
        await ring(
          int.tryParse('${data['seq']}') ?? 0,
          '${data['buttonLabel'] ?? ''}',
          drill: data['drill'] == 'true',
        );
      case 'alarm_stop':
        await stopRing();
      case 'notice':
        await notice(
          '${data['key']}',
          '${data['title']}',
          '${data['body'] ?? ''}',
        );
    }
  }

  /// Shows one alert, either loud or quiet.
  static Future<void> _show(
    int id,
    String title,
    String body, {
    bool loud = false,
  }) async {
    if (!_ready) {
      return;
    }
    final AndroidNotificationChannel channel = loud ? _siren : _notices;
    try {
      await _plugin.show(
        id,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            channel.id,
            channel.name,
            channelDescription: channel.description,
            importance: channel.importance,
            priority: loud ? Priority.max : Priority.defaultPriority,
            category: loud ? AndroidNotificationCategory.alarm : null,
            visibility: NotificationVisibility.public,
            sound: loud ? _sirenSound : null,
            audioAttributesUsage: loud
                ? AudioAttributesUsage.alarm
                : AudioAttributesUsage.notification,
            onlyAlertOnce: !loud,
            timeoutAfter: loud ? 5 * 60 * 1000 : null,
            // 4 = repeat the sound until the notification is gone.
            additionalFlags: loud ? Int32List.fromList(<int>[4]) : null,
          ),
        ),
      );
    } catch (error) {
      debugPrint('Notification failed: $error');
    }
  }
}
