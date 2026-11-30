import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('vaktija/alarms');

Future<void> syncPrayerAlarms(List<Map<String, Object?>> alarms) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    await _channel.invokeMethod<void>('sync', {'alarms': alarms});
  } on MissingPluginException {
    debugPrint('Prayer alarm scheduler is unavailable');
  }
}
