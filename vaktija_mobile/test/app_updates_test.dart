import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vaktija/app/app_shell.dart';
import 'package:vaktija/app/play_update_card.dart';
import 'package:vaktija/app/local_writes.dart';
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
        'playUpdatePromptAt': DateTime.now().millisecondsSinceEpoch,
      });
      return PrayerRepository(
        await PrayerCatalog.load(),
        await SharedPreferences.getInstance(),
      );
    }))!;
    final calls = <String>[];
    var status = 'available';
    var versionCode = 37;
    var accepted = false;
    var failCheck = false;
    var failInstall = false;
    var textScale = 1.0;
    Completer<Map<String, Object?>>? delayedCheck;
    final messages = tester.binding.defaultBinaryMessenger;
    messages.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'check') {
        if (delayedCheck != null) return delayedCheck.future;
        if (failCheck) throw PlatformException(code: 'play_unavailable');
        return {
          'status': status,
          'downloaded': 0,
          'total': 0,
          'versionCode': versionCode,
        };
      }
      if (call.method == 'complete' && failInstall) {
        throw PlatformException(code: 'install_failed');
      }
      if (call.method == 'start') return accepted;
      return null;
    });
    addTearDown(() => messages.setMockMethodCallHandler(channel, null));

    Future<void> settle() async {
      // Download/installation indicators intentionally keep animating.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
    }

    Future<void> notify(
      String value, {
      int downloaded = 0,
      int total = 0,
    }) async {
      await messages.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('state', {
            'status': value,
            'versionCode': versionCode,
            'downloaded': downloaded,
            'total': total,
          }),
        ),
        (_) {},
      );
      await settle();
    }

    Future<void> open({bool ready = true}) async {
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: AppShell(
            repository: repository,
            onThemeChanged: (_) {},
            startupComplete: ready,
          ),
        ),
      );
      await settle();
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
      await settle();
    }

    await open(ready: false);
    expect(calls, isEmpty);
    await open();
    expect(calls, ['check', 'start']);
    expect(
      find.byType(PlayUpdateCard),
      findsNothing,
      reason: 'Consent was canceled',
    );
    expect(
      repository.preferences.getInt('playUpdatePromptAt.$versionCode'),
      isNotNull,
    );
    await resume(); // Dismissing Play's prompt must not immediately reopen it.
    expect(calls.where((method) => method == 'start'), hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
    await open(); // The cooldown also survives closing the app.
    expect(calls.where((method) => method == 'start'), hasLength(1));
    versionCode++;
    await resume();
    expect(
      calls.where((method) => method == 'start'),
      hasLength(2),
      reason: 'A newer release must bypass the previous release cooldown',
    );
    await resume();
    expect(
      calls.where((method) => method == 'start'),
      hasLength(2),
      reason: 'The same release must still respect its cooldown',
    );
    await repository.preferences.setInt(
      'playUpdatePromptAt.$versionCode',
      DateTime.now().subtract(const Duration(hours: 25)).millisecondsSinceEpoch,
    );
    status = 'downloading';
    await resume();
    expect(calls.where((method) => method == 'start'), hasLength(2));
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      isNull,
    );
    await notify('downloading', downloaded: 50, total: 100);
    expect(find.text('50%'), findsOneWidget);
    TextStyle renderedStyle(String text) => tester
        .widget<RichText>(
          find.descendant(of: find.text(text), matching: find.byType(RichText)),
        )
        .text
        .style!;
    expect(
      renderedStyle('Downloading update\u2026').decoration,
      TextDecoration.none,
    );
    final card = find.byKey(const ValueKey('play-update-card'));
    final compact = tester.getRect(card);
    final progressState = tester.state(
      find.byKey(const ValueKey('play-update-progress')),
    );
    await messages.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall('state', {
          'status': 'downloaded',
          'versionCode': versionCode,
        }),
      ),
      (_) {},
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final middle = tester.getRect(card);
    final actions = find.byKey(const ValueKey('play-update-actions'));
    expect(
      tester
          .widget<Opacity>(
            find.descendant(of: actions, matching: find.byType(Opacity)).first,
          )
          .opacity,
      inExclusiveRange(0, 1),
    );
    await settle();
    expect(
      middle.height,
      inExclusiveRange(compact.height, tester.getRect(card).height),
    );
    expect(middle.bottom, compact.bottom);
    expect(
      tester.state(find.byKey(const ValueKey('play-update-progress'))),
      same(progressState),
    );
    expect(
      renderedStyle('Later').fontFamily,
      renderedStyle('Restart').fontFamily,
    );
    expect(renderedStyle('Later').fontSize, renderedStyle('Restart').fontSize);
    expect(
      renderedStyle('Later').letterSpacing,
      renderedStyle('Restart').letterSpacing,
    );
    expect(find.text('100%'), findsOneWidget);
    versionCode++;
    await notify('downloading', downloaded: 50, total: 100);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      .5,
    );
    await tester.tap(find.byTooltip('Hide update'));
    await settle();
    await notify('downloading', downloaded: 60, total: 100);
    expect(find.byType(PlayUpdateCard), findsNothing);
    status = 'available';
    await resume();
    expect(
      calls.where((method) => method == 'start'),
      hasLength(2),
      reason: 'Transient availability must not repeat consent during download',
    );
    versionCode++;
    await repository.preferences.setInt('playUpdatePromptAt.$versionCode', 0);
    accepted = true;
    await resume();
    expect(find.text('Downloading update…'), findsOneWidget);
    status = 'failed';
    await notify('failed');
    expect(find.text('Download interrupted'), findsOneWidget);
    final prompts = calls.where((method) => method == 'start').length;
    await tester.tap(find.text('Try again'));
    await settle();
    expect(
      calls.where((method) => method == 'start'),
      hasLength(prompts + 1),
      reason: 'Explicit retry must bypass the automatic prompt cooldown',
    );
    delayedCheck = Completer();
    await resume();
    await notify('downloaded');
    delayedCheck.complete({'status': 'available'});
    delayedCheck = null;
    await settle();
    expect(find.text('Update ready'), findsOneWidget);
    await notify('downloading', downloaded: 99, total: 100);
    expect(
      find.text('Update ready'),
      findsOneWidget,
      reason: 'Ignore late progress',
    );
    status = 'downloaded';
    await resume();
    expect(find.byType(PlayUpdateCard), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    for (final size in [const Size(320, 640), const Size(640, 320)]) {
      tester.view.physicalSize = size;
      textScale = 1.6;
      await open();
      expect(tester.takeException(), isNull, reason: 'Card in shell at $size');
      await tester.ensureVisible(find.text('Restart'));
      await settle();
      expect(find.text('Restart').hitTestable(), findsOneWidget);
    }
    tester.view.physicalSize = const Size(384, 832);
    textScale = 1;
    await open();
    final pendingSave = Completer<bool>();
    final save = LocalWrites.run('update-test', () => pendingSave.future);
    failInstall = true;
    await tester.tap(find.text('Restart'));
    await settle();
    expect(calls.where((method) => method == 'complete'), isEmpty);
    pendingSave.complete(true);
    await save;
    await settle();
    expect(calls.last, 'complete');
    expect(find.text('Could not install update'), findsOneWidget);
    failInstall = false;
    var saveFails = true;
    await expectLater(
      LocalWrites.run('update-test', () async => !saveFails),
      throwsStateError,
    );
    await tester.tap(find.text('Restart'));
    await settle();
    expect(find.text('Could not save settings'), findsOneWidget);
    expect(calls.where((method) => method == 'complete'), hasLength(1));
    saveFails = false;
    await tester.tap(find.text('Restart'));
    await settle();
    expect(calls.where((method) => method == 'complete'), hasLength(2));
    expect(find.text('Installing update…'), findsOneWidget);
    await notify('failed');
    expect(find.text('Could not install update'), findsOneWidget);
    await tester.tap(find.text('Restart'));
    await settle();
    expect(calls.where((method) => method == 'complete'), hasLength(3));
    await tester.pumpWidget(const SizedBox.shrink());
    await repository.preferences.setString('language', 'bs');
    await open();
    expect(find.text('Ažuriranje je spremno'), findsOneWidget);
    expect(find.text('Ponovo pokreni'), findsOneWidget);
    await tester.tap(find.text('Kasnije'));
    await settle();
    expect(find.byType(PlayUpdateCard), findsNothing);
    await resume();
    expect(
      find.byType(PlayUpdateCard),
      findsNothing,
      reason: 'Later survives resume',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    failCheck = true;
    await open();
    expect(find.byType(PlayUpdateCard), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    calls.clear();
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await open();
    expect(calls, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('update card fits large text in both themes and languages', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final brightness in Brightness.values) {
      for (final bosnian in [false, true]) {
        for (final stage in PlayUpdateStage.values) {
          var actions = 0;
          var dismissals = 0;
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(brightness: brightness),
              home: MediaQuery(
                data: const MediaQueryData(
                  textScaler: TextScaler.linear(1.8),
                  disableAnimations: true,
                ),
                child: Scaffold(
                  body: SingleChildScrollView(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: PlayUpdateCard(
                        stage: stage,
                        bosnian: bosnian,
                        progress: .5,
                        onAction: () => actions++,
                        onDismiss: () => dismissals++,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          expect(
            tester.takeException(),
            isNull,
            reason: '$brightness/$bosnian/$stage',
          );
          if (stage != PlayUpdateStage.downloading &&
              stage != PlayUpdateStage.installing) {
            final action = find.text(
              stage == PlayUpdateStage.downloadFailed
                  ? (bosnian ? 'Pokušaj ponovo' : 'Try again')
                  : (bosnian ? 'Ponovo pokreni' : 'Restart'),
            );
            await tester.ensureVisible(action);
            await tester.pump();
            await tester.tap(action);
            expect(actions, 1);
            final later = find.text(bosnian ? 'Kasnije' : 'Later');
            await tester.ensureVisible(later);
            await tester.pump();
            await tester.tap(later);
            expect(dismissals, 1);
          }
        }
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
