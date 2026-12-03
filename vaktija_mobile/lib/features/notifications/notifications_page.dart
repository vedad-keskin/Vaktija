import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/vaktija_ornaments.dart';
import '../../app/vaktija_palette.dart';
import '../calendar/calendar_reminders.dart';
import '../calendar/occasions.dart';
import '../prayer_times/prayer_reminder_card.dart';
import '../prayer_times/prayer_reminder_controller.dart';
import '../prayer_times/prayer_reminders.dart';
import '../prayer_times/timetable.dart';

const _bellColumn = 68.0;
const _bellHit = 48.0;
const _summaryHeight = 56.0;
const _summaryPadding = EdgeInsets.fromLTRB(12, 6, 8, 6);
const _summaryTitle = TextStyle(
  fontSize: 17,
  height: 1.15,
  fontWeight: FontWeight.w600,
);

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({
    super.key,
    required this.header,
    required this.controller,
    required this.onBack,
    this.hour12 = false,
  });

  final Widget header;
  final PrayerReminderController controller;
  final VoidCallback onBack;
  final bool hour12;

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage>
    with WidgetsBindingObserver {
  Map<String, dynamic>? _sound;
  bool _soundFailed = false;
  bool _refreshing = false;
  bool _soundRefreshRequested = false;
  bool _openingSound = false;

  PrayerReminderController get _controller => widget.controller;
  String _copy(String bs, String en) => _controller.labels.bosnian ? bs : en;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void didUpdateWidget(NotificationsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) unawaited(_refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _refresh({bool sound = true}) async {
    if (!_controller.supported) return;
    _soundRefreshRequested = _soundRefreshRequested || sound;
    if (_refreshing) return;
    _refreshing = true;
    try {
      await _controller.checkStatus();
      if (_soundRefreshRequested) {
        _soundRefreshRequested = false;
        final settings = await _controller.soundSettings();
        if (mounted) {
          setState(() {
            _sound = settings;
            _soundFailed = false;
          });
        }
      }
    } catch (_) {
      final soundFailed = sound || _soundRefreshRequested;
      _soundRefreshRequested = false;
      if (soundFailed && mounted) setState(() => _soundFailed = true);
    } finally {
      _refreshing = false;
      if (_soundRefreshRequested && mounted) unawaited(_refresh(sound: false));
    }
  }

  void _message(String message, {bool settings = false}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        action: settings
            ? SnackBarAction(
                label: _copy('Postavke', 'Settings'),
                onPressed: () async {
                  try {
                    await const MethodChannel(
                      'vaktija/app',
                    ).invokeMethod<void>('openNotificationSettings');
                  } catch (_) {
                    _message(
                      _copy(
                        'Postavke nisu dostupne.',
                        'Settings are unavailable.',
                      ),
                    );
                  }
                },
              )
            : null,
      ),
    );
  }

  Future<void> _toggle(PrayerKind kind, PrayerReminder reminder) async {
    try {
      await _controller.toggle(kind, reminder);
    } catch (_) {
      _message(
        _copy(
          'Nije moguće promijeniti podsjetnik.',
          'Could not update the reminder.',
        ),
      );
    }
  }

  Future<void> _changeSound() async {
    if (_openingSound) return;
    _openingSound = true;
    try {
      final opened = await _controller.openSoundSettings();
      if (!mounted) return;
      if (!opened) {
        _message(
          _copy(
            'Dozvolite obavijesti da promijenite zvuk.',
            'Allow notifications to change the sound.',
          ),
          settings: true,
        );
      }
    } catch (_) {
      _message(
        _copy(
          'Nije moguće otvoriti postavke zvuka.',
          'Could not open sound settings.',
        ),
      );
    } finally {
      _openingSound = false;
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _controller,
    builder: (context, _) {
      final colors = VaktijaPalette.of(context);
      return LayoutBuilder(
        builder: (context, bounds) {
          final gutter = math.max(12.0, (bounds.maxWidth - 700) / 2);
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: widget.header),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(gutter, 22, gutter, 32),
                sliver: SliverList.list(
                  children: [
                    _heading(colors),
                    const SizedBox(height: 22),
                    _soundPanel(colors),
                    if (_controller.supported) ...[
                      const SizedBox(height: 12),
                      _pause(colors),
                    ],
                    const SizedBox(height: 20),
                    _section(colors, _copy('Podsjetnici', 'Prayer reminders')),
                    const SizedBox(height: 8),
                    FutureBuilder<List<PrayerTime>>(
                      future: _controller.times,
                      builder: (context, snapshot) {
                        if (_controller.method == null || snapshot.hasError) {
                          return _panel(
                            colors,
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _controller.method == null
                                      ? _copy(
                                          'Odaberite metodu računanja u meniju.',
                                          'Choose a calculation method in the menu.',
                                        )
                                      : _copy(
                                          'Namaska vremena trenutno nisu dostupna.',
                                          'Prayer times are currently unavailable.',
                                        ),
                                ),
                                if (_controller.method != null)
                                  TextButton(
                                    onPressed: _controller.retryTimes,
                                    child: Text(
                                      _copy('Pokušaj ponovo', 'Try again'),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        }
                        final times = snapshot.data;
                        if (times == null) {
                          return const Padding(
                            padding: EdgeInsets.all(24),
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }
                        return _reminders(colors, times);
                      },
                    ),
                    const SizedBox(height: 24),
                    _section(
                      colors,
                      _copy('Kalendarski podsjetnici', 'Calendar reminders'),
                    ),
                    const SizedBox(height: 12),
                    _calendarReminders(colors),
                    const SizedBox(height: 8),
                    Text(
                      _copy(
                        'Dan prije u ${_reminderClock(8)} · Na datum u ${_reminderClock(0)}',
                        'Day before at ${_reminderClock(8)} · On date at ${_reminderClock(0)}',
                      ),
                      style: TextStyle(color: colors.muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      );
    },
  );

  Widget _heading(VaktijaPalette colors) {
    final title = Semantics(
      header: true,
      child: Text(
        _copy('Obavijesti', 'Notifications'),
        textAlign: TextAlign.center,
        style: TextStyle(
          fontFamily: 'Cormorant Garamond',
          fontSize: 36,
          fontWeight: FontWeight.w600,
          height: 1.1,
          color: colors.heroText,
        ),
      ),
    );
    final back = Align(
      alignment: Alignment.centerLeft,
      child: IconButton(
        tooltip: _copy('Nazad na vaktiju', 'Back to prayer times'),
        onPressed: widget.onBack,
        color: colors.secondary,
        icon: const Icon(Icons.arrow_back_rounded, size: 22),
      ),
    );
    final largeText = MediaQuery.textScalerOf(context).scale(36) > 48;
    return Column(
      children: [
        if (largeText) ...[
          back,
          FittedBox(fit: BoxFit.scaleDown, child: title),
        ] else
          Stack(
            alignment: Alignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 48),
                child: title,
              ),
              back,
            ],
          ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: VaktijaDivider(width: 140),
        ),
        Text(
          _copy(
            'Odaberite kada želite podsjetnik.',
            'Choose when you want a reminder.',
          ),
          textAlign: TextAlign.center,
          style: TextStyle(color: colors.secondary, fontSize: 14),
        ),
      ],
    );
  }

  Widget _section(VaktijaPalette colors, String label) => Text(
    label.toUpperCase(),
    style: TextStyle(
      color: colors.muted,
      fontSize: 9,
      letterSpacing: .8,
      fontWeight: FontWeight.w700,
    ),
  );

  Widget _panel(
    VaktijaPalette colors,
    Widget child, {
    Key? key,
    EdgeInsetsGeometry padding = const EdgeInsets.all(16),
    VoidCallback? onTap,
  }) {
    final shape = RoundedRectangleBorder(
      side: BorderSide(color: colors.border),
      borderRadius: BorderRadius.circular(20),
    );
    return Material(
      key: key,
      color: colors.panel,
      shape: shape,
      child: InkWell(
        onTap: onTap,
        customBorder: shape,
        child: Padding(padding: padding, child: child),
      ),
    );
  }

  Widget _pause(VaktijaPalette colors) => _panel(
    colors,
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: _summaryHeight,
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
                  _copy('Pauziraj sve podsjetnike', 'Pause all reminders'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _summaryTitle,
                ),
              ),
              Switch.adaptive(
                key: const ValueKey('pause-reminders'),
                value: _controller.paused,
                onChanged: _controller.setPaused,
                activeTrackColor: colors.accent,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ],
          ),
        ),
        if (_controller.error case final String error)
          Text(error, style: TextStyle(color: colors.text, fontSize: 14)),
      ],
    ),
    padding: _summaryPadding,
  );

  Widget _reminders(VaktijaPalette colors, List<PrayerTime> times) => _panel(
    colors,
    Column(
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            children: [
              const Expanded(child: SizedBox.shrink()),
              for (final reminder in PrayerReminder.values)
                _bellSlot(
                  height: 18,
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      reminder == PrayerReminder.onTime
                          ? _copy('U vrijeme', 'At time')
                          : reminder.label(_controller.labels),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: colors.muted,
                        fontSize: 11,
                        height: 1.1,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        for (final time in times) ...[
          Divider(height: 1, thickness: 1, color: colors.border),
          _prayer(time),
        ],
      ],
    ),
  );

  String _reminderClock(int hour) => formatClock(
    sarajevoAt(sarajevoDay(_controller.repository.now()), hour * 60),
    hour12: widget.hour12,
  );

  Widget _calendarReminders(VaktijaPalette colors) => _panel(
    colors,
    Column(
      children: [
        Row(
          children: [
            const Expanded(child: SizedBox.shrink()),
            for (final reminder in CalendarReminder.values)
              _bellSlot(
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    reminder.label(_controller.labels.bosnian),
                    style: TextStyle(
                      color: colors.muted,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                height: 18,
              ),
          ],
        ),
        for (final kind in OccasionKind.values) ...[
          Divider(height: 1, thickness: 1, color: colors.border),
          Row(
            children: [
              Expanded(
                child: Text(
                  kind.title(_controller.labels.bosnian),
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              for (final reminder in CalendarReminder.values)
                _calendarBell(kind, reminder, colors),
            ],
          ),
        ],
      ],
    ),
  );

  Widget _calendarBell(
    OccasionKind kind,
    CalendarReminder reminder,
    VaktijaPalette colors,
  ) {
    final key = reminder.key(kind);
    final selected = _controller.selection.contains(key);
    final enabled = _controller.supported && _controller.method != null;
    Future<void> toggle() async {
      await _controller.toggleKey(key);
      await _refresh(sound: false);
    }

    return Semantics(
      key: ValueKey(key),
      label:
          '${kind.title(_controller.labels.bosnian)} · ${reminder.label(_controller.labels.bosnian)}',
      button: true,
      toggled: selected,
      value: selected && _controller.paused
          ? _copy('Uključeno, pauzirano', 'Enabled, paused')
          : null,
      enabled: enabled,
      onTap: enabled ? toggle : null,
      child: ExcludeSemantics(
        child: SizedBox(
          width: _bellColumn,
          height: _bellHit,
          child: InkWell(
            onTap: enabled ? toggle : null,
            child: Center(
              child: PrayerReminderBell(
                PrayerReminder.onTime,
                badge: reminder == CalendarReminder.dayBefore ? '1' : null,
                enabled: selected,
                paused: _controller.paused,
                size: 22,
                animate: true,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _prayer(PrayerTime time) {
    final name = _controller.labels.prayer(time);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
          for (final reminder in PrayerReminder.values)
            _bell(time, name, reminder),
        ],
      ),
    );
  }

  Widget _bell(PrayerTime time, String name, PrayerReminder reminder) {
    final selected = _controller.selection.contains(reminder.key(time.kind));
    final enabled = _controller.supported && _controller.method != null;
    void toggle() => unawaited(_toggle(time.kind, reminder));
    return Semantics(
      key: ValueKey('notification-${time.kind.name}-${reminder.minutes}'),
      label: '$name · ${reminder.label(_controller.labels)}',
      button: true,
      toggled: selected,
      value: selected && _controller.paused
          ? _copy('Uključeno, pauzirano', 'Enabled, paused')
          : null,
      enabled: enabled,
      onTap: enabled ? toggle : null,
      child: ExcludeSemantics(
        child: SizedBox(
          width: _bellColumn,
          height: _bellHit,
          child: InkWell(
            onTap: enabled ? toggle : null,
            child: Center(
              child: PrayerReminderBell(
                reminder,
                enabled: selected,
                paused: _controller.paused,
                size: 22,
                animate: true,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _bellSlot(Widget child, {double height = 40}) => SizedBox(
    width: _bellColumn,
    height: height,
    child: Center(child: child),
  );

  Widget _soundPanel(VaktijaPalette colors) {
    final detail = !_controller.supported
        ? _copy(
            'Postavke zvuka su dostupne na Androidu.',
            'Sound settings are available on Android.',
          )
        : _soundFailed
        ? _copy(
            'Postavke zvuka nisu dostupne.',
            'Sound settings are unavailable.',
          )
        : _sound == null
        ? _copy('Provjera postavki zvuka…', 'Checking sound settings…')
        : _sound?['enabled'] == false
        ? _copy(
            'Omogućite obavijesti da promijenite zvuk.',
            'Enable notifications to change sound.',
          )
        : _sound?['vibrates'] == true
        ? _copy('Vibracija uključena', 'Vibration on')
        : _copy('Vibracija isključena', 'Vibration off');
    return Tooltip(
      message: _copy(
        'Promijeni zvuk i vibraciju',
        'Change sound and vibration',
      ),
      child: _panel(
        colors,
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _summaryHeight),
          child: Row(
            children: [
              Icon(Icons.volume_up_outlined, color: colors.gold, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _sound?['name'] as String? ??
                          _copy('Sistemski zvuk', 'System sound'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _summaryTitle,
                    ),
                    const SizedBox(height: 5),
                    Text(
                      detail,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.secondary,
                        fontSize: 13,
                        height: 1.15,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.tune_rounded, size: 26, color: colors.secondary),
            ],
          ),
        ),
        padding: _summaryPadding,
        onTap: _controller.supported ? _changeSound : null,
      ),
    );
  }
}
