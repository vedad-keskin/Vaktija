import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/components/vaktija_card.dart';
import '../../app/components/vaktija_page_heading.dart';
import '../../app/components/vaktija_switch_tile.dart';
import '../../app/components/vaktija_tile_label.dart';
import '../../app/vaktija_palette.dart';
import '../notifications/timetable_notification_switch.dart';
import '../prayer_times/prayer_reminder_controller.dart';
import '../prayer_times/timetable.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.header,
    required this.labels,
    required this.hour12,
    required this.onClock,
    required this.showIntro,
    required this.onIntro,
    required this.reminders,
    required this.onBack,
  });

  final Widget header;
  final PrayerLabels labels;
  final bool hour12;
  final ValueChanged<bool> onClock;
  final bool showIntro;
  final ValueChanged<bool> onIntro;
  final PrayerReminderController reminders;
  final VoidCallback onBack;

  String _copy(String bs, String en) => labels.bosnian ? bs : en;

  @override
  Widget build(BuildContext context) {
    final colors = VaktijaPalette.of(context);
    return LayoutBuilder(
      builder: (context, bounds) {
        final gutter = math.max(12.0, (bounds.maxWidth - 700) / 2);
        return CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: header),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(gutter, 22, gutter, 32),
              sliver: SliverList.list(
                children: [
                  VaktijaPageHeading(
                    title: _copy('Postavke', 'Settings'),
                    backLabel: _copy(
                      'Nazad na vaktiju',
                      'Back to prayer times',
                    ),
                    onBack: onBack,
                    description: _copy(
                      'Prilagodite Vaktiju.',
                      'Adjust Vaktija.',
                    ),
                  ),
                  const SizedBox(height: 22),
                  VaktijaCard(
                    padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 56),
                      child: Row(
                        children: [
                          Icon(
                            Icons.schedule_outlined,
                            color: colors.gold,
                            size: 24,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: VaktijaTileLabel(
                              title: _copy('Format sata', 'Clock format'),
                            ),
                          ),
                          _HourSlider(hour12: hour12, onClock: onClock),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  ListenableBuilder(
                    listenable: reminders,
                    builder: (context, _) => VaktijaCard(
                      padding: EdgeInsets.zero,
                      child: VaktijaSwitchTile(
                        key: const ValueKey('pause-reminders'),
                        title: _copy(
                          'Pauziraj sve podsjetnike',
                          'Pause all reminders',
                        ),
                        icon: Icons.notifications_paused_outlined,
                        value: reminders.paused,
                        onChanged: reminders.setPaused,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TimetableNotificationSwitch(
                    controller: reminders,
                    showOptions: true,
                  ),
                  const SizedBox(height: 12),
                  VaktijaCard(
                    padding: EdgeInsets.zero,
                    child: VaktijaSwitchTile(
                      key: const ValueKey('intro-animation'),
                      title: _copy('Uvodna animacija', 'Opening animation'),
                      icon: Icons.auto_awesome_outlined,
                      value: showIntro,
                      onChanged: onIntro,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _HourSlider extends StatelessWidget {
  const _HourSlider({required this.hour12, required this.onClock});

  final bool hour12;
  final ValueChanged<bool> onClock;

  @override
  Widget build(BuildContext context) {
    final colors = VaktijaPalette.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _side(
              colors,
              label: '24',
              selected: !hour12,
              onTap: () => onClock(false),
            ),
            _side(
              colors,
              label: '12',
              selected: hour12,
              onTap: () => onClock(true),
            ),
          ],
        ),
      ),
    );
  }

  Widget _side(
    VaktijaPalette colors, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('clock-$label'),
        onTap: selected ? null : onTap,
        borderRadius: BorderRadius.circular(9),
        child: Ink(
          width: 58,
          height: 48,
          decoration: BoxDecoration(
            color: selected ? colors.selected : null,
            borderRadius: BorderRadius.circular(9),
            border: selected ? Border.all(color: colors.border) : null,
          ),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                style: TextStyle(
                  color: selected ? colors.accent : colors.secondary,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
