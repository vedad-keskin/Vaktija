import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/vaktija_app.dart';
import 'features/prayer_times/prayer_widgets.dart';

void main() async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'PrayTimes v2.3',
    ], await rootBundle.loadString('assets/prayer_times/PrayTimes.txt'));
  });
  final showIntro =
      (await SharedPreferences.getInstance()).getBool('intro') != false;
  unawaited(
    PrayerWidgets.initialize().catchError((Object error) {
      debugPrint('Could not initialize prayer widgets: $error');
    }),
  );
  binding.deferFirstFrame();
  runApp(
    VaktijaApp(
      showIntro: showIntro,
      launchReady: _waitForNativeLaunch(binding.waitUntilFirstFrameRasterized),
      onOpeningFrameReady: binding.allowFirstFrame,
    ),
  );
}

Future<void> _waitForNativeLaunch(Future<void> firstFrame) async {
  await firstFrame;
  if (!kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS)) {
    try {
      await const MethodChannel(
        'vaktija/launch',
      ).invokeMethod<void>('waitForExit').timeout(const Duration(seconds: 1));
    } on MissingPluginException {
      // The Flutter frame is sufficient on hosts without a native overlay.
    } on TimeoutException {
      // Android can launch directly into the activity without a splash view.
    }
  }
}
