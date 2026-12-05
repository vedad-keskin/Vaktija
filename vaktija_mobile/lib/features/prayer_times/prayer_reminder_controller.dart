import 'dart:async';

import 'package:flutter/foundation.dart';

import 'prayer_reminders.dart';
import 'prayer_repository.dart';
import 'prayer_widgets.dart';
import 'timetable.dart';

class PrayerReminderController extends ChangeNotifier {
  PrayerReminderController(
    this.repository, {
    required this.city,
    required this.method,
    required this.labels,
    PrayerReminders? reminders,
    PrayerWidgets? widgets,
    this.onSaveError,
  }) : _service = reminders ?? PrayerReminders(repository.preferences),
       _widgets = widgets ?? PrayerWidgets(repository),
       supported = reminders != null || PrayerReminders.supported {
    selection = {..._service.enabled};
    paused = _service.paused;
    retryTimes(notify: false);
    if (supported) {
      unawaited(checkStatus());
      if (selection.isNotEmpty) _queueSave(refresh: true);
    }
  }

  final PrayerRepository repository;
  final PrayerReminders _service;
  final PrayerWidgets _widgets;
  final bool supported;
  final VoidCallback? onSaveError;
  PrayerCity city;
  PrayerMethod? method;
  PrayerLabels labels;
  late Set<String> selection;
  late bool paused;
  Future<List<PrayerTime>>? _times;
  Future<List<PrayerTime>> get times => _times ??= method == null
      ? Future.value(const [])
      : _loadTimes(city, method!, repository.now());
  ReminderPermission? permission;
  String? error;
  bool saving = false;
  bool timetableNotification = false;
  bool savingTimetableNotification = false;
  Map<String, int> timetableColorPalette = const {};
  Map<TimetableNotificationOption, bool> timetableNotificationOptions = {
    for (final option in TimetableNotificationOption.values)
      option: option.defaultValue,
  };
  Map<TimetableNotificationOption, TimetableHighlightColor>
  timetableNotificationColors = {
    for (final option in [
      TimetableNotificationOption.highlightCurrent,
      TimetableNotificationOption.highlightNext,
    ])
      option: defaultTimetableHighlightColor(option),
  };
  bool _requested = false;
  bool _refresh = false;
  bool _requestingPermission = false;
  bool _disposed = false;
  int _revision = 0;
  int _statusCheck = 0;
  late String _day;

  void updateConfiguration(
    PrayerCity city,
    PrayerMethod? method,
    PrayerLabels labels, {
    bool refresh = false,
  }) {
    final changed =
        city != this.city ||
        method != this.method ||
        labels.bosnian != this.labels.bosnian;
    this.city = city;
    this.method = method;
    this.labels = labels;
    if (changed || _day != dayKey(repository.now())) retryTimes();
    if (supported && selection.isNotEmpty && (changed || refresh)) {
      _queueSave(refresh: refresh);
    }
  }

  void retryTimes({bool notify = true}) {
    final day = repository.now();
    _day = dayKey(day);
    _times = null;
    if (notify && !_disposed) notifyListeners();
  }

  Future<List<PrayerTime>> _loadTimes(
    PrayerCity city,
    PrayerMethod method,
    DateTime day,
  ) async {
    final today = await repository.load(city, method, day);
    List<PrayerTime>? yesterday;
    try {
      yesterday = await repository.load(city, method, sarajevoDay(day, -1));
    } catch (_) {
      // Today's prayer times remain useful when yesterday's cache is unavailable.
    }
    return calendarTimetable(day, yesterday: yesterday, today: today);
  }

  Future<void> checkStatus() async {
    if (!supported || _disposed) return;
    if (_day != dayKey(repository.now())) {
      retryTimes();
      if (selection.isNotEmpty) _queueSave(refresh: true);
    }
    final check = ++_statusCheck;
    try {
      if (PrayerWidgets.supported && !savingTimetableNotification) {
        final enabled = await PrayerWidgets.notificationEnabled;
        final options = await _widgets.notificationOptions();
        final colors = await _widgets.notificationColors();
        final palette = await _widgets.notificationColorPalette();
        if (!_disposed &&
            check == _statusCheck &&
            !savingTimetableNotification) {
          timetableNotification = enabled;
          timetableNotificationOptions = options;
          timetableNotificationColors = colors;
          timetableColorPalette = palette;
          notifyListeners();
        }
      }
      final result = await _service.checkPermission();
      if (_disposed || check != _statusCheck) return;
      final changed = result != permission;
      permission = result;
      if (changed) notifyListeners();
    } catch (failure) {
      debugPrint('Could not check notification settings: $failure');
    }
  }

  Future<ReminderPermission> requestPermission() async {
    if (!supported) return ReminderPermission.notifications;
    _statusCheck++;
    final result = await _service.requestPermission();
    if (!_disposed) {
      _statusCheck++;
      permission = result;
      notifyListeners();
    }
    return result;
  }

  Future<ReminderPermission> toggle(PrayerKind kind, PrayerReminder reminder) =>
      toggleKey(reminder.key(kind));

  Future<ReminderPermission> toggleKey(String key) async {
    final enabled = selection.contains(key);
    if (!enabled && permission != ReminderPermission.granted) {
      if (_requestingPermission) {
        return permission ?? ReminderPermission.notifications;
      }
      _requestingPermission = true;
      try {
        final result = await requestPermission();
        if (_disposed || result != ReminderPermission.granted) return result;
      } finally {
        _requestingPermission = false;
      }
    }
    if (_disposed) return ReminderPermission.granted;
    selection = {...selection};
    if (enabled) {
      selection.remove(key);
    } else {
      selection.add(key);
    }
    error = null;
    _queueSave();
    notifyListeners();
    return ReminderPermission.granted;
  }

  void setPaused(bool value) {
    if (!supported || paused == value) return;
    paused = value;
    error = null;
    _queueSave();
    notifyListeners();
  }

  Future<ReminderPermission> setTimetableNotification(bool enabled) async {
    if (!supported ||
        savingTimetableNotification ||
        (enabled && method == null)) {
      return ReminderPermission.notifications;
    }
    savingTimetableNotification = true;
    _statusCheck++;
    notifyListeners();
    try {
      if (enabled) {
        final permission = await _service.requestTimetablePermission();
        if (permission != ReminderPermission.granted) return permission;
      }
      if (_disposed) return ReminderPermission.notifications;
      await _widgets.setNotificationEnabled(enabled, city, method, labels);
      timetableNotification = enabled;
      return ReminderPermission.granted;
    } finally {
      savingTimetableNotification = false;
      _statusCheck++;
      if (!_disposed) notifyListeners();
    }
  }

  Future<Map<String, dynamic>> soundSettings() =>
      _service.soundSettings(labels);

  Future<void> setTimetableNotificationOption(
    TimetableNotificationOption option,
    bool value,
  ) async {
    if (!supported ||
        !timetableNotification ||
        savingTimetableNotification ||
        _disposed) {
      return;
    }
    savingTimetableNotification = true;
    _statusCheck++;
    notifyListeners();
    try {
      await _widgets.setNotificationOption(option, value);
      timetableNotificationOptions = {
        ...timetableNotificationOptions,
        option: value,
      };
    } finally {
      savingTimetableNotification = false;
      _statusCheck++;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> setTimetableNotificationColor(
    TimetableNotificationOption option,
    TimetableHighlightColor color,
  ) async {
    if (!supported ||
        !timetableNotification ||
        savingTimetableNotification ||
        _disposed) {
      return;
    }
    savingTimetableNotification = true;
    _statusCheck++;
    notifyListeners();
    try {
      await _widgets.setNotificationColor(option, color);
      timetableNotificationColors = {
        ...timetableNotificationColors,
        option: color,
      };
    } finally {
      savingTimetableNotification = false;
      _statusCheck++;
      if (!_disposed) notifyListeners();
    }
  }

  Future<bool> openSoundSettings() async {
    final opened = await _service.openSoundSettings(labels);
    if (!_disposed) await checkStatus();
    return opened;
  }

  void _queueSave({bool refresh = false}) {
    _requested = true;
    _refresh = _refresh || refresh;
    _revision++;
    if (!saving) unawaited(_save());
  }

  Future<void> _save() async {
    saving = true;
    try {
      while (_requested) {
        await Future<void>.delayed(Duration.zero);
        if (_disposed || method == null) return;
        _requested = false;
        final revision = _revision;
        final selected = selection;
        final selectedCity = city;
        final selectedMethod = method!;
        final selectedLabels = labels;
        final isPaused = paused;
        final refresh = _refresh;
        _refresh = false;
        try {
          await PrayerWidgets.initialize();
          if (_disposed) return;
          if (isPaused != _service.paused) {
            await _service.saveOptions(paused: isPaused);
          }
          await _service.save(
            selectedCity,
            selectedMethod,
            selectedLabels,
            selected,
            refresh: refresh,
          );
          if (!_disposed && revision == _revision) error = null;
        } catch (failure) {
          debugPrint('Could not update prayer reminders: $failure');
          if (!_disposed && revision == _revision) {
            selection = {..._service.enabled};
            paused = _service.paused;
            error = labels.bosnian
                ? 'Nije moguće sačuvati obavijest.'
                : 'Could not save the reminder.';
            onSaveError?.call();
          }
        }
        if (!_disposed) {
          notifyListeners();
          unawaited(checkStatus());
        }
      }
    } finally {
      saving = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
