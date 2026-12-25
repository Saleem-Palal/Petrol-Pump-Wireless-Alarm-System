import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:petrol_pump_alarm/config.dart';
import 'package:petrol_pump_alarm/services/notification_service.dart';
import 'package:petrol_pump_alarm/services/station_error.dart';

/// Talks to the Central ESP32 through Firebase when the phone is away.
/// Only used after `flutterfire configure` has been run.
class FirebaseService {
  /// Called whenever any value below changes.
  VoidCallback onChange = () {};

  Object? alarm;
  Object? station;
  int heartbeatMs = 0;
  int serverOffsetMs = 0;
  bool connected = false;
  String? email;

  final List<StreamSubscription<DatabaseEvent>> _subs =
      <StreamSubscription<DatabaseEvent>>[];

  /// The place in the database that belongs to this station.
  DatabaseReference get _station =>
      FirebaseDatabase.instance.ref('stations/$stationId');

  /// Turns on push alerts, and reads live data while a manager is signed in.
  void start() {
    // Push alerts work without signing in.
    unawaited(_startPush());
    // The database needs a signed-in manager.
    FirebaseAuth.instance.authStateChanges().listen((User? user) {
      email = user?.email;
      _stopListening();
      if (user != null) {
        _listen(
          '.info/connected',
          (Object? value) => connected = value == true,
        );
        _listen(
          '.info/serverTimeOffset',
          (Object? value) => serverOffsetMs = value is num ? value.round() : 0,
        );
        _listen('stations/$stationId/alarm', (Object? value) => alarm = value);
        _listen(
          'stations/$stationId/station',
          (Object? value) => station = value,
        );
        _listen(
          'stations/$stationId/heartbeat',
          (Object? value) => heartbeatMs = value is num ? value.round() : 0,
        );
      }
      onChange();
    });
  }

  /// True when the Central ESP32 has sent a sign of life recently.
  bool centralOnline(DateTime now, Duration grace) {
    final int serverNow = now.millisecondsSinceEpoch + serverOffsetMs;
    return connected &&
        heartbeatMs > 0 &&
        serverNow - heartbeatMs <= grace.inMilliseconds;
  }

  /// Signs in with the manager account. Refuses the Central ESP32's own one.
  Future<void> signIn(String email, String password) async {
    if (email.trim().isEmpty || password.isEmpty) {
      throw const StationError('Enter the email and password.');
    }
    if (email.trim().toLowerCase() == deviceEmail) {
      throw const StationError(
        'This account is for the Central ESP32. Use the manager account.',
      );
    }
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
    } on FirebaseAuthException catch (error) {
      throw StationError(
        error.code == 'network-request-failed'
            ? 'No internet. Try again later.'
            : 'The email or password is wrong.',
      );
    }
  }

  /// Signs the manager out of this phone.
  Future<void> signOut() => FirebaseAuth.instance.signOut();

  /// Leaves an order for the Central ESP32, which is listening for it.
  Future<void> send(Map<String, Object?> command) async {
    try {
      await _station
          .child('command')
          .set(<String, Object?>{...command, 'issuedAt': ServerValue.timestamp})
          .timeout(const Duration(seconds: 10));
    } catch (_) {
      throw const StationError('Could not send over the internet. Try again.');
    }
  }

  /// Keeps one value up to date and tells the app when it changes.
  void _listen(String path, void Function(Object? value) save) {
    _subs.add(
      FirebaseDatabase.instance.ref(path).onValue.listen((DatabaseEvent event) {
        save(event.snapshot.value);
        onChange();
      }, onError: (Object error) => debugPrint('Firebase $path: $error')),
    );
  }

  /// Stops reading live data, such as after signing out.
  void _stopListening() {
    for (final StreamSubscription<DatabaseEvent> sub in _subs) {
      sub.cancel();
    }
    _subs.clear();
    connected = false;
  }

  /// Joins this station's alerts, so the phone rings when the app is closed.
  Future<void> _startPush() async {
    try {
      FirebaseMessaging.onMessage.listen(NotificationService.handlePush);
      await FirebaseMessaging.instance.subscribeToTopic(alarmTopic);
    } catch (error) {
      debugPrint('Push alerts are not ready: $error');
    }
  }
}
