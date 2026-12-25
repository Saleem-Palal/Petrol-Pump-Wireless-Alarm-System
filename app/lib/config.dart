/// Fixed values for this station. Change them here if your setup is different.
library;

/// Must be the same as STATION_ID in the Central ESP32 sketch.
const String stationId = 'petrol-1';

/// Phones join this topic to get push alerts, even when the app is closed.
const String alarmTopic = 'station-petrol-1-alarms';

/// The Central ESP32's own Firebase account. A phone must not use it.
const String deviceEmail = 'device@petrol.local';

/// Central ESP32 local Wi-Fi address. The user can change it in Settings.
/// If this name does not work on a phone, use the IP address that the
/// Central ESP32 prints in the Arduino Serial Monitor, such as 192.168.1.50.
const String defaultCentralHost = 'pump-alarm.local';

/// The horns stop by themselves after this long.
const Duration alarmLength = Duration(minutes: 5);

/// A list of the newest app and board versions. See the README for its format.
/// Put your own link here to turn on update checks.
const String updateListUrl =
    'https://github.com/placeholder/petrol-pump-alarm/releases/latest/download/manifest.json';
