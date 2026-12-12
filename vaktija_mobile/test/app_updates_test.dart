import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vaktija/app/app_shell.dart';
import 'package:vaktija/features/prayer_times/prayer_repository.dart';
import 'package:vaktija/features/prayer_times/timetable.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('vaktija/updates');

  testWidgets('Play updates wait for startup, respect cooldown, and recover', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(384, 832);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = (await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues({
        'method': 'iz',
        'language': 'en',
      });
      return PrayerRepository(
        await PrayerCatalog.load(),
        await SharedPreferences.getInstance(),
      );
    }))!;
    final calls = <String>[];
    var status = 'available';
    var failCheck = false;
    var failInstall = false;
    final messages = tester.binding.defaultBinaryMessenger;
    messages.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'check') {
        if (failCheck) throw PlatformException(code: 'play_unavailable');
        return status;
      }
      if (call.method == 'complete' && failInstall) {
        throw PlatformException(code: 'install_failed');
      }
      return null;
    });
    addTearDown(() => messages.setMockMethodCallHandler(channel, null));

    Future<void> open({bool ready = true}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: AppShell(
            repository: repository,
            onThemeChanged: (_) {},
            startupComplete: ready,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> resume() async {
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
    }

    await open(ready: false);
    expect(calls, isEmpty);
    await open();
    expect(calls, ['check', 'start']);
    expect(repository.preferences.getInt('playUpdatePromptAt'), isNotNull);
    await resume(); // Dismissing Play's prompt must not immediately reopen it.
    expect(calls.where((method) => method == 'start'), hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
    await open(); // The cooldown also survives closing the app.
    expect(calls.where((method) => method == 'start'), hasLength(1));
    await repository.preferences.setInt(
      'playUpdatePromptAt',
      DateTime.now().subtract(const Duration(hours: 25)).millisecondsSinceEpoch,
    );
    status = 'downloading';
    await resume();
    expect(calls.where((method) => method == 'start'), hasLength(1));
    status = 'available';
    await resume();
    expect(calls.where((method) => method == 'start'), hasLength(2));

    await messages.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('downloaded'),
      ),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(find.text('Update ready.'), findsOneWidget);
    status = 'downloaded';
    await resume();
    expect(find.byType(SnackBar), findsOneWidget);
    failInstall = true;
    await tester.tap(find.text('Restart'));
    await tester.pumpAndSettle();
    expect(calls.last, 'complete');
    expect(
      find.text('Could not install the update. Try again.'),
      findsOneWidget,
    );
    failInstall = false;
    await tester.tap(find.text('Restart'));
    await tester.pumpAndSettle();
    expect(calls.where((method) => method == 'complete'), hasLength(2));

    await tester.pumpWidget(const SizedBox.shrink());
    await repository.preferences.setString('language', 'bs');
    await open();
    expect(find.text('Ažuriranje je spremno.'), findsOneWidget);
    expect(find.text('Ponovo pokreni'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    await resume();
    expect(find.text('Ažuriranje je spremno.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    failCheck = true;
    await open();
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    calls.clear();
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await open();
    expect(calls, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
