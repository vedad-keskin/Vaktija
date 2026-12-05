import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/vaktija_color_picker.dart';
import '../../app/vaktija_palette.dart';
import '../../app/vaktija_switch_tile.dart';
import '../prayer_times/prayer_reminder_controller.dart';
import '../prayer_times/prayer_reminders.dart';
import '../prayer_times/prayer_widgets.dart';

class TimetableNotificationSwitch extends StatelessWidget {
  const TimetableNotificationSwitch({
    super.key,
    required this.controller,
    this.showOptions = false,
  });

  final PrayerReminderController controller;
  final bool showOptions;

  Future<void> _saveOption(
    BuildContext context,
    Future<void> Function() save,
  ) async {
    try {
      await save();
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _copy(
              'Nije moguće sačuvati postavku.',
              'Could not save the setting.',
            ),
          ),
        ),
      );
    }
  }

  Widget _option(BuildContext context, TimetableNotificationOption option) {
    final label = switch (option) {
      TimetableNotificationOption.highlightCurrent => _copy(
        'Istakni trenutni namaz',
        'Highlight current prayer',
      ),
      TimetableNotificationOption.highlightNext => _copy(
        'Istakni sljedeći namaz',
        'Highlight next prayer',
      ),
      TimetableNotificationOption.includeNightTimes => _copy(
        'Uključi noćna vremena',
        'Include night times',
      ),
    };
    return VaktijaSwitchTile(
      key: ValueKey('timetable-option-${option.name}'),
      title: label,
      nested: true,
      value: controller.timetableNotificationOptions[option]!,
      onChanged: controller.supported && !controller.savingTimetableNotification
          ? (value) => _saveOption(
              context,
              () => controller.setTimetableNotificationOption(option, value),
            )
          : null,
      child: option == TimetableNotificationOption.includeNightTimes
          ? null
          : _colors(context, option),
    );
  }

  String _copy(String bs, String en) => controller.labels.bosnian ? bs : en;

  Widget _colors(BuildContext context, TimetableNotificationOption option) =>
      VaktijaColorPicker(
        key: ValueKey('timetable-colors-${option.name}'),
        colors: [
          for (final color in TimetableHighlightColor.values)
            (
              label: switch (color) {
                TimetableHighlightColor.system => _copy('Sistem', 'System'),
                TimetableHighlightColor.blue => _copy('Plava', 'Blue'),
                TimetableHighlightColor.green => _copy('Zelena', 'Green'),
                TimetableHighlightColor.amber => _copy('Žuta', 'Amber'),
                TimetableHighlightColor.red => _copy('Crvena', 'Red'),
              },
              color: Color(
                controller.timetableColorPalette[color.name.toUpperCase()] ??
                    switch (color) {
                      TimetableHighlightColor.system ||
                      TimetableHighlightColor.blue => 0xff377aff,
                      TimetableHighlightColor.green => 0xff38b879,
                      TimetableHighlightColor.amber => 0xffffb02e,
                      TimetableHighlightColor.red => 0xfff45159,
                    },
              ),
            ),
        ],
        selectedIndex: controller.timetableNotificationColors[option]!.index,
        onChanged:
            !controller.supported || controller.savingTimetableNotification
            ? null
            : (index) => _saveOption(
                context,
                () => controller.setTimetableNotificationColor(
                  option,
                  TimetableHighlightColor.values[index],
                ),
              ),
      );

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
        child: VaktijaSwitchTile(
          key: const ValueKey('timetable-notification'),
          title: _copy('Vaktija u obavijestima', 'Vaktija in notifications'),
          icon: Icons.view_agenda_outlined,
          value: controller.timetableNotification,
          onChanged:
              controller.supported &&
                  !controller.savingTimetableNotification &&
                  (controller.method != null ||
                      controller.timetableNotification)
              ? (enabled) => _change(context, enabled)
              : null,
          child: showOptions
              ? Column(
                  children: [
                    Divider(height: 1, color: colors.border),
                    for (final option in TimetableNotificationOption.values)
                      _option(context, option),
                  ],
                )
              : null,
        ),
      );
    },
  );
}
