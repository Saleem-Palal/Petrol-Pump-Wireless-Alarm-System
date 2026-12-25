import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:petrol_pump_alarm/services/station_error.dart';

/// Talks straight to the Central ESP32 on the station Wi-Fi. This works
/// without internet.
///
/// The Central ESP32 answers on these addresses:
///   GET  /alarm          the live alarm
///   GET  /station        buttons, speakers, history, volume
///   POST /stop           {"alarmSeq": 123, "by": "name"}
///   POST /buttons/name   {"id": 1, "name": "Office"}
///   POST /buttons/reset  {}
///   POST /horns          {"volume": 20}
///   POST /drill          {"id": 1}  (1 = on, 0 = off)
///   POST /test           {}
class WifiService {
  WifiService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  /// Returns null when the Central ESP32 does not answer.
  Future<Object?> read(String host, String path) async {
    try {
      final http.Response response = await _client
          .get(Uri.http(host, path))
          .timeout(const Duration(seconds: 2));
      return response.statusCode == 200 ? jsonDecode(response.body) : null;
    } catch (_) {
      return null;
    }
  }

  /// Sends one order. Fails with a clear reason if it is refused or lost.
  Future<void> send(String host, String path, Map<String, Object?> body) async {
    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.http(host, path),
            headers: const <String, String>{'content-type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 4));
    } catch (_) {
      throw const NoAnswerError();
    }
    if (response.statusCode >= 300) {
      // The Central ESP32 explains a refusal in plain words.
      throw StationError(response.body);
    }
  }
}
