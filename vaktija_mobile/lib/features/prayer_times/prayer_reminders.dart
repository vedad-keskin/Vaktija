import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:workmanager/workmanager.dart';

import '../calendar/occasions.dart';
import '../calendar/calendar_reminders.dart';
import 'prayer_repository.dart';
import 'timetable.dart';

enum PrayerReminder {
  thirtyBefore(30),
  tenBefore(10),
  onTime(0);

  const PrayerReminder(this.minutes);

  final int minutes;

  String key(PrayerKind kind) => '${kind.name}.$minutes';

  String label(PrayerLabels labels) => this == onTime
      ? (labels.bosnian ? 'U vrijeme' : 'At prayer time')
      : (labels.bosnian ? '$minutes min prije' : '$minutes min before');

  DateTime triggersAt(PrayerTime time) =>
      time.at.subtract(Duration(minutes: minutes));

  String notificationTitle(
    PrayerTime time,
    PrayerLabels labels, {
    bool fasting = false,
  }) {
    final kind = time.kind;
    if (fasting && (kind == PrayerKind.fajr || kind == PrayerKind.maghrib)) {
      final sehur = kind == PrayerKind.fajr;
      final name = sehur ? (labels.bosnian ? 'Sehur' : 'Suhoor') : 'Iftar';
      if (labels.bosnian) {
        if (this != onTime) return '$name je za $minutes min';
        return sehur ? 'Sehur je završen' : 'Vrijeme je za iftar';
      }
      if (this != onTime) {
        return '$name ${sehur ? 'ends' : 'begins'} in $minutes minutes';
      }
      return sehur ? 'Suhoor has ended' : 'It is time for iftar';
    }
    final prayer = kind != PrayerKind.sunrise && !kind.isNightMarker;
    final name = switch ((labels.bosnian, kind)) {
      (true, PrayerKind.fajr) => 'Sabah',
      (true, PrayerKind.lastthird) => 'Zadnja trećina noći',
      (false, PrayerKind.lastthird) => 'Last third of the night',
      _ => labels.prayer(time),
    };
    if (labels.bosnian) {
      final subject = prayer ? '$name namaz' : name;
      if (this != onTime) return '$subject nastupa za $minutes min';
      return switch (kind) {
        PrayerKind.sunrise => 'Sunce je izašlo',
        PrayerKind.midnight || PrayerKind.lastthird => '$name je nastupila',
        _ => '$subject je nastupio',
      };
    }
    final subject = prayer ? '$name prayer' : name;
    if (this != onTime) {
      final verb = kind == PrayerKind.sunrise || kind == PrayerKind.midnight
          ? 'is in'
          : 'begins in';
      return '$subject $verb $minutes minutes';
    }
    return switch (kind) {
      PrayerKind.sunrise => 'The sun has risen',
      PrayerKind.midnight => '$name has arrived',
      _ => '$subject has begun',
    };
  }
}

enum ReminderPermission { granted, notifications, exactAlarms }

class PrayerReminders {
  PrayerReminders(this.preferences)
    : enabled = _read(preferences)?.enabled ?? const {};

  static const _key = 'prayerReminders';
  static const syncTask = 'vaktija.reminders.sync';
  static const dailyTask = 'vaktija.reminders.daily';
  static const _icon = 'ic_prayer_notification';
  static const _channelId = 'prayer_reminders';
  static const _optionsKey = 'prayerReminderOptions';
  static final calendarTarget = ValueNotifier<String?>(null);
  static bool _launchHandled = false;
  static void openCalendarPayload(String? payload) {
    final parts = payload?.split('|');
    if (parts == null || parts.length != 4 || !parts[0].startsWith('calendar.'))
      return;
    final date = DateTime.tryParse(parts[3]);
    if (date != null && dayKey(date) == parts[3])
      calendarTarget.value = parts[3];
  }

  static final _notifications = FlutterLocalNotificationsPlugin();

  final SharedPreferences preferences;
  Set<String> enabled;
  Future<bool?>? _notificationRequest;

  Map<String, dynamic> get _options {
    try {
      return jsonDecode(preferences.getString(_optionsKey) ?? '{}')
          as Map<String, dynamic>;
    } on FormatException {
      return const {};
    } on TypeError {
      return const {};
    }
  }

  bool get paused => _options['paused'] == true;

  static _ReminderConfiguration? _effective(SharedPreferences preferences) {
    final prayer = _read(preferences);
    final fasting = _read(preferences, key: 'fastingWidgetReminders');
    final occasion = _read(preferences, key: 'occasionWidgetReminders');
    final config = fasting != null && fasting.enabled.isNotEmpty
        ? fasting
        : occasion != null && occasion.enabled.isNotEmpty
        ? occasion
        : prayer ?? fasting ?? occasion;
    if (config == null) return null;
    return _ReminderConfiguration(config.city, config.method, config.bosnian, {
      ...?prayer?.enabled,
      ...?fasting?.enabled,
      ...?occasion?.enabled,
    });
  }

  static Future<void> initialize(PrayerLabels labels) async {
    await _notifications.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings(_icon),
      ),
      onDidReceiveNotificationResponse: (response) =>
          openCalendarPayload(response.payload),
    );
    if (!_launchHandled) {
      _launchHandled = true;
      final launch = await _notifications.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true)
        openCalendarPayload(launch?.notificationResponse?.payload);
    }
    await _android.createNotificationChannel(
      AndroidNotificationChannel(
        _channelId,
        labels.bosnian ? 'Namaska vremena' : 'Prayer reminders',
        importance: Importance.high,
        showBadge: false,
      ),
    );
  }

  static bool get supported => !kIsWeb && Platform.isAndroid;

  static AndroidFlutterLocalNotificationsPlugin get _android => _notifications
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >()!;

  Future<ReminderPermission> checkPermission() => _permission(prompt: false);

  Future<ReminderPermission> requestPermission() => _permission(prompt: true);

  Future<ReminderPermission> requestTimetablePermission() =>
      _permission(prompt: true, channelId: 'prayer_timetable');

  Future<ReminderPermission> _permission({
    required bool prompt,
    String channelId = _channelId,
  }) async {
    if (!await _notificationAccess(prompt: prompt)) {
      return ReminderPermission.notifications;
    }
    final channels = await _android.getNotificationChannels();
    if (channels?.any(
          (channel) =>
              channel.id == channelId && channel.importance == Importance.none,
        ) ==
        true) {
      return ReminderPermission.notifications;
    }
    if (await _android.canScheduleExactNotifications() != true &&
        (!prompt || await _android.requestExactAlarmsPermission() != true)) {
      return ReminderPermission.exactAlarms;
    }
    return ReminderPermission.granted;
  }

  Future<bool> _notificationAccess({required bool prompt}) async {
    if (await _android.areNotificationsEnabled() == true) return true;
    if (!prompt) return false;
    final pending = _notificationRequest;
    if (pending != null) return await pending == true;
    final request = _android.requestNotificationsPermission();
    _notificationRequest = request;
    try {
      return await request == true;
    } finally {
      _notificationRequest = null;
    }
  }

  Future<void> saveOptions({required bool paused}) async {
    final raw = jsonEncode({'paused': paused});
    final previous = preferences.getString(_optionsKey);
    if (raw == previous) return;
    final anyEnabled = _effective(preferences)?.enabled.isNotEmpty == true;
    final wasActive = anyEnabled && !this.paused;
    try {
      if (!await preferences.setString(_optionsKey, raw)) {
        throw StateError('Could not save notification settings');
      }
      await _setDailyRefresh(anyEnabled && !paused);
      if (paused) await _cancelReminderRequests();
      await enqueueRefresh();
    } catch (_) {
      if (previous == null) {
        await preferences.remove(_optionsKey);
      } else {
        await preferences.setString(_optionsKey, previous);
      }
      await _setDailyRefresh(wasActive);
      rethrow;
    }
  }

  Future<Map<String, dynamic>> soundSettings(PrayerLabels labels) async {
    await initialize(labels);
    final result = await const MethodChannel(
      'vaktija/app',
    ).invokeMapMethod<String, dynamic>('getReminderSound');
    return result ?? const {};
  }

  Future<bool> openSoundSettings(PrayerLabels labels) async {
    if (!await _notificationAccess(prompt: true)) return false;
    await initialize(labels);
    await const MethodChannel(
      'vaktija/app',
    ).invokeMethod<void>('openNotificationSettings', {'channelId': _channelId});
    return true;
  }

  static NotificationDetails _details(PrayerLabels labels) =>
      NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          labels.bosnian ? 'Namaska vremena' : 'Prayer reminders',
          icon: _icon,
          importance: Importance.high,
          priority: Priority.high,
          color: const Color(0xff256047),
          category: AndroidNotificationCategory.reminder,
          channelShowBadge: false,
        ),
      );

  static Future<void> _cancelReminderRequests() async {
    for (final request in await _notifications.pendingNotificationRequests()) {
      await _notifications.cancel(id: request.id);
    }
  }

  Future<void> save(
    PrayerCity city,
    PrayerMethod method,
    PrayerLabels labels,
    Set<String> selection, {
    bool refresh = false,
  }) async {
    await _migrateCalendarReminders(preferences);
    final config = _ReminderConfiguration(
      city.id,
      method,
      labels.bosnian,
      expandCalendarReminders(selection),
    );
    final raw = config.encode();
    final previous = preferences.getString(_key);
    final changed = raw != previous;
    if (!changed && !refresh) return;
    final wasActive = _effective(preferences)?.enabled.isNotEmpty == true;
    var dailyRefreshChanged = false;
    try {
      if (changed && !await preferences.setString(_key, raw)) {
        throw StateError('Could not save prayer reminders');
      }
      final active = _effective(preferences)?.enabled.isNotEmpty == true;
      if (active != wasActive) {
        await _setDailyRefresh(active && !paused);
        dailyRefreshChanged = true;
      }
      await enqueueRefresh();
    } catch (_) {
      if (changed) await _restore(previous);
      if (dailyRefreshChanged) {
        try {
          await _setDailyRefresh(wasActive && !paused);
        } catch (error) {
          debugPrint('Could not restore the reminder refresh: $error');
        }
      }
      rethrow;
    }
    enabled = config.enabled;
  }

  Future<void> _setDailyRefresh(bool active) => active
      ? Workmanager().registerPeriodicTask(
          dailyTask,
          dailyTask,
          frequency: const Duration(days: 1),
          initialDelay: const Duration(days: 1),
          existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
        )
      : Workmanager().cancelByUniqueName(dailyTask);

  Future<void> _restore(String? raw) async {
    if (raw == null) {
      await preferences.remove(_key);
    } else {
      await preferences.setString(_key, raw);
    }
  }

  static Future<void> enqueueRefresh() => Workmanager().registerOneOffTask(
    syncTask,
    syncTask,
    existingWorkPolicy: ExistingWorkPolicy.append,
  );

  static _ReminderConfiguration? _read(
    SharedPreferences preferences, {
    String key = _key,
  }) {
    final raw = preferences.getString(key);
    if (raw == null) return null;
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      return _ReminderConfiguration(
        data['city'] as int,
        PrayerMethod.values.byName(data['method'] as String),
        data['bosnian'] as bool,
        expandCalendarReminders(
          (data['enabled'] as List).cast<String>().toSet(),
        ),
      );
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  static Future<void> _migrateCalendarReminders(
    SharedPreferences preferences,
  ) async {
    final raw = preferences.getString(_key);
    if (raw == null ||
        !RegExp(
          r'calendar\.(qadr|sacredMonths)\.(dayBefore|onDate)|calendar\.qadr\.(21|23|25|27|29)\.atMaghrib',
        ).hasMatch(raw)) {
      return;
    }
    final config = _read(preferences);
    if (config == null) return;
    const backup = 'calendarReminders.groupedBackup';
    if (!preferences.containsKey(backup) &&
        !await preferences.setString(backup, raw)) {
      throw StateError('Could not back up grouped calendar reminders');
    }
    if (!await preferences.setString(_key, config.encode())) {
      throw StateError('Could not migrate grouped calendar reminders');
    }
  }

  static Future<bool> refresh(PrayerRepository repository) async {
    await _migrateCalendarReminders(repository.preferences);
    final config = _effective(repository.preferences);
    if (config == null) return true;
    final service = PrayerReminders(repository.preferences);
    final paused = service.paused;
    final options = repository.preferences.getString(_optionsKey);
    final fastingRaw = repository.preferences.getString(
      'fastingWidgetReminders',
    );
    final occasionRaw = repository.preferences.getString(
      'occasionWidgetReminders',
    );
    final fasting =
        _read(repository.preferences, key: 'fastingWidgetReminders')?.enabled ??
        const <String>{};
    final labels = repository.catalog.labels(config.bosnian);
    await initialize(labels);
    final now = repository.now();
    final hour12 = repository.preferences.getString('clock') == '12';
    final identity = hour12 ? '${config.identity}.12' : config.identity;
    for (final request in await _notifications.pendingNotificationRequests()) {
      final parts = request.payload?.split('|');
      if (paused ||
          parts == null ||
          (parts.length != 3 && parts.length != 4) ||
          parts[0] != (parts.length == 4 ? 'calendar.$identity' : identity) ||
          !config.enabled.contains(parts[1]) ||
          (int.tryParse(parts[2]) ?? 0) <= now.millisecondsSinceEpoch) {
        await _notifications.cancel(id: request.id);
      }
    }
    final alerts =
        !paused &&
        config.enabled.isNotEmpty &&
        await _android.areNotificationsEnabled() == true &&
        await _android.canScheduleExactNotifications() == true;
    if (!alerts) return true;

    if (config.enabled.any((key) => key.startsWith('calendar.'))) {
      final calendar = OccasionRepository(repository.preferences);
      try {
        await calendar.open();
        await Future.wait([
          for (final year in {now.year - 1, now.year, now.year + 1})
            calendar.refresh(year, now),
          calendar.refreshHijri(now),
        ]);
        final maghrib = <String, DateTime>{};
        for (final event in calendar.occasions.where(
          (event) => event.evening,
        )) {
          final target = CalendarTarget.forEvent(event, calendar.hijri);
          if (!config.enabled.contains(CalendarReminder.onDate.key(target)) ||
              calendarDate(event.start).isBefore(calendarDate(now)) ||
              event.start.difference(calendarDate(now)).inDays > 366) {
            continue;
          }
          final times = await repository.load(
            repository.catalog.city(config.city),
            config.method,
            event.start,
          );
          maghrib[dayKey(event.start)] = times
              .firstWhere((time) => time.kind == PrayerKind.maghrib)
              .at;
        }
        await repository.preferences.reload();
        if (_effective(repository.preferences)?.encode() != config.encode() ||
            repository.preferences.getString('fastingWidgetReminders') !=
                fastingRaw ||
            repository.preferences.getString('occasionWidgetReminders') !=
                occasionRaw ||
            (repository.preferences.getString('clock') == '12') != hour12 ||
            repository.preferences.getString(_optionsKey) != options) {
          return true;
        }
        final alarms = calendarAlarms(
          calendar,
          config.enabled,
          now,
          config.bosnian,
          maghrib: maghrib,
        );
        final ids = alarms.map((alarm) => alarm.id).toSet();
        for (final request
            in await _notifications.pendingNotificationRequests()) {
          if (request.payload?.startsWith('calendar.') == true &&
              !ids.contains(request.id)) {
            await _notifications.cancel(id: request.id);
          }
        }
        for (final alarm in alarms) {
          await _notifications.zonedSchedule(
            id: alarm.id,
            title: alarm.title,
            body:
                '${labels.date(alarm.event.start)}${alarm.reminder == CalendarReminder.onDate && alarm.target.evening ? ' · ${formatClock(alarm.trigger, hour12: hour12)}' : ''}',
            scheduledDate: alarm.trigger,
            notificationDetails: _details(labels),
            androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
            payload:
                'calendar.$identity|${alarm.key}|${alarm.trigger.millisecondsSinceEpoch}|${dayKey(alarm.event.start)}',
          );
        }
      } finally {
        calendar.dispose();
      }
    }
    final city = repository.catalog.city(config.city);
    final zone = tz.getLocation(sarajevoZone);
    final details = _details(labels);
    // ponytail: A week of dated alarms covers normal background refresh delays.
    // If Android postpones refresh longer, opening the app replenishes the schedule.
    // Yesterday's times can contain tonight's upcoming night markers.
    for (var offset = -1; offset <= 7; offset++) {
      final day = sarajevoDay(now, offset);
      final dayNumber =
          DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch ~/
          Duration.millisecondsPerDay;
      final List<PrayerTime> times;
      try {
        times = await repository.load(city, config.method, day);
      } catch (error) {
        // Keep previously scheduled alarms and try again on the next refresh.
        debugPrint('Could not load reminder times for ${dayKey(day)}: $error');
        if (offset == -1) continue;
        return false;
      }
      await repository.preferences.reload();
      if (_effective(repository.preferences)?.encode() != config.encode() ||
          repository.preferences.getString('fastingWidgetReminders') !=
              fastingRaw ||
          repository.preferences.getString('occasionWidgetReminders') !=
              occasionRaw ||
          (repository.preferences.getString('clock') == '12') != hour12 ||
          repository.preferences.getString(_optionsKey) != options) {
        return true;
      }
      for (final time in times) {
        final clock = hour12
            ? formatClock(time.at, hour12: true)
            : '${padTime(time.at.hour)}:${padTime(time.at.minute)}';
        for (final reminder in PrayerReminder.values) {
          final key = reminder.key(time.kind);
          if (!config.enabled.contains(key)) continue;
          final trigger = reminder.triggersAt(time);
          if (!trigger.isAfter(repository.now())) continue;
          final payload = '$identity|$key|${trigger.millisecondsSinceEpoch}';
          final id =
              dayNumber * 100 +
              time.kind.index * 10 +
              (reminder == PrayerReminder.onTime
                  ? 0
                  : reminder == PrayerReminder.tenBefore
                  ? 1
                  : 2);
          await _notifications.zonedSchedule(
            id: id,
            title: reminder.notificationTitle(
              time,
              labels,
              fasting: fasting.contains(key),
            ),
            body: '${city.name} · $clock',
            scheduledDate: tz.TZDateTime.from(trigger, zone),
            notificationDetails: details,
            androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
            payload: payload,
          );
        }
      }
    }
    return true;
  }
}

class _ReminderConfiguration {
  const _ReminderConfiguration(
    this.city,
    this.method,
    this.bosnian,
    this.enabled,
  );

  final int city;
  final PrayerMethod method;
  final bool bosnian;
  final Set<String> enabled;

  String get identity =>
      '$city.${method.name}.${bosnian ? 'bs' : 'en'}'
      '${method == PrayerMethod.angle ? '.praytimes-v2' : ''}';

  String encode() => jsonEncode({
    'city': city,
    'method': method.name,
    'bosnian': bosnian,
    'enabled': enabled.toList()..sort(),
  });
}
