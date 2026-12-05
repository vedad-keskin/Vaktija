import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/vaktija_palette.dart';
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
    return SwitchListTile.adaptive(
      key: ValueKey('timetable-option-${option.name}'),
      contentPadding: EdgeInsets.zero,
      title: Text(label, style: const TextStyle(fontSize: 15)),
      value: controller.timetableNotificationOptions[option]!,
      onChanged: controller.supported && !controller.savingTimetableNotification
          ? (value) => _saveOption(
              context,
              () => controller.setTimetableNotificationOption(option, value),
            )
          : null,
      activeTrackColor: VaktijaPalette.of(context).accent,
    );
  }

  String _copy(String bs, String en) => controller.labels.bosnian ? bs : en;

  Widget _expand(BuildContext context, Widget child) =>
      MediaQuery.disableAnimationsOf(context)
      ? child
      : AnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeInOut,
          alignment: Alignment.topCenter,
          child: child,
        );

  Widget _colors(BuildContext context, TimetableNotificationOption option) {
    final palette = VaktijaPalette.of(context);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final color in TimetableHighlightColor.values)
            Expanded(
              child: Builder(
                builder: (context) {
                  final label = switch (color) {
                    TimetableHighlightColor.system => _copy('Sistem', 'System'),
                    TimetableHighlightColor.blue => _copy('Plava', 'Blue'),
                    TimetableHighlightColor.green => _copy('Zelena', 'Green'),
                    TimetableHighlightColor.amber => _copy('Žuta', 'Amber'),
                    TimetableHighlightColor.red => _copy('Crvena', 'Red'),
                  };
                  final fallback = switch (color) {
                    TimetableHighlightColor.system ||
                    TimetableHighlightColor.blue => 0xff377aff,
                    TimetableHighlightColor.green => 0xff38b879,
                    TimetableHighlightColor.amber => 0xffffb02e,
                    TimetableHighlightColor.red => 0xfff45159,
                  };
                  final paint = Color(
                    controller.timetableColorPalette[color.name
                            .toUpperCase()] ??
                        fallback,
                  );
                  final selected =
                      controller.timetableNotificationColors[option] == color;
                  return Semantics(
                    button: true,
                    selected: selected,
                    child: InkWell(
                      key: ValueKey(
                        'timetable-color-${option.name}-${color.name}',
                      ),
                      borderRadius: BorderRadius.circular(10),
                      onTap:
                          !controller.supported ||
                              controller.savingTimetableNotification
                          ? null
                          : () => _saveOption(
                              context,
                              () => controller.setTimetableNotificationColor(
                                option,
                                color,
                              ),
                            ),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: selected
                                ? palette.accent
                                : Colors.transparent,
                          ),
                        ),
                        child: Column(
                          children: [
                            Container(
                              key: ValueKey(
                                'timetable-ring-${option.name}-${color.name}',
                              ),
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: paint,
                                  width: 28 * .24,
                                ),
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              label,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: 'Roboto',
                                fontSize: 11,
                                color: palette.text,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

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
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Row(
                  children: [
                    Icon(
                      Icons.view_agenda_outlined,
                      color: colors.gold,
                      size: 24,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _copy(
                          'Vaktija u obavijestima',
                          'Vaktija in notifications',
                        ),
                        style: const TextStyle(
                          fontSize: 17,
                          height: 1.15,
                          fontWeight: FontWeight.w600,
                        ),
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
            ),
            _expand(
              context,
              showOptions && controller.timetableNotification
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(46, 0, 8, 6),
                      child: Column(
                        children: [
                          Divider(height: 1, color: colors.border),
                          for (final option
                              in TimetableNotificationOption.values) ...[
                            _option(context, option),
                            if (option !=
                                TimetableNotificationOption.includeNightTimes)
                              _expand(
                                context,
                                controller.timetableNotificationOptions[option]!
                                    ? Align(
                                        alignment: Alignment.centerLeft,
                                        child: _colors(context, option),
                                      )
                                    : const SizedBox(
                                        width: double.infinity,
                                        height: 0,
                                      ),
                              ),
                          ],
                        ],
                      ),
                    )
                  : const SizedBox(width: double.infinity, height: 0),
            ),
          ],
        ),
      );
    },
  );
}
