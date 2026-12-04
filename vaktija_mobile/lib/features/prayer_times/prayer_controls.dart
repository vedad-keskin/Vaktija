import 'package:flutter/material.dart';

import '../../app/vaktija_palette.dart';
import 'prayer_reminder_card.dart';
import 'prayer_reminders.dart';
import 'timetable.dart';

class PrayerControls extends StatelessWidget {
  const PrayerControls({
    super.key,
    required this.labels,
    required this.paused,
    required this.onPause,
    required this.onFullscreen,
    this.fullscreen = false,
  });

  final PrayerLabels labels;
  final bool paused, fullscreen;
  final VoidCallback? onPause;
  final VoidCallback onFullscreen;

  @override
  Widget build(BuildContext context) {
    final colors = VaktijaPalette.of(context);
    final pauseAction = paused
        ? (labels.bosnian ? 'Nastavi sve podsjetnike' : 'Resume all reminders')
        : (labels.bosnian ? 'Pauziraj sve podsjetnike' : 'Pause all reminders');
    final fullscreenAction = fullscreen
        ? labels.exitFullscreen
        : labels.enterFullscreen;
    final state = labels.bosnian
        ? (paused ? 'PAUZIRANI' : 'AKTIVNI')
        : (paused ? 'PAUSED' : 'UNPAUSED');
    final bell = PrayerReminderBell(
      PrayerReminder.onTime,
      enabled: true,
      paused: paused,
      size: fullscreen ? 20 : 22,
    );
    final expand = CustomPaint(
      size: Size.square(fullscreen ? 18 : 20),
      painter: _FullscreenGlyph(fullscreen, colors.heroGold),
    );
    if (fullscreen) {
      final style = IconButton.styleFrom(
        minimumSize: const Size.square(36),
        fixedSize: const Size.square(36),
        padding: const EdgeInsets.all(6),
        tapTargetSize: MaterialTapTargetSize.padded,
        backgroundColor: colors.sky,
        side: BorderSide(color: colors.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      );
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          if (onPause != null)
            IconButton(
              key: const ValueKey('home-pause-reminders'),
              tooltip: pauseAction,
              isSelected: paused,
              onPressed: onPause,
              style: style,
              icon: bell,
            )
          else
            const SizedBox.square(dimension: 48),
          IconButton(
            key: const ValueKey('home-fullscreen'),
            tooltip: fullscreenAction,
            onPressed: onFullscreen,
            style: style,
            icon: expand,
          ),
        ],
      );
    }
    Widget button(bool reminder) => Tooltip(
      message: reminder ? pauseAction : fullscreenAction,
      child: TextButton(
        key: ValueKey(reminder ? 'home-pause-reminders' : 'home-fullscreen'),
        onPressed: reminder ? onPause : onFullscreen,
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: Row(
          children: [
            SizedBox(width: 22, child: Center(child: reminder ? bell : expand)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    reminder
                        ? (labels.bosnian ? 'PODSJETNICI' : 'REMINDERS')
                        : 'FULLSCREEN',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 9,
                      letterSpacing: .8,
                      fontWeight: FontWeight.w700,
                      color: colors.muted,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Semantics(
                    liveRegion: reminder,
                    child: Text(
                      reminder ? state : (labels.bosnian ? 'OTVORI' : 'OPEN'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        letterSpacing: .3,
                        fontWeight: FontWeight.w600,
                        color: reminder && paused
                            ? (colors.dark
                                  ? const Color(0xffb9c6d4)
                                  : const Color(0xff61748a))
                            : colors.heroText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return Material(
      key: const ValueKey('home-utility-bar'),
      color: colors.panel,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: colors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(child: button(true)),
          SizedBox(
            height: 24,
            child: VerticalDivider(width: 1, color: colors.border),
          ),
          Expanded(child: button(false)),
        ],
      ),
    );
  }
}

class _FullscreenGlyph extends CustomPainter {
  const _FullscreenGlyph(this.fullscreen, this.color);

  // Official Lucide 24Ã—24 paths. See assets/branding/lucide-LICENSE.txt.
  static final _maximize2 = Path()
    ..moveTo(15, 3)
    ..lineTo(21, 3)
    ..lineTo(21, 9)
    ..moveTo(21, 3)
    ..lineTo(14, 10)
    ..moveTo(3, 21)
    ..lineTo(10, 14)
    ..moveTo(9, 21)
    ..lineTo(3, 21)
    ..lineTo(3, 15);
  static final _minimize2 = Path()
    ..moveTo(14, 10)
    ..lineTo(21, 3)
    ..moveTo(20, 10)
    ..lineTo(14, 10)
    ..lineTo(14, 4)
    ..moveTo(3, 21)
    ..lineTo(10, 14)
    ..moveTo(4, 14)
    ..lineTo(10, 14)
    ..lineTo(10, 20);

  final bool fullscreen;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const grid = 24.0;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.save();
    canvas.scale(size.width / grid, size.height / grid);
    canvas.drawPath(fullscreen ? _minimize2 : _maximize2, stroke);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FullscreenGlyph oldDelegate) =>
      fullscreen != oldDelegate.fullscreen || color != oldDelegate.color;
}
