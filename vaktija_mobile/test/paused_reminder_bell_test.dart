import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaktija/app/vaktija_palette.dart';
import 'package:vaktija/features/prayer_times/prayer_reminder_card.dart';
import 'package:vaktija/features/prayer_times/prayer_reminders.dart';

void main() {
  testWidgets('only enabled paused bells get Z and lose ringing animation', (
    tester,
  ) async {
    Future<void> show(bool enabled, bool paused) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PrayerReminderBell(
              PrayerReminder.tenBefore,
              enabled: enabled,
              paused: paused,
              size: 28,
              animate: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(true, false);
    final active = tester.widget<Image>(find.byType(Image)).color;
    expect(active, const VaktijaPalette(false).gold);
    await show(true, true);
    expect(find.text('Z'), findsOneWidget);
    expect(find.text('10'), findsOneWidget);
    expect(tester.widget<Image>(find.byType(Image)).color, isNot(active));
    expect(find.byType(TweenAnimationBuilder<double>), findsNothing);
    await show(false, true);
    expect(find.text('Z'), findsNothing);
    final disabled = tester.widget<Image>(find.byType(Image));
    await show(false, false);
    expect(tester.widget<Image>(find.byType(Image)).color, disabled.color);
    expect(tester.widget<Image>(find.byType(Image)).image, disabled.image);
    await show(true, false);
    expect(find.text('Z'), findsNothing);
    expect(tester.widget<Image>(find.byType(Image)).color, active);
  });
}
