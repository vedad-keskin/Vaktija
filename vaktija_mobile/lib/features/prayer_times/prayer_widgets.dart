import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import 'prayer_reminders.dart';
import 'prayer_repository.dart';
import 'timetable.dart';
import '../calendar/occasions.dart';
import '../calendar/occasion_widget_data.dart';

const _configurationKey = 'vaktija.widgets.configuration';
const _workTag = 'vaktija.widgets';
const _syncTask = 'vaktija.widgets.sync';
const _dailyTask = 'vaktija.widgets.daily';
const _notificationKey = 'vaktija.notification.enabled';
const _notificationReceiver =
    'com.vaktija.app.widgets.PrayerTimetableNotification';
const _providers = [
  'com.vaktija.app.widgets.PrayerListWidget',
  'com.vaktija.app.widgets.PrayerGridWidget',
  'com.vaktija.app.widgets.PrayerCountdownWidget',
  'com.vaktija.app.widgets.OccasionCountdownWidget',
  'com.vaktija.app.widgets.FastingCountdownWidget',
  'com.vaktija.app.widgets.PrayerChecklistWidget',
];

enum TimetableNotificationOption {
  highlightCurrent,
  highlightNext,
  includeNightTimes;

  bool get defaultValue => false;
  String get preferenceKey => 'vaktija.notification.$name';
}

enum TimetableHighlightColor { system, blue, green, amber, red }

TimetableHighlightColor defaultTimetableHighlightColor(
  TimetableNotificationOption option,
) => option == TimetableNotificationOption.highlightCurrent
    ? TimetableHighlightColor.blue
    : TimetableHighlightColor.green;

class PrayerWidgetConfiguration {
  const PrayerWidgetConfiguration(
    this.city,
    this.method,
    this.bosnian, {
    this.hour12 = false,
  });

  final PrayerCity city;
  final PrayerMethod? method;
  final bool bosnian;
  final bool hour12;

  String get key =>
      '${city.id}.${method?.name ?? 'setup'}.${bosnian ? 'bs' : 'en'}';

  bool sameSelection(PrayerWidgetConfiguration? other) =>
      other?.key == key && other?.hour12 == hour12;

  Map<String, Object?> toJson() => {
    'version': 1,
    'key': key,
    'city': city.id,
    'cityName': city.name,
    'method': method?.name,
    'language': bosnian ? 'bs' : 'en',
    'hour12': hour12,
    'timezone': sarajevoZone,
  };

  static PrayerWidgetConfiguration? parse(String? raw, PrayerCatalog catalog) {
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final city = catalog.city(json['city'] as int);
      final method = switch (json['method']) {
        'angle' => PrayerMethod.angle,
        'iz' => PrayerMethod.iz,
        null => null,
        _ => throw const FormatException('Unknown widget prayer method'),
      };
      final language = json['language'];
      final configuration = PrayerWidgetConfiguration(
        city,
        method,
        language == 'bs',
        hour12: json['hour12'] == true,
      );
      if (json['version'] != 1 ||
          json['timezone'] != sarajevoZone ||
          json['city'] != city.id ||
          !['bs', 'en'].contains(language) ||
          json['key'] != configuration.key) {
        return null;
      }
      return configuration;
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }
}

Map<String, Object?> prayerWidgetDay(
  PrayerWidgetConfiguration configuration,
  PrayerLabels labels,
  DateTime day,
  List<PrayerTime> times, {
  List<PrayerTime>? calendarTimes,
  bool calendarComplete = true,
}) {
  final date = dayKey(day);
  final lookup = {for (final time in times) time.kind: time};
  final title = labels.date(day);
  final comma = title.indexOf(',');
  return {
    'version': 2,
    'configuration': configuration.key,
    'day': date,
    'weekday': title.substring(0, comma),
    'date': title.substring(comma + 1).trim(),
    'shortDate': '${padTime(day.day)}.${padTime(day.month)}.${day.year}.',
    'rows': [
      for (final kind in PrayerKind.values)
        _widgetPrayer(kind, lookup[kind], labels, day, configuration.hour12),
    ],
    if (calendarTimes != null)
      'calendarRows': [
        for (final time in calendarTimes)
          _widgetPrayer(time.kind, time, labels, day, configuration.hour12),
      ],
    if (calendarTimes != null) 'calendarComplete': calendarComplete,
  };
}

Map<String, Object?> _widgetPrayer(
  PrayerKind kind,
  PrayerTime? time,
  PrayerLabels labels,
  DateTime day,
  bool hour12,
) {
  final eventDate = time == null ? null : dayKey(time.at);
  final nextDate = dayKey(sarajevoDay(day, 1));
  if (time != null &&
      eventDate != dayKey(day) &&
      !(kind.isNightMarker && eventDate == nextDate)) {
    throw const FormatException('Widget event belongs to a different date');
  }
  return {
    'kind': kind.name,
    'name': labels.prayer(time ?? PrayerTime(kind, sarajevoAt(day, 720))),
    'time': time == null
        ? null
        : hour12
        ? formatClock(time.at, hour12: true)
        : '${padTime(time.at.hour)}:${padTime(time.at.minute)}',
    'at': time?.at.toUtc().toIso8601String(),
    'eventDate': time == null ? labels.date(day) : labels.date(time.at),
    'nextDay': eventDate == nextDate,
  };
}

@pragma('vm:entry-point')
void prayerWidgetDispatcher() {
  Workmanager().executeTask((task, input) async {
    try {
      if (task == PrayerReminders.dailyTask) {
        await PrayerReminders.enqueueRefresh();
        return true;
      }
      final reminders = task == PrayerReminders.syncTask;
      if (!reminders && task != _syncTask && task != _dailyTask) return true;
      final preferences = await SharedPreferences.getInstance();
      await preferences.reload();
      final catalog = await PrayerCatalog.load();
      final repository = PrayerRepository(catalog, preferences);
      return reminders
          ? await PrayerReminders.refresh(repository)
          : await PrayerWidgets(repository).refresh();
    } catch (error, stack) {
      debugPrint('Prayer background update failed for $task: $error\n$stack');
      return false;
    }
  });
}

@pragma('vm:entry-point')
Future<void> prayerWidgetLifecycle(Uri? uri) async {
  if (uri?.scheme != 'vaktija' ||
      !['widgets', 'maintenance'].contains(uri?.host)) {
    return;
  }
  await PrayerWidgets.requestRefresh();
  if (uri!.host == 'maintenance') {
    final preferences = await SharedPreferences.getInstance();
    await preferences.reload();
    await PrayerReminders.enqueueRefresh();
  }
}

class PrayerWidgets {
  PrayerWidgets(this.repository);

  final PrayerRepository repository;
  Future<void> _configurationWrites = Future.value();
  static Future<void>? _initialization;

  static bool get supported => !kIsWeb && Platform.isAndroid;

  static Future<bool> get notificationEnabled async =>
      await HomeWidget.getWidgetData<bool>(_notificationKey) == true;

  Future<Map<TimetableNotificationOption, bool>> notificationOptions() async =>
      {
        for (final option in TimetableNotificationOption.values)
          option:
              await HomeWidget.getWidgetData<bool>(option.preferenceKey) ??
              option.defaultValue,
      };

  Future<Map<String, int>> notificationColorPalette() async =>
      await const MethodChannel(
        'vaktija/app',
      ).invokeMapMethod<String, int>('getTimetableHighlightColors') ??
      const {};

  Future<void> setNotificationOption(
    TimetableNotificationOption option,
    bool value,
  ) => _saveNotificationValue(option.preferenceKey, value);

  Future<Map<TimetableNotificationOption, TimetableHighlightColor>>
  notificationColors() async {
    final result = <TimetableNotificationOption, TimetableHighlightColor>{};
    for (final option in [
      TimetableNotificationOption.highlightCurrent,
      TimetableNotificationOption.highlightNext,
    ]) {
      final name = await HomeWidget.getWidgetData<String>(
        '${option.preferenceKey}Color',
      );
      result[option] = TimetableHighlightColor.values.firstWhere(
        (color) => color.name.toUpperCase() == name,
        orElse: () => defaultTimetableHighlightColor(option),
      );
    }
    return result;
  }

  Future<void> setNotificationColor(
    TimetableNotificationOption option,
    TimetableHighlightColor color,
  ) {
    if (option == TimetableNotificationOption.includeNightTimes) {
      throw ArgumentError.value(option);
    }
    return _saveNotificationValue(
      '${option.preferenceKey}Color',
      color.name.toUpperCase(),
    );
  }

  Future<void> _saveNotificationValue<T>(String key, T value) async {
    final previous = await HomeWidget.getWidgetData<T>(key);
    if (await HomeWidget.saveWidgetData(key, value) != true) {
      throw StateError('Could not save the timetable notification option');
    }
    try {
      await HomeWidget.updateWidget(
        qualifiedAndroidName: _notificationReceiver,
      );
    } catch (_) {
      await HomeWidget.saveWidgetData(key, previous);
      rethrow;
    }
  }

  static Future<bool> _hasConsumers() async =>
      await notificationEnabled ||
      (await HomeWidget.getInstalledWidgets()).isNotEmpty;

  Future<void> setNotificationEnabled(
    bool enabled,
    PrayerCity city,
    PrayerMethod? method,
    PrayerLabels labels,
  ) async {
    await initialize();
    final previous = await notificationEnabled;
    if (await HomeWidget.saveWidgetData(_notificationKey, enabled) != true) {
      throw StateError('Could not save the timetable notification');
    }
    try {
      if (enabled) {
        await configure(
          city,
          method,
          labels,
          hour12: repository.preferences.getString('clock') == '12',
        );
        if (!await refresh()) {
          throw StateError('Could not prepare the timetable notification');
        }
      } else {
        await HomeWidget.updateWidget(
          qualifiedAndroidName: _notificationReceiver,
        );
        if (!await _hasConsumers()) await Workmanager().cancelByTag(_workTag);
      }
    } catch (_) {
      await HomeWidget.saveWidgetData(_notificationKey, previous);
      await HomeWidget.updateWidget(
        qualifiedAndroidName: _notificationReceiver,
      );
      if (!await _hasConsumers()) await Workmanager().cancelByTag(_workTag);
      rethrow;
    }
  }

  static Future<void> initialize() async {
    if (!supported) return;
    try {
      await (_initialization ??= (() async {
        await Workmanager().initialize(prayerWidgetDispatcher);
        await HomeWidget.registerInteractivityCallback(prayerWidgetLifecycle);
      })());
    } catch (_) {
      _initialization = null;
      rethrow;
    }
  }

  static Future<void> requestRefresh() async {
    if (!supported) return;
    if (!await _hasConsumers()) return;
    await Workmanager().registerPeriodicTask(
      _dailyTask,
      _dailyTask,
      frequency: const Duration(days: 1),
      initialDelay: const Duration(days: 1),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      tag: _workTag,
    );
    await Workmanager().registerOneOffTask(
      _syncTask,
      _syncTask,
      existingWorkPolicy: ExistingWorkPolicy.keep,
      backoffPolicy: BackoffPolicy.exponential,
      backoffPolicyDelay: const Duration(minutes: 1),
      tag: _workTag,
    );
  }

  Future<void> configure(
    PrayerCity city,
    PrayerMethod? method,
    PrayerLabels labels, {
    bool hour12 = false,
  }) async {
    if (!supported) return;
    final configuration = PrayerWidgetConfiguration(
      city,
      method,
      labels.bosnian,
      hour12: hour12,
    );
    try {
      await initialize();
      // Keep configuration writes ordered while background dates are prepared.
      _configurationWrites = _configurationWrites
          .catchError((Object error) {
            debugPrint('Could not save the previous widget selection: $error');
          })
          .then((_) async {
            await HomeWidget.saveWidgetData(
              _configurationKey,
              jsonEncode(configuration.toJson()),
            );
            await _publishOccasions();
            await _updateProviders();
          });
      await _configurationWrites;
      if (!await _hasConsumers()) return;
      await requestRefresh();
      await repository.preferences.reload();
      if (method != null) {
        await _publishDay(configuration, repository.now());
        await _updateProviders();
      }
    } catch (error, stack) {
      debugPrint('Could not synchronize prayer widgets: $error\n$stack');
    }
  }

  Future<bool> refresh() async {
    if (!await _hasConsumers()) return true;
    await _publishOccasions(refresh: true);
    final configuration = await _readConfiguration();
    if (configuration?.method == null) {
      await _updateProviders();
      return true;
    }
    final active = configuration!;
    final day = repository.now();
    await _updateProviders();
    var complete = true;
    for (var offset = -1; offset <= 7; offset++) {
      if (!active.sameSelection(await _readConfiguration())) return false;
      if (!await _hasConsumers()) return true;
      try {
        final prepared = await _publishDay(active, sarajevoDay(day, offset));
        complete = complete && prepared;
        if (offset == 0) await _updateProviders();
      } catch (error) {
        complete = false;
        await HomeWidget.saveWidgetData(
          'vaktija.widgets.failure.${active.key}.${dayKey(sarajevoDay(day, offset))}',
          true,
        );
        debugPrint(
          'Could not prepare widget date ${dayKey(sarajevoDay(day, offset))}: $error',
        );
        // Retry through WorkManager if publishing the locally calculated data fails.
        break;
      }
    }
    await _updateProviders();
    if (repository.preferences.containsKey('fastingWidgetReminders') ||
        repository.preferences.containsKey('occasionWidgetReminders')) {
      await repository.preferences.reload();
      complete = await PrayerReminders.refresh(repository) && complete;
    }
    return complete && active.sameSelection(await _readConfiguration());
  }

  Future<void> preparePreview(
    PrayerCity city,
    PrayerMethod? method,
    PrayerLabels labels, {
    bool hour12 = false,
  }) async {
    if (!supported) return;
    await configure(city, method, labels, hour12: hour12);
    if (method == null) return;
    final configuration = PrayerWidgetConfiguration(
      city,
      method,
      labels.bosnian,
      hour12: hour12,
    );
    // The gallery also needs real data before the first widget is installed.
    final day = repository.now();
    await _publishDay(configuration, sarajevoDay(day, -1));
    await _publishDay(configuration, day);
    await _publishDay(configuration, sarajevoDay(day, 1));
  }

  Future<PrayerWidgetConfiguration?> _readConfiguration() async =>
      PrayerWidgetConfiguration.parse(
        await HomeWidget.getWidgetData<String>(_configurationKey),
        repository.catalog,
      );

  Future<void> _publishOccasions({bool refresh = false}) async {
    final calendar = OccasionRepository(repository.preferences);
    try {
      await calendar.open();
      Future<void> publish() => HomeWidget.saveWidgetData(
        'vaktija.widgets.occasions',
        jsonEncode(occasionWidgetEntries(calendar.occasions, calendar.hijri)),
      ).then((_) {});
      await publish();
      if (refresh) {
        final now = repository.now();
        await Future.wait([
          calendar.refresh(now.year, now),
          calendar.refresh(now.year + 1, now),
          calendar.refreshHijri(now),
        ]);
        await publish();
      }
    } finally {
      calendar.dispose();
    }
  }

  Future<bool> _publishDay(
    PrayerWidgetConfiguration configuration,
    DateTime day,
  ) async {
    final localDay = sarajevoDay(day);
    final times = await repository.load(
      configuration.city,
      configuration.method!,
      localDay,
    );
    List<PrayerTime>? yesterday;
    try {
      yesterday = await repository.load(
        configuration.city,
        configuration.method!,
        sarajevoDay(localDay, -1),
      );
    } catch (error) {
      debugPrint('Could not load the previous night for the widget: $error');
    }
    final payload = prayerWidgetDay(
      configuration,
      repository.catalog.labels(configuration.bosnian),
      localDay,
      times,
      calendarTimes: calendarTimetable(
        localDay,
        yesterday: yesterday,
        today: times,
      ),
      calendarComplete:
          times.length == PrayerKind.values.length &&
          yesterday?.length == PrayerKind.values.length,
    );
    final previousIsha = yesterday
        ?.where((time) => time.kind == PrayerKind.isha)
        .firstOrNull;
    if (previousIsha != null) {
      payload['previousIsha'] = previousIsha.at.toUtc().toIso8601String();
    }
    await HomeWidget.saveWidgetData(
      'vaktija.widgets.day.${configuration.key}.${dayKey(localDay)}',
      jsonEncode(payload),
    );
    await HomeWidget.saveWidgetData<bool>(
      'vaktija.widgets.failure.${configuration.key}.${dayKey(localDay)}',
      null,
    );
    return times.length == PrayerKind.values.length &&
        yesterday?.length == PrayerKind.values.length;
  }

  Future<void> _updateProviders() async {
    for (final provider in _providers) {
      await HomeWidget.updateWidget(qualifiedAndroidName: provider);
    }
    await HomeWidget.updateWidget(qualifiedAndroidName: _notificationReceiver);
  }
}
