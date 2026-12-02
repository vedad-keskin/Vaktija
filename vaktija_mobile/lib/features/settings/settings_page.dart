import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/vaktija_ornaments.dart';
import '../../app/vaktija_palette.dart';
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
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 48),
                        child: Semantics(
                          header: true,
                          child: Text(
                            _copy('Postavke', 'Settings'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'Cormorant Garamond',
                              fontSize: 36,
                              fontWeight: FontWeight.w600,
                              height: 1.1,
                              color: colors.heroText,
                            ),
                          ),
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: IconButton(
                          tooltip: _copy(
                            'Nazad na vaktiju',
                            'Back to prayer times',
                          ),
                          onPressed: onBack,
                          color: colors.secondary,
                          icon: const Icon(Icons.arrow_back_rounded, size: 22),
                        ),
                      ),
                    ],
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: VaktijaDivider(width: 140),
                  ),
                  Text(
                    _copy('Prilagodite Vaktiju.', 'Adjust Vaktija.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: colors.secondary, fontSize: 14),
                  ),
                  const SizedBox(height: 22),
                  Material(
                    color: colors.panel,
                    shape: RoundedRectangleBorder(
                      side: BorderSide(color: colors.border),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
                      child: SizedBox(
                        height: 56,
                        child: Row(
                          children: [
                            Icon(
                              Icons.schedule_outlined,
                              color: colors.gold,
                              size: 24,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _copy('Format sata', 'Clock format'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 17,
                                  height: 1.15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            _HourSlider(hour12: hour12, onClock: onClock),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  ListenableBuilder(
                    listenable: reminders,
                    builder: (context, _) => Material(
                      color: colors.panel,
                      shape: RoundedRectangleBorder(
                        side: BorderSide(color: colors.border),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
                        child: SizedBox(
                          height: 56,
                          child: Row(
                            children: [
                              Icon(
                                Icons.notifications_paused_outlined,
                                color: colors.gold,
                                size: 24,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  _copy(
                                    'Pauziraj sve podsjetnike',
                                    'Pause all reminders',
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 17,
                                    height: 1.15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Switch.adaptive(
                                key: const ValueKey('pause-reminders'),
                                value: reminders.paused,
                                onChanged: reminders.setPaused,
                                activeTrackColor: colors.accent,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Material(
                    color: colors.panel,
                    shape: RoundedRectangleBorder(
                      side: BorderSide(color: colors.border),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
                      child: SizedBox(
                        height: 56,
                        child: Row(
                          children: [
                            Icon(
                              Icons.auto_awesome_outlined,
                              color: colors.gold,
                              size: 24,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _copy('Uvodna animacija', 'Opening animation'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 17,
                                  height: 1.15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Switch.adaptive(
                              key: const ValueKey('intro-animation'),
                              value: showIntro,
                              onChanged: onIntro,
                              activeTrackColor: colors.accent,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: TextButton.icon(
                      icon: const Icon(Icons.info_outline),
                      label: Text(
                        _copy('O aplikaciji i licence', 'About and licenses'),
                      ),
                      onPressed: () => showAboutDialog(
                        context: context,
                        applicationName: 'Vaktija',
                        children: [
                          TextButton(
                            onPressed: () =>
                                launchUrl(Uri.https('praytimes.org')),
                            child: Text(
                              _copy(
                                'Proračun namaza: PrayTimes.org',
                                'Prayer calculations: PrayTimes.org',
                              ),
                            ),
                          ),
                        ],
                      ),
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
