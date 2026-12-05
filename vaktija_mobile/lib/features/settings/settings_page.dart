import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/components/vaktija_card.dart';
import '../../app/components/vaktija_page_heading.dart';
import '../../app/components/vaktija_segmented_control.dart';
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
                          VaktijaSegmentedControl<bool>(
                            value: hour12,
                            onChanged: onClock,
                            segments: const [
                              ButtonSegment(
                                value: false,
                                label: Text('24', key: ValueKey('clock-24')),
                              ),
                              ButtonSegment(
                                value: true,
                                label: Text('12', key: ValueKey('clock-12')),
                              ),
                            ],
                          ),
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
