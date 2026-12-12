import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/vaktija_palette.dart';
import 'prayer_reminders.dart';
import 'prayer_repository.dart';
import 'prayer_timetable_view.dart';
import 'prayer_reminder_controller.dart';
import 'timetable.dart';

class PrayerPage extends StatefulWidget {
  const PrayerPage({
    super.key,
    required this.repository,
    required this.city,
    required this.method,
    required this.labels,
    this.hour12 = false,
    this.reminders,
    this.reminderController,
    this.active = true,
    this.fullscreen = false,
    this.fullscreenMotion,
    this.fullscreenRowsMotion,
    required this.onEnterFullscreen,
    required this.onExitFullscreen,
  });

  final PrayerRepository repository;
  final PrayerCity city;
  final PrayerMethod? method;
  final PrayerLabels labels;
  final bool hour12;
  final PrayerReminders? reminders;
  final PrayerReminderController? reminderController;
  final bool active;
  final bool fullscreen;
  final Animation<double>? fullscreenMotion;
  final Animation<double>? fullscreenRowsMotion;
  final VoidCallback onEnterFullscreen, onExitFullscreen;

  @override
  State<PrayerPage> createState() => _PrayerPageState();
}

class _PrayerPageState extends State<PrayerPage> with WidgetsBindingObserver {
  late DateTime _now;
  final _days = <String, AsyncSnapshot<List<PrayerTime>>>{};
  final _regularScroll = ScrollController();
  final _countdownKey = GlobalKey();
  double _regularOffset = 0;
  Timer? _clock;
  String? _reminderError, _lastReminderError;
  Timer? _confirmationTimer;
  String? _reminderMessage;
  ({String key, bool enabled, String message})? _pendingReminder;
  int _reminderTap = 0;
  late final _reminderController =
      widget.reminderController ??
      PrayerReminderController(
        widget.repository,
        city: widget.city,
        method: widget.method,
        labels: widget.labels,
        reminders: widget.reminders,
      );

  bool get _supportsReminders => _reminderController.supported;

  void _remindersChanged() {
    if (!mounted) return;
    final error = _reminderController.error;
    if (widget.active && error != null && error != _lastReminderError) {
      _reminderError = error;
    }
    if (error == null && _lastReminderError != null) _reminderError = null;
    _lastReminderError = error;
    final pending = _pendingReminder;
    if (pending != null && !_reminderController.saving) {
      _pendingReminder = null;
      if (widget.active &&
          error == null &&
          _reminderController.selection.contains(pending.key) ==
              pending.enabled) {
        _reminderMessage = pending.message;
        _confirmationTimer?.cancel();
        _confirmationTimer = Timer(const Duration(seconds: 2), () {
          if (mounted) setState(() => _reminderMessage = null);
        });
      }
    }
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _now = widget.repository.now();
    _loadWindow();
    _reminderController.addListener(_remindersChanged);
    _syncClock();
  }

  void _syncClock() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (!widget.active ||
        (lifecycle != null && lifecycle != AppLifecycleState.resumed)) {
      _clock?.cancel();
      _clock = null;
    } else if (_clock == null) {
      _tick();
      _clock = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    }
  }

  void _tick() {
    final now = widget.repository.now();
    setState(() {
      final newDay = dayKey(now) != dayKey(_now);
      _now = now;
      if (newDay) _loadWindow(retry: true);
    });
  }

  @override
  void didUpdateWidget(PrayerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active ||
        widget.city != oldWidget.city ||
        widget.method != oldWidget.method ||
        widget.labels.bosnian != oldWidget.labels.bosnian) {
      _clearReminderConfirmation();
    }
    if (widget.fullscreen &&
        !oldWidget.fullscreen &&
        _regularScroll.hasClients) {
      _regularOffset = _regularScroll.offset;
    }
    if (widget.city != oldWidget.city ||
        widget.method != oldWidget.method ||
        widget.repository != oldWidget.repository) {
      _days.clear();
      _now = widget.repository.now();
      _loadWindow();
    }
    if (widget.city != oldWidget.city ||
        widget.method != oldWidget.method ||
        widget.labels.bosnian != oldWidget.labels.bosnian) {
      if (widget.reminderController == null) {
        _reminderController.updateConfiguration(
          widget.city,
          widget.method,
          widget.labels,
        );
      }
    }
    if (widget.active != oldWidget.active) _syncClock();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _syncClock();
    if (state == AppLifecycleState.resumed &&
        widget.reminderController == null) {
      unawaited(_reminderController.checkStatus());
      _reminderController.updateConfiguration(
        widget.city,
        widget.method,
        widget.labels,
        refresh: true,
      );
    }
  }

  void _showReminderSaveError() {
    setState(
      () => _reminderError = widget.labels.bosnian
          ? 'Nije mogu\u0107e sa\u010duvati obavijest.'
          : 'Could not save the reminder.',
    );
  }

  void _toggleRemindersPaused() {
    _clearReminderConfirmation();
    _reminderError = null;
    _reminderController.setPaused(!_reminderController.paused);
  }

  void _clearReminderConfirmation() {
    _reminderTap++;
    _pendingReminder = null;
    _confirmationTimer?.cancel();
    _reminderMessage = null;
  }

  String _reminderConfirmation(
    PrayerKind kind,
    PrayerReminder reminder,
    bool enabled,
  ) {
    final labels = widget.labels;
    final atPrayerTime = kind != PrayerKind.sunrise && !kind.isNightMarker;
    if (labels.bosnian) {
      final name = switch (kind) {
        PrayerKind.fajr => 'sabah',
        PrayerKind.sunrise => 'izlazak sunca',
        PrayerKind.dhuhr => _now.weekday == DateTime.friday ? 'džumu' : 'podne',
        PrayerKind.asr => 'ikindiju',
        PrayerKind.maghrib => 'akšam',
        PrayerKind.isha => 'jaciju',
        PrayerKind.midnight => 'polovinu noći',
        PrayerKind.lastthird => 'zadnju trećinu noći',
      };
      final timing = reminder == PrayerReminder.onTime
          ? (atPrayerTime ? 'u vrijeme namaza' : 'u zakazano vrijeme')
          : '${reminder.minutes} minuta prije';
      return 'Podsjetnik za $name $timing ${enabled ? 'uključen' : 'isključen'}.';
    }
    final name = labels.prayer(PrayerTime(kind, _now));
    final timing = reminder == PrayerReminder.onTime
        ? (atPrayerTime ? 'at prayer time' : 'at the scheduled time')
        : '${reminder.minutes} minutes before';
    return 'Reminder for $name $timing turned ${enabled ? 'on' : 'off'}.';
  }

  Future<void> _toggleReminder(PrayerKind kind, PrayerReminder reminder) async {
    setState(_clearReminderConfirmation);
    final tap = _reminderTap;
    final key = reminder.key(kind);
    final enabled = !_reminderController.selection.contains(key);
    try {
      final permission = await _reminderController.toggle(kind, reminder);
      if (!mounted || !widget.active || tap != _reminderTap) return;
      if (permission == ReminderPermission.granted) {
        _pendingReminder = (
          key: key,
          enabled: enabled,
          message: _reminderConfirmation(kind, reminder, enabled),
        );
        _remindersChanged();
        return;
      }
      final notifications = permission == ReminderPermission.notifications;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.labels.bosnian
                ? (notifications
                      ? 'Dozvolite obavijesti za Vaktiju.'
                      : 'Dozvolite tačne alarme za podsjetnike.')
                : (notifications
                      ? 'Allow notifications for Vaktija.'
                      : 'Allow exact alarms for prayer reminders.'),
          ),
          action: SnackBarAction(
            label: widget.labels.bosnian ? 'Postavke' : 'Settings',
            onPressed: () {
              if (notifications) {
                unawaited(
                  const MethodChannel(
                    'vaktija/app',
                  ).invokeMethod<void>('openNotificationSettings'),
                );
              } else {
                unawaited(_toggleReminder(kind, reminder));
              }
            },
          ),
        ),
      );
    } catch (_) {
      if (mounted && widget.active && tap == _reminderTap) {
        _showReminderSaveError();
      }
    }
  }

  void _loadWindow({bool retry = false}) {
    final method = widget.method;
    if (method == null) return;
    final window = [
      for (final offset in [0, -1, 1]) sarajevoDay(_now, offset),
    ];
    final dates = window.map(dayKey).toSet();
    _days.removeWhere((key, _) => !dates.contains(key));

    for (final day in window) {
      final date = dayKey(day);
      final previous = _days[date];
      if (previous != null &&
          (!retry ||
              previous.connectionState == ConnectionState.waiting ||
              previous.data?.length == PrayerKind.values.length)) {
        continue;
      }
      final pending =
          (previous?.hasData == true
                  ? previous!
                  : const AsyncSnapshot<List<PrayerTime>>.nothing())
              .inState(ConnectionState.waiting);
      _days[date] = pending;
      unawaited(_loadDay(day, method, pending));
    }
  }

  Future<void> _loadDay(
    DateTime day,
    PrayerMethod method,
    AsyncSnapshot<List<PrayerTime>> pending,
  ) async {
    final date = dayKey(day);
    AsyncSnapshot<List<PrayerTime>> result;
    try {
      final times = await widget.repository.load(widget.city, method, day);
      result = AsyncSnapshot.withData(ConnectionState.done, times);
    } catch (error, stack) {
      result = pending.hasData
          ? pending.inState(ConnectionState.done)
          : AsyncSnapshot.withError(ConnectionState.done, error, stack);
    }
    // A response can arrive after a city, method or calendar change.
    if (mounted && identical(_days[date], pending)) {
      setState(() => _days[date] = result);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clock?.cancel();
    _confirmationTimer?.cancel();
    _reminderController.removeListener(_remindersChanged);
    if (widget.reminderController == null) _reminderController.dispose();
    _regularScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final labels = widget.labels;
    final date = dayKey(_now);
    final today = _days[date];
    final yesterday = _days[dayKey(sarajevoDay(_now, -1))]?.data;
    final tomorrow = _days[dayKey(sarajevoDay(_now, 1))]?.data;
    final times = calendarTimetable(
      _now,
      yesterday: yesterday,
      today: today?.data,
    );
    final interval = PrayerInterval.find(
      _now,
      yesterday: yesterday,
      today: today?.data,
      tomorrow: tomorrow,
    );
    final waiting = _days.values.any(
      (day) => day.connectionState == ConnectionState.waiting,
    );

    Widget status(bool loading, {required bool countdownOnly}) {
      if (loading) {
        return _PrayerStatus(
          title: labels['loading'],
          detail: labels['loadingSubtitle'],
        );
      }
      return _PrayerStatus(
        title: countdownOnly
            ? (labels.bosnian
                  ? 'Sljedeće vrijeme nije dostupno'
                  : 'Next prayer time unavailable')
            : labels['errorTitle'],
        detail: labels['errorHint'],
        action: TextButton(
          onPressed: () => setState(() => _loadWindow(retry: true)),
          child: Text(labels['retryAction']),
        ),
      );
    }

    final fallback = times.isEmpty
        ? status(today?.hasError != true, countdownOnly: false)
        : interval == null
        ? status(waiting, countdownOnly: true)
        : null;

    final timetable = PrayerTimetableView(
      times: times,
      city: widget.city.name,
      countdownKey: _countdownKey,
      now: _now,
      interval: interval,
      countdownFallback: fallback,
      labels: labels,
      hour12: widget.hour12,
      fullscreen: widget.fullscreen,
      headerMotion: widget.fullscreenMotion,
      rowMotion: widget.fullscreenRowsMotion,
      regularScroll: _regularScroll,
      regularOffset: _regularOffset,
      remindersPaused: _reminderController.paused,
      reminderError: _reminderError,
      onToggleRemindersPaused: _supportsReminders && widget.method != null
          ? _toggleRemindersPaused
          : null,
      reminderSelections: _supportsReminders
          ? _reminderController.selection
          : const {},
      onToggleReminder: _supportsReminders && widget.method != null
          ? _toggleReminder
          : null,
      onToggleFullscreen: widget.fullscreen
          ? widget.onExitFullscreen
          : widget.onEnterFullscreen,
    );
    if (times.isNotEmpty || widget.fullscreen) {
      return _withReminderConfirmation(timetable);
    }

    final motion = widget.fullscreenMotion ?? const AlwaysStoppedAnimation(0.0);
    return _withReminderConfirmation(
      AnimatedBuilder(
        animation: motion,
        child: timetable,
        builder: (context, child) => motion.value == 0
            ? SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 14, 12, 32),
                child: fallback,
              )
            : child!,
      ),
    );
  }

  Widget _withReminderConfirmation(Widget child) => Stack(
    fit: StackFit.expand,
    children: [
      child,
      Positioned(
        left: 24,
        right: 24,
        bottom: 88,
        child: IgnorePointer(
          child: AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 150),
            child: _reminderMessage == null
                ? const SizedBox.shrink()
                : Center(
                    key: ValueKey(_reminderMessage),
                    child: Semantics(
                      liveRegion: true,
                      child: Material(
                        key: const ValueKey('home-reminder-confirmation'),
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xff1d2c29)
                            : const Color(0xff6c6c64),
                        shape: const StadiumBorder(),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minHeight: 44,
                            maxWidth: 288,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 10,
                            ),
                            child: Text(
                              _reminderMessage!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                inherit: false,
                                color: Color(0xfff5f5f5),
                                fontFamily: 'Roboto',
                                fontSize: 14,
                                fontWeight: FontWeight.w400,
                                height: 1.2,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    ],
  );
}

class _PrayerStatus extends StatelessWidget {
  const _PrayerStatus({required this.title, required this.detail, this.action});

  final String title;
  final String detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = VaktijaPalette.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: colors.panel,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        children: [
          if (action == null) const CircularProgressIndicator(),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(
            detail,
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.muted),
          ),
          ?action,
        ],
      ),
    );
  }
}
