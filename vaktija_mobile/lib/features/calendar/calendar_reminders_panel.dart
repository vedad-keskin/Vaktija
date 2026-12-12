import 'package:flutter/material.dart';

import '../../app/components/vaktija_table.dart';
import '../../app/components/vaktija_footer_text.dart';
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
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          VaktijaTable(
            headerPadding: EdgeInsets.zero,
            rowPadding: EdgeInsets.zero,
            headers: [
              for (final reminder in CalendarReminder.values)
                reminder.label(controller.labels.bosnian),
            ],
            rows: [
              for (final target in CalendarTarget.values)
                (
                  label: Text(target.title(controller.labels.bosnian)),
                  cells: [
                    for (final reminder in CalendarReminder.values)
                      _bell(context, target, reminder),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 8),
          VaktijaFooterText(
            _copy(
              'Dan prije u ${_clock(8)} · Na datum u ${_clock(0)} za sve događaje osim neparnih noći, kada podsjetnik stiže u akšam prema lokalnoj vaktiji.',
              'Day before at ${_clock(8)} · On date at ${_clock(0)} for all occasions except odd nights, when the reminder is sent at local Maghrib.',
            ),
          ),
          const SizedBox(height: 4),
          VaktijaFooterText(
            _copy(
              'Bijeli dani: jednom mjesečno, na početku perioda.',
              'White Days: once per month, at the start of the period.',
            ),
          ),
        ],
      );
    },
  );

  Widget _bell(
    BuildContext context,
    CalendarTarget target,
    CalendarReminder reminder,
  ) {
    final key = reminder.key(target);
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
          '${target.title(controller.labels.bosnian)} · ${reminder.label(controller.labels.bosnian)}',
      button: true,
      toggled: selected,
      value: selected && controller.paused
          ? _copy('Uključeno, pauzirano', 'Enabled, paused')
          : null,
      enabled: enabled,
      onTap: enabled ? toggle : null,
      child: ExcludeSemantics(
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
    );
  }
}
