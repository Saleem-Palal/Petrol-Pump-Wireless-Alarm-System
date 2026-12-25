import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:petrol_pump_alarm/config.dart';
import 'package:petrol_pump_alarm/models/station_data.dart';
import 'package:petrol_pump_alarm/services/station_error.dart';

/// The parts that can have a new version. The keys match the update list.
const Map<String, String> updateParts = <String, String>{
  'app': 'Android App',
  'central': 'Central ESP32',
  'speaker': 'Speaker 1 & 2 ESP32',
  'button': 'Buttons 1–5 (ESP-01)',
};

class NewestVersion {
  const NewestVersion(this.version, this.link);

  final String version;
  final String link;
}

/// Reads the list of newest versions. The list looks like this:
/// {"app": {"version": "2.1.0", "apk": "https://..."},
///  "central": {"version": "1.2.0", "bin": "https://..."}}
/// The project has an example in updates/manifest.json.
class UpdateService {
  /// Downloads the list of newest versions.
  Future<Map<String, NewestVersion>> check() async {
    if (updateListUrl.contains('placeholder')) {
      throw const StationError(
        'The update link is not set yet. Add it in lib/config.dart.',
      );
    }
    try {
      final http.Response response = await http
          .get(Uri.parse(updateListUrl))
          .timeout(const Duration(seconds: 15));
      final Object? list = jsonDecode(response.body);
      return <String, NewestVersion>{
        if (list is Map)
          for (final String part in updateParts.keys)
            if (list[part] case final Map<Object?, Object?> item)
              part: NewestVersion(
                '${item['version']}',
                '${item['apk'] ?? item['bin'] ?? ''}',
              ),
      };
    } catch (_) {
      throw const StationError('Could not read the update list. Try again.');
    }
  }
}

/// The version of [part] that is running now. Empty when it is not known.
String installedVersion(String part, String appVersion, StationInfo station) {
  switch (part) {
    case 'app':
      return appVersion;
    case 'central':
      return station.centralVersion;
    case 'speaker':
      // Use the older one if the two speakers are different.
      final List<String> versions = <String>[
        for (final SpeakerInfo speaker in station.speakers)
          if (speaker.version.isNotEmpty) speaker.version,
      ];
      return versions.isEmpty
          ? ''
          : versions.reduce((String a, String b) => isNewer(a, b) ? b : a);
    default:
      // The buttons do not send their version.
      return '';
  }
}

/// True when [newest] is higher than [installed], such as 1.10.0 over 1.9.0.
bool isNewer(String newest, String installed) {
  /// Splits a version such as 1.10.0 into its numbers.
  List<int> parts(String version) => <int>[
    for (final String part in version.split('+').first.split('.'))
      int.tryParse(part) ?? 0,
  ];
  final List<int> a = parts(newest);
  final List<int> b = parts(installed);
  for (int i = 0; i < 3; i++) {
    final int left = i < a.length ? a[i] : 0;
    final int right = i < b.length ? b[i] : 0;
    if (left != right) {
      return left > right;
    }
  }
  return false;
}
