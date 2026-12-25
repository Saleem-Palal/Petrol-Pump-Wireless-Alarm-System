import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Placeholder Firebase settings. Replace this file by running
/// `flutterfire configure` from the `app` folder. The internet link stays
/// off while the API key is still the placeholder. Direct Wi-Fi still works.
class DefaultFirebaseOptions {
  const DefaultFirebaseOptions._();

  static const String _placeholderKey = 'REPLACE_ME';

  static FirebaseOptions get currentPlatform {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return android;
    }
    throw UnsupportedError('This alarm app runs on Android.');
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: _placeholderKey,
    appId: '1:000000000000:android:0000000000000000000000',
    messagingSenderId: '000000000000',
    projectId: 'replace-me',
    databaseURL: 'https://replace-me-default-rtdb.firebaseio.com',
  );

  /// The phone cannot reach the station until real Firebase settings exist.
  static bool get isConfigured => android.apiKey != _placeholderKey;
}
