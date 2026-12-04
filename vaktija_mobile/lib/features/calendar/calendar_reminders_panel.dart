import 'package:flutter/material.dart';

import '../../app/vaktija_palette.dart';
import '../prayer_times/prayer_reminder_card.dart';
import '../prayer_times/prayer_reminder_controller.dart';
import '../prayer_times/prayer_reminders.dart';
import '../prayer_times/timetable.dart';
import 'calendar_reminders.dart';
import 'occasions.dart';

class CalendarRemindersPanel extends StatelessWidget {
  const CalendarRemindersPanel({
    super.key,
    required this.controller,
    this.hour12 = false,
  });

  final PrayerReminderController controller;
  final bool hour12;

  String _copy(String bs, String en) => controller.labels.bosnian ? bs : en;

  String _clock(int hour) => formatClock(
    sarajevoAt(sarajevoDay(controller.repository.now()), hour * 60),
    hour12: hour12,
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final colors = VaktijaPalette.of(context);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: colors.panel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: colors.border),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Row(
                    children: [
                      const Expanded(child: SizedBox.shrink()),
                      for (final reminder in CalendarReminder.values)
                        SizedBox(
                          width: 68,
                          height: 18,
                          child: Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                reminder.label(controller.labels.bosnian),
                                style: TextStyle(
                                  color: colors.muted,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  for (final kind in OccasionKind.values) ...[
                    Divider(height: 1, thickness: 1, color: colors.border),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            kind.title(controller.labels.bosnian),
                            style: TextStyle(
                              color: colors.text,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        for (final reminder in CalendarReminder.values)
                          _bell(context, kind, reminder),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _copy(
              'Dan prije u ${_clock(8)} · Na datum u ${_clock(0)}',
              'Day before at ${_clock(8)} · On date at ${_clock(0)}',
            ),
            style: TextStyle(color: colors.muted, fontSize: 12),
          ),
        ],
      );
    },
  );

  Widget _bell(
    BuildContext context,
    OccasionKind kind,
    CalendarReminder reminder,
  ) {
    final key = reminder.key(kind);
    final selected = controller.selection.contains(key);
    final enabled = controller.supported && controller.method != null;
    Future<void> toggle() async {
      try {
        await controller.toggleKey(key);
        await controller.checkStatus();
      } catch (_) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _copy(
                'Nije moguće promijeniti podsjetnik.',
                'Could not update the reminder.',
              ),
            ),
          ),
        );
      }
    }

    return Semantics(
      key: ValueKey(key),
      label:
          '${kind.title(controller.labels.bosnian)} · ${reminder.label(controller.labels.bosnian)}',
      button: true,
      toggled: selected,
      value: selected && controller.paused
          ? _copy('Uključeno, pauzirano', 'Enabled, paused')
          : null,
      enabled: enabled,
      onTap: enabled ? toggle : null,
      child: ExcludeSemantics(
        child: SizedBox(
          width: 68,
          height: 48,
          child: InkWell(
            onTap: enabled ? toggle : null,
            child: Center(
              child: PrayerReminderBell(
                PrayerReminder.onTime,
                badge: reminder == CalendarReminder.dayBefore ? '1' : null,
                enabled: selected,
                paused: controller.paused,
                size: 22,
                animate: true,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
