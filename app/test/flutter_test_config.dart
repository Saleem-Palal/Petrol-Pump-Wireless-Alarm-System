import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Loads the real Android fonts. The normal test font is much wider, so
/// text that fits on a phone would look too big in a test.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final String root = Platform.environment['FLUTTER_ROOT'] ?? '';
  const Map<String, List<String>> fonts = <String, List<String>>{
    'Roboto': <String>[
      'Roboto-Regular.ttf',
      'Roboto-Medium.ttf',
      'Roboto-Bold.ttf',
    ],
    'monospace': <String>['Roboto-Regular.ttf'],
    'MaterialIcons': <String>['MaterialIcons-Regular.otf'],
  };
  for (final MapEntry<String, List<String>> font in fonts.entries) {
    final FontLoader loader = FontLoader(font.key);
    for (final String name in font.value) {
      final File file = File('$root/bin/cache/artifacts/material_fonts/$name');
      loader.addFont(
        Future<ByteData>.value(ByteData.sublistView(file.readAsBytesSync())),
      );
    }
    await loader.load();
  }
  await testMain();
}
