import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/vaktija_palette.dart';
import '../prayer_times/prayer_reminder_controller.dart';
import '../prayer_times/prayer_reminders.dart';

class TimetableNotificationSwitch extends StatelessWidget {
  const TimetableNotificationSwitch({super.key, required this.controller});

  final PrayerReminderController controller;

  String _copy(String bs, String en) => controller.labels.bosnian ? bs : en;

  Future<void> _change(BuildContext context, bool enabled) async {
    ReminderPermission? blocked;
    try {
      blocked = await controller.setTimetableNotification(enabled);
      if (blocked == ReminderPermission.granted) return;
    } catch (_) {
      // Keep the saved switch value when updating the notification fails.
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          blocked == ReminderPermission.exactAlarms
              ? _copy(
                  'Dozvolite precizne alarme za tačno ažuriranje vaktije.',
                  'Allow exact alarms to update prayer times on time.',
                )
              : blocked == ReminderPermission.notifications
              ? _copy(
                  'Omogućite obavijesti u postavkama telefona.',
                  'Allow notifications in your phone settings.',
                )
              : _copy(
                  'Nije moguće promijeniti prikaz vaktije.',
                  'Could not update the timetable notification.',
                ),
        ),
        action: blocked != null
            ? SnackBarAction(
                label: _copy('Postavke', 'Settings'),
                onPressed: () async {
                  if (blocked == ReminderPermission.exactAlarms) {
                    await _change(context, enabled);
                    return;
                  }
                  try {
                    await const MethodChannel('vaktija/app').invokeMethod<void>(
                      'openNotificationSettings',
                      {'channelId': 'prayer_timetable'},
                    );
                  } on PlatformException catch (_) {
                    // Some devices do not expose notification channel settings.
                  } on MissingPluginException catch (_) {
                    // Notification settings are only available on Android.
                  }
                },
              )
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final colors = VaktijaPalette.of(context);
      return Material(
        color: colors.panel,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: colors.border),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
          child: Row(
            children: [
              Icon(Icons.view_agenda_outlined, color: colors.gold, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _copy(
                        'Prikaži vaktiju u obavijestima',
                        'Show Vaktija in notifications',
                      ),
                      style: const TextStyle(
                        fontSize: 17,
                        height: 1.15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      _copy(
                        'Namaska vremena i odbrojavanje, bez zvuka.',
                        'Prayer times and countdown, without sound.',
                      ),
                      style: TextStyle(color: colors.secondary, fontSize: 13),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                key: const ValueKey('timetable-notification'),
                value: controller.timetableNotification,
                onChanged:
                    controller.supported &&
                        !controller.savingTimetableNotification &&
                        (controller.method != null ||
                            controller.timetableNotification)
                    ? (enabled) => _change(context, enabled)
                    : null,
                activeTrackColor: colors.accent,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ],
          ),
        ),
      );
    },
  );
}
