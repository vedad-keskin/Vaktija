import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/method_choice.dart';
import '../../app/components/vaktija_dialog.dart';
import '../../app/components/vaktija_ornaments.dart';
import '../../app/vaktija_palette.dart';
import '../prayer_times/prayer_reminder_controller.dart';
import '../prayer_times/prayer_repository.dart';
import '../prayer_times/timetable.dart';
import 'calendar_reminders_panel.dart';
import 'occasions.dart';

class CalendarPage extends StatefulWidget {
  const CalendarPage({
    super.key,
    required this.header,
    required this.repository,
    required this.reminderController,
    required this.city,
    required this.method,
    required this.labels,
    required this.onBack,
    this.hour12 = false,
    this.occasions,
    this.initialDate,
  });
  final Widget header;
  final PrayerRepository repository;
  final PrayerReminderController reminderController;
  final PrayerCity city;
  final PrayerMethod? method;
  final PrayerLabels labels;
  final VoidCallback onBack;
  final bool hour12;
  final DateTime? initialDate;
  final OccasionRepository? occasions;

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage>
    with WidgetsBindingObserver {
  late final OccasionRepository _occasions =
      widget.occasions ?? OccasionRepository(widget.repository.preferences);
  final _scroll = ScrollController();
  late DateTime _now, _selected, _month;
  late Future<List<PrayerTime>> _times;
  List<PrayerTime> _todayTimes = [];
  Timer? _clock;
  bool _ready = false;
  bool _openingError = false;
  String _copy(String bs, String en) => widget.labels.bosnian ? bs : en;
  DateTime get _today => calendarDate(_now);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _now = widget.repository.now();
    _selected = calendarDate(widget.initialDate ?? _today);
    _month = DateTime.utc(_selected.year, _selected.month);
    _loadTimes();
    _occasions.addListener(_changed);
    unawaited(_open());
    _clock = Timer.periodic(const Duration(minutes: 1), (_) => _tick());
  }

  Future<void> _open() async {
    try {
      await _occasions.open();
      if (!mounted) return;
      setState(() {
        _ready = true;
        _openingError = false;
      });
      _refreshYears();
    } catch (_) {
      if (mounted) setState(() => _openingError = true);
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _tick() {
    final now = widget.repository.now();
    final newDay = dayKey(now) != dayKey(_now);
    if (!mounted) return;
    setState(() => _now = now);
    if (newDay) {
      _loadToday();
      _refreshYears();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _clock?.cancel();
    if (state == AppLifecycleState.resumed) {
      _tick();
      _refreshYears();
      _clock = Timer.periodic(const Duration(minutes: 1), (_) => _tick());
    }
  }

  @override
  void didUpdateWidget(CalendarPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialDate != null &&
        widget.initialDate != oldWidget.initialDate) {
      _select(widget.initialDate!, reveal: true);
    }
    if (oldWidget.city != widget.city ||
        oldWidget.method != widget.method ||
        oldWidget.repository != widget.repository) {
      _loadTimes();
    }
  }

  Future<void> _loadToday() async {
    final method = widget.method;
    if (method == null) return;
    final city = widget.city;
    final day = _today;
    try {
      final times = await widget.repository.load(city, method, day);
      if (mounted &&
          city == widget.city &&
          method == widget.method &&
          day == _today) {
        setState(() => _todayTimes = times);
      }
    } catch (_) {
      /* The selected-day timetable has its own retry action. */
    }
  }

  void _loadTimes() {
    _todayTimes = [];
    unawaited(_loadToday());
    _times = _dayTimes(_selected);
  }

  Future<List<PrayerTime>> _dayTimes(DateTime day) async {
    final method = widget.method;
    if (method == null) return [];
    final (yesterday, today) = await (
      widget.repository.load(
        widget.city,
        method,
        day.subtract(const Duration(days: 1)),
      ),
      widget.repository.load(widget.city, method, day),
    ).wait;
    return calendarTimetable(day, yesterday: yesterday, today: today);
  }

  void _refreshYears({bool force = false}) {
    if (!_ready) return;
    unawaited(_occasions.refreshHijri(_now, force: force));
    for (final year in {
      _today.year,
      _today.year + 1,
      _month.year - 1,
      _month.year,
      _month.year + 1,
    }) {
      unawaited(_occasions.refresh(year, _now, force: force));
    }
  }

  void _select(DateTime day, {bool reveal = false}) {
    setState(() {
      _selected = calendarDate(day);
      _month = DateTime.utc(day.year, day.month);
      _times = _dayTimes(_selected);
    });
    _refreshYears();
    if (reveal && _scroll.hasClients) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _scroll.jumpTo(0);
      } else {
        unawaited(
          _scroll.animateTo(
            0,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          ),
        );
      }
    }
  }

  void _move(int offset) {
    final month = DateTime.utc(_month.year, _month.month + offset);
    if (month.year < 1900 || month.year > 2100) return;
    final last = DateTime.utc(month.year, month.month + 1, 0).day;
    _select(
      DateTime.utc(month.year, month.month, math.min(_selected.day, last)),
    );
  }

  void _selectKind(OccasionKind kind, List<Occasion> events) {
    final matches = events.where((event) => event.kind == kind);
    final event =
        matches.where((event) => event.contains(_selected)).firstOrNull ??
        matches.where(_upcoming).firstOrNull ??
        matches.lastOrNull;
    if (event != null) _select(event.start, reveal: true);
  }

  Future<void> _chooseMonth() async {
    var year = _month.year;
    var month = _month.month;
    final monthWheel = FixedExtentScrollController(initialItem: month - 1);
    final yearWheel = FixedExtentScrollController(initialItem: year - 1900);
    final colors = VaktijaPalette.of(context);
    final itemHeight =
        44.0 * math.max(1.0, MediaQuery.textScalerOf(context).scale(17) / 17);
    Widget item(String label) => Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            style: TextStyle(
              color: colors.heroText,
              fontSize: 17,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
    try {
      final chosen = await showDialog<DateTime>(
        context: context,
        builder: (context) => VaktijaDialog(
          title: _copy('Odaberi mjesec', 'Choose month'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(
                      _copy('Mjesec', 'Month'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: colors.heroMuted, fontSize: 12),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      _copy('Godina', 'Year'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: colors.heroMuted, fontSize: 12),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: itemHeight * 3,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    IgnorePointer(
                      child: Container(
                        height: itemHeight,
                        decoration: BoxDecoration(
                          color: colors.heroGold.withValues(alpha: .10),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.symmetric(
                            horizontal: BorderSide(
                              color: colors.heroGold.withValues(alpha: .45),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: ListWheelScrollView.useDelegate(
                            key: const ValueKey('calendar-month-wheel'),
                            controller: monthWheel,
                            itemExtent: itemHeight,
                            physics: const FixedExtentScrollPhysics(),
                            diameterRatio: 1.5,
                            overAndUnderCenterOpacity: .4,
                            onSelectedItemChanged: (index) => month = index + 1,
                            childDelegate: ListWheelChildListDelegate(
                              children: [
                                for (var value = 1; value <= 12; value++)
                                  item(widget.labels.month(value)),
                              ],
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: ListWheelScrollView.useDelegate(
                            key: const ValueKey('calendar-year-wheel'),
                            controller: yearWheel,
                            itemExtent: itemHeight,
                            physics: const FixedExtentScrollPhysics(),
                            diameterRatio: 1.5,
                            overAndUnderCenterOpacity: .4,
                            onSelectedItemChanged: (index) =>
                                year = index + 1900,
                            childDelegate: ListWheelChildBuilderDelegate(
                              childCount: 201,
                              builder: (context, index) =>
                                  item('${index + 1900}'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(_copy('Odustani', 'Cancel')),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(context, DateTime.utc(year, month)),
              child: Text(_copy('Odaberi', 'Select')),
            ),
          ],
        ),
      );
      if (mounted && chosen != null) _select(chosen);
    } finally {
      monthWheel.dispose();
      yearWheel.dispose();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clock?.cancel();
    _scroll.dispose();
    _occasions.removeListener(_changed);
    if (widget.occasions == null) _occasions.dispose();
    super.dispose();
  }

  Color _color(OccasionKind kind) {
    final palette = VaktijaPalette.of(context);
    return switch (kind) {
      OccasionKind.ramadan => Color(palette.dark ? 0xff71d99f : 0xff146c43),
      OccasionKind.qadr => Color(palette.dark ? 0xfff7ce53 : 0xff997000),
      OccasionKind.fitr => Color(palette.dark ? 0xff7cafff : 0xff165fce),
      OccasionKind.arafah => Color(palette.dark ? 0xffffad66 : 0xffba4c00),
      OccasionKind.adha => Color(palette.dark ? 0xffc59aff : 0xff7936c1),
      OccasionKind.ashura => Color(palette.dark ? 0xffff858b : 0xffbd3038),
      OccasionKind.sacredMonths => Color(
        palette.dark ? 0xff4dd4e3 : 0xff007a89,
      ),
    };
  }

  String _date(DateTime day) => widget.labels.bosnian
      ? '${day.day}. ${widget.labels.month(day.month)} ${day.year}.'
      : '${day.day} ${widget.labels.month(day.month)} ${day.year}';

  String _eventDate(Occasion event) {
    if (event.evening) {
      return '${_date(event.start)} · ${_copy('uvečer', 'evening')}';
    }
    if (event.end == null) {
      return '${_date(event.start)} · ${_copy('početak; kraj još nije objavljen', 'start; end not yet published')}';
    }
    if (event.start == event.end) return _date(event.start);
    if (event.start.year == event.end!.year &&
        event.start.month == event.end!.month) {
      return '${event.start.day}–${_date(event.end!)}';
    }
    return '${_date(event.start)} – ${_date(event.end!)}';
  }

  DateTime? _todayPrayer(PrayerKind kind) {
    for (final time in _todayTimes) {
      if (time.kind == kind) return time.at;
    }
    return null;
  }

  bool _upcoming(Occasion event) {
    final horizon = DateTime.utc(_today.year + 1, _today.month, _today.day);
    if (event.start.isAfter(horizon)) return false;
    if (!(event.end ?? event.start).isBefore(_today)) return true;
    return event.evening &&
        event.start.add(const Duration(days: 1)) == _today &&
        (_todayPrayer(PrayerKind.fajr)?.isAfter(_now) ?? false);
  }

  bool _ongoing(Occasion event) {
    if (event.evening) {
      if (event.start == _today) {
        return _todayPrayer(PrayerKind.maghrib)?.isBefore(_now) ?? false;
      }
      return event.start.add(const Duration(days: 1)) == _today &&
          (_todayPrayer(PrayerKind.fajr)?.isAfter(_now) ?? false);
    }
    return event.contains(_today);
  }

  Widget _panel(
    Widget child, {
    Key? key,
    EdgeInsetsGeometry padding = const EdgeInsets.all(14),
  }) {
    final colors = VaktijaPalette.of(context);
    return Material(
      key: key,
      color: colors.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.border),
      ),
      child: Padding(padding: padding, child: child),
    );
  }

  Widget _heading(String title) => Text(
    title,
    style: TextStyle(
      fontFamily: 'Cormorant Garamond',
      fontSize: 26,
      height: 1.15,
      fontWeight: FontWeight.w600,
      color: VaktijaPalette.of(context).heroText,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = VaktijaPalette.of(context);
    final events = _occasions.occasions;
    final listedEvents = [...events, ...?_occasions.hijri?.sacredMonths];
    final selectedEvents = listedEvents
        .where((event) => event.contains(_selected))
        .toList();
    final upcoming = listedEvents.where(_upcoming).toList()
      ..sort((a, b) {
        final active = (_ongoing(a) ? 0 : 1).compareTo(_ongoing(b) ? 0 : 1);
        return active != 0 ? active : a.start.compareTo(b.start);
      });
    return LayoutBuilder(
      builder: (context, bounds) {
        final gutter = math.max(12.0, (bounds.maxWidth - 700) / 2);
        return CustomScrollView(
          controller: _scroll,
          slivers: [
            SliverToBoxAdapter(child: widget.header),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(gutter, 22, gutter, 32),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Stack(
                      alignment: Alignment.center,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 48),
                          child: Semantics(
                            header: true,
                            child: Text(
                              _copy('Kalendar', 'Calendar'),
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
                            onPressed: widget.onBack,
                            color: colors.secondary,
                            icon: const Icon(
                              Icons.arrow_back_rounded,
                              size: 22,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: VaktijaDivider(width: 140),
                    ),
                    Text(
                      _copy(
                        'Namaska vremena i odabrani datumi',
                        'Prayer times and selected occasions',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: colors.secondary, fontSize: 14),
                    ),
                    const SizedBox(height: 20),
                    _calendar(events),
                    const SizedBox(height: 20),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _heading(widget.labels.date(_selected)),
                        const SizedBox(height: 4),
                        Text(
                          '${widget.city.name}${widget.method == null ? '' : ' · ${methodTitle(widget.labels, widget.method!)}'}',
                          style: TextStyle(
                            color: colors.secondary,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 12),
                        FutureBuilder<List<PrayerTime>>(
                          future: _times,
                          builder: (context, snapshot) {
                            if (snapshot.connectionState !=
                                ConnectionState.done) {
                              return const Padding(
                                padding: EdgeInsets.all(16),
                                child: Center(
                                  child: CircularProgressIndicator(),
                                ),
                              );
                            }
                            if (snapshot.hasError) {
                              return Column(
                                children: [
                                  Text(
                                    _copy(
                                      'Namaska vremena nisu dostupna.',
                                      'Prayer times are unavailable.',
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () => setState(
                                      () => _times = _dayTimes(_selected),
                                    ),
                                    child: Text(
                                      _copy('Pokušaj ponovo', 'Try again'),
                                    ),
                                  ),
                                ],
                              );
                            }
                            if (snapshot.data!.isEmpty) {
                              return Text(
                                _copy(
                                  'Odaberite metodu u meniju.',
                                  'Choose a method in the menu.',
                                ),
                              );
                            }
                            return _panel(
                              Column(
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 4),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            _copy('Namaz', 'Prayer'),
                                            style: TextStyle(
                                              color: colors.muted,
                                              fontSize: 11,
                                              height: 1.1,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        SizedBox(
                                          width: 88,
                                          height: 18,
                                          child: Center(
                                            child: Text(
                                              _copy('Vrijeme', 'Time'),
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
                                  for (final time in snapshot.data!) ...[
                                    Divider(
                                      height: 1,
                                      thickness: 1,
                                      color: colors.border,
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 2,
                                      ),
                                      child: SizedBox(
                                        height: 48,
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                widget.labels.prayer(time),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: colors.text,
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            SizedBox(
                                              width: 88,
                                              child: Center(
                                                child: FittedBox(
                                                  fit: BoxFit.scaleDown,
                                                  child: Text(
                                                    formatClock(
                                                      time.at,
                                                      hour12: widget.hour12,
                                                    ),
                                                    textAlign: TextAlign.center,
                                                    style: TextStyle(
                                                      color: colors.text,
                                                      fontSize: 15,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      fontFeatures: const [
                                                        FontFeature.tabularFigures(),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                  if (selectedEvents.isNotEmpty) ...[
                                    Divider(
                                      height: 24,
                                      thickness: 1,
                                      color: colors.border,
                                    ),
                                    for (final event in selectedEvents)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 8,
                                        ),
                                        child: _occasionRow(
                                          event,
                                          highlighted: true,
                                        ),
                                      ),
                                  ],
                                ],
                              ),
                              padding: const EdgeInsets.all(16),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    _heading(_copy('Predstojeći datumi', 'Upcoming occasions')),
                    const SizedBox(height: 4),
                    Text(
                      _copy('U narednih 12 mjeseci', 'Over the next 12 months'),
                      style: TextStyle(color: colors.secondary, fontSize: 13),
                    ),
                    const SizedBox(height: 12),
                    if (upcoming.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          _copy(
                            'Datumi za ovaj period još nisu dostupni.',
                            'Dates for this period are not yet available.',
                          ),
                          style: TextStyle(color: colors.secondary),
                        ),
                      )
                    else
                      _panel(
                        Column(
                          children: [
                            for (final (index, event) in upcoming.indexed) ...[
                              if (index > 0)
                                Divider(color: colors.border, height: 20),
                              InkWell(
                                key: ValueKey('upcoming.${event.id}'),
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => _select(event.start, reveal: true),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                  ),
                                  child: _occasionRow(
                                    event,
                                    upcoming: true,
                                    highlighted: event.contains(_selected),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    const SizedBox(height: 12),
                    _sourceNote(),
                    const SizedBox(height: 24),
                    _heading(
                      _copy('Kalendarski podsjetnici', 'Calendar reminders'),
                    ),
                    const SizedBox(height: 12),
                    CalendarRemindersPanel(
                      controller: widget.reminderController,
                      hour12: widget.hour12,
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _calendar(List<Occasion> events) {
    final markedEvents = [...events, ...?_occasions.hijri?.sacredMonths];
    final colors = VaktijaPalette.of(context);
    final todaySelected = _selected == _today;
    final hijri =
        _occasions.hijri?.subtitle(_month, widget.labels.bosnian) ?? '';
    final selectedHijri =
        _occasions.hijri?.dateLabel(_selected, widget.labels.bosnian) ?? '';
    final first = DateTime.utc(_month.year, _month.month);
    final count = DateTime.utc(_month.year, _month.month + 1, 0).day;
    final offset = first.weekday - 1;
    final rows = (offset + count + 6) ~/ 7;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    const dateRowHeight = 48.0;
    return _panel(
      key: const ValueKey('calendar-grid'),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: _copy('Prethodni mjesec', 'Previous month'),
                iconSize: 34,
                onPressed: () => _move(-1),
                color: colors.secondary,
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Expanded(
                child: TextButton(
                  key: const ValueKey('calendar-month-picker'),
                  onPressed: _chooseMonth,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Transform.translate(
                        offset: const Offset(0, -3),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '${widget.labels.month(_month.month)} ${_month.year}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'Cormorant Garamond',
                              fontSize: 30,
                              height: 1,
                              fontWeight: FontWeight.w600,
                              color: colors.heroText,
                            ),
                          ),
                        ),
                      ),
                      if (hijri.isNotEmpty)
                        Padding(
                          padding: EdgeInsets.zero,
                          child: Text(
                            hijri,
                            key: const ValueKey('calendar-hijri-subtitle'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'Cormorant Garamond',
                              fontSize: 12,
                              height: 1,
                              fontWeight: FontWeight.w500,
                              color: colors.muted,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: _copy('Sljedeći mjesec', 'Next month'),
                iconSize: 34,
                onPressed: () => _move(1),
                color: colors.secondary,
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var day = 1; day <= 7; day++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      widget.labels.weekday(day).substring(0, 2).toUpperCase(),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: colors.muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          for (var row = 0; row < rows; row++)
            Row(
              children: [
                for (var col = 0; col < 7; col++)
                  Expanded(
                    child: SizedBox(
                      height: 52 * math.max(1.0, math.min(scale, 1.6)),
                      child:
                          row * 7 + col < offset ||
                              row * 7 + col >= offset + count
                          ? null
                          : _dayCell(
                              DateTime.utc(
                                first.year,
                                first.month,
                                row * 7 + col - offset + 1,
                              ),
                              markedEvents,
                            ),
                    ),
                  ),
              ],
            ),
          Divider(
            key: const ValueKey('calendar-date-divider-top'),
            height: 24,
            color: colors.border,
          ),
          Container(
            decoration: BoxDecoration(
              color: colors.surface,
              border: Border.all(color: colors.border),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Container(
                    key: const ValueKey('calendar-selected-date-panel'),
                    constraints: BoxConstraints(minHeight: dateRowHeight),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: DefaultTextStyle(
                        style: TextStyle(
                          fontFamily: 'Cormorant Garamond',
                          fontSize: 18,
                          height: 1.2,
                          fontWeight: FontWeight.w600,
                          color: colors.heroText,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _date(_selected),
                              key: const ValueKey('calendar-selected-date'),
                            ),
                            if (selectedHijri.isNotEmpty) ...[
                              const Text('  ·  '),
                              Text(
                                selectedHijri,
                                key: const ValueKey('calendar-selected-hijri'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  height: 30,
                  child: VerticalDivider(width: 1, color: colors.border),
                ),
                IconButton.outlined(
                  key: const ValueKey('calendar-today'),
                  tooltip: _copy('Danas', 'Today'),
                  onPressed: () => _select(_today),
                  style: IconButton.styleFrom(
                    foregroundColor: todaySelected
                        ? colors.gold
                        : colors.secondary,
                    backgroundColor: Colors.transparent,
                    overlayColor: Colors.transparent,
                    side: BorderSide.none,
                    fixedSize: Size.square(dateRowHeight),
                    minimumSize: Size.square(dateRowHeight),
                    padding: const EdgeInsets.all(6),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ),
                  icon: const Icon(Icons.today_outlined, size: 20),
                ),
              ],
            ),
          ),
          Divider(
            key: const ValueKey('calendar-date-divider-bottom'),
            height: 24,
            color: colors.border,
          ),
          Wrap(
            spacing: 12,
            runSpacing: 3,
            children: [
              for (final kind in OccasionKind.values)
                InkWell(
                  key: ValueKey('calendar-legend.${kind.name}'),
                  onTap: markedEvents.any((event) => event.kind == kind)
                      ? () => _selectKind(kind, markedEvents)
                      : null,
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    key: ValueKey('calendar-legend-highlight.${kind.name}'),
                    constraints: const BoxConstraints(minHeight: 24),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3,
                    ),
                    decoration:
                        markedEvents.any(
                          (event) =>
                              event.kind == kind && event.contains(_selected),
                        )
                        ? BoxDecoration(
                            color: _color(kind).withValues(alpha: .15),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: _color(kind).withValues(alpha: .6),
                            ),
                          )
                        : null,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _dot(_color(kind)),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            kind.title(widget.labels.bosnian),
                            style: TextStyle(
                              color: colors.secondary,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _dayCell(DateTime day, List<Occasion> events) {
    final colors = VaktijaPalette.of(context);
    final onDay = events.where((event) => event.contains(day)).toList();
    final selected = day == _selected;
    final today = day == _today;
    final primary = onDay.isEmpty ? null : _color(onDay.first.kind);
    return Padding(
      padding: const EdgeInsets.all(2),
      child: Semantics(
        button: true,
        selected: selected,
        onTap: () => _select(day),
        label:
            '${widget.labels.date(day)}${today ? ', ${_copy('danas', 'today')}' : ''}'
            '${onDay.isEmpty ? '' : ', ${onDay.map((event) => event.kind.title(widget.labels.bosnian)).join(', ')}'}',
        child: Material(
          color:
              primary?.withValues(alpha: colors.dark ? .18 : .10) ??
              Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(9),
            side: selected
                ? BorderSide(color: colors.gold, width: 2)
                : BorderSide.none,
          ),
          child: InkWell(
            key: ValueKey('calendar-day.${dayKey(day)}'),
            borderRadius: BorderRadius.circular(9),
            onTap: () => _select(day),
            excludeFromSemantics: true,
            child: ExcludeSemantics(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    '${day.day}',
                    style: TextStyle(
                      color: colors.text,
                      fontSize: 14,
                      fontWeight: selected || today
                          ? FontWeight.w700
                          : FontWeight.w500,
                      decoration: today ? TextDecoration.underline : null,
                      decorationColor: colors.gold,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 4),
                  SizedBox(
                    height: 9,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: 3,
                      children: [
                        for (final event in onDay) _dot(_color(event.kind)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _dot(Color color, {double size = 9}) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );

  Widget _occasionSources(List<(String, String)> sources) {
    final colors = VaktijaPalette.of(context);
    final style = TextStyle(color: colors.muted, fontSize: 11);
    Widget link(String reference, String url) => Semantics(
      link: true,
      child: InkWell(
        onTap: () async {
          try {
            await launchUrl(
              Uri.parse(url),
              mode: LaunchMode.externalApplication,
            );
          } catch (_) {
            // Leave the reference visible when no browser can open it.
          }
        },
        borderRadius: BorderRadius.circular(6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(reference, style: style),
            const SizedBox(width: 2),
            Icon(Icons.open_in_new_rounded, size: 12, color: colors.muted),
          ],
        ),
      ),
    );
    Widget dot() => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Text('·', style: style),
    );
    return Align(
      alignment: Alignment.centerRight,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerRight,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_copy('Izvor', 'Source'), style: style),
            for (final (reference, url) in sources) ...[
              dot(),
              link(reference, url),
            ],
          ],
        ),
      ),
    );
  }

  Widget _occasionRow(
    Occasion event, {
    bool upcoming = false,
    bool highlighted = false,
  }) {
    final colors = VaktijaPalette.of(context);
    final color = _color(event.kind);
    return Semantics(
      selected: highlighted,
      child: Container(
        key: ValueKey('occasion.${event.id}.${upcoming ? 'list' : 'day'}'),
        padding: EdgeInsets.all(highlighted ? 10 : 0),
        decoration: highlighted
            ? BoxDecoration(
                color: color.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: color.withValues(alpha: .6)),
              )
            : null,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: _dot(color, size: 10),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    event.kind == OccasionKind.sacredMonths
                        ? '${_copy('Sveti mjesec', 'Sacred month')} · '
                              '${_occasions.hijri!.monthName(event.start, widget.labels.bosnian)}'
                        : event.title(widget.labels.bosnian),
                    style: TextStyle(
                      color: colors.text,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    _eventDate(event),
                    style: TextStyle(
                      color: colors.secondary,
                      fontSize: 12,
                      height: 1.4,
                    ),
                  ),
                  if (upcoming && event.kind == OccasionKind.sacredMonths)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        [
                          _copy(
                            '${_occasions.hijri!.monthName(event.start, true)} je jedan od četiri sveta mjeseca. U njemu se treba posebno čuvati loših djela i činiti dobra.',
                            '${_occasions.hijri!.monthName(event.start, false)} is one of the four sacred months. In it one should especially guard against wrong deeds and do good.',
                          ),
                          if (_occasions.hijri!.monthNumber(event.start) == 1)
                            _copy(
                              'Najvrjedniji post nakon ramazana je post u muharremu.',
                              'The most virtuous fast after Ramadan is the fast in Muharram.',
                            ),
                        ].join(' '),
                        style: TextStyle(
                          color: colors.secondary,
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                    ),
                  if (upcoming && event.kind == OccasionKind.ashura)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        _copy(
                          'Dan Ašure je dan u kojem je Allah spasio Musaa i njegov narod. Post dana Ašure briše grijehe prethodne godine.',
                          'The Day of Ashura is the day on which Allah saved Musa and his people. Fasting the day of Ashura expiates the sins of the previous year.',
                        ),
                        style: TextStyle(
                          color: colors.secondary,
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                    ),
                  if (upcoming && event.kind == OccasionKind.arafah)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        _copy(
                          'Dan Arefata je dan u kojem hadžije stoje na Arefatu. Post dana Arefata briše grijehe prethodne i naredne godine.',
                          'The Day of Arafah is the day the pilgrims stand at Arafah. Fasting the Day of Arafah expiates the sins of the previous year and the coming year.',
                        ),
                        style: TextStyle(
                          color: colors.secondary,
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                    ),
                  if (upcoming && event.kind == OccasionKind.qadr)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        _copy(
                          'Lejletul-kadr je noć bolja od hiljadu mjeseci. Treba je tražiti u neparnim noćima posljednjih deset dana ramazana.',
                          'Laylat al-Qadr is a night better than a thousand months. It should be sought in the odd nights of the last ten days of Ramadan.',
                        ),
                        style: TextStyle(
                          color: colors.secondary,
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                    ),
                  if (event.projected || (upcoming && _ongoing(event)))
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        [
                          if (upcoming && _ongoing(event))
                            _copy('U toku', 'Ongoing'),
                          if (event.projected)
                            _copy('Očekivani datum', 'Expected date'),
                        ].join(' · '),
                        style: TextStyle(
                          color: _color(event.kind),
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  if (upcoming && event.kind == OccasionKind.sacredMonths)
                    _occasionSources([
                      (
                        _copy('Et-Tevba, 36.', 'At-Tawbah 36'),
                        'https://quran.com/9/36',
                      ),
                      if (_occasions.hijri!.monthNumber(event.start) == 1)
                        (
                          _copy('Muslim 1163', 'Muslim 1163'),
                          'https://sunnah.com/muslim:1163',
                        ),
                    ]),
                  if (upcoming && event.kind == OccasionKind.ashura)
                    _occasionSources([
                      (
                        _copy('Buharija 2004', 'Bukhari 2004'),
                        'https://sunnah.com/bukhari:2004',
                      ),
                      (
                        _copy('Muslim 1162', 'Muslim 1162'),
                        'https://sunnah.com/muslim:1162',
                      ),
                    ]),
                  if (upcoming && event.kind == OccasionKind.arafah)
                    _occasionSources([
                      (
                        _copy('Muslim 1162', 'Muslim 1162'),
                        'https://sunnah.com/muslim:1162',
                      ),
                    ]),
                  if (upcoming && event.kind == OccasionKind.qadr)
                    _occasionSources([
                      (
                        _copy('Kur’an 97:1–3', 'Quran 97:1–3'),
                        'https://quran.com/97',
                      ),
                      (
                        _copy('Buharija 2017', 'Bukhari 2017'),
                        'https://sunnah.com/bukhari:2017',
                      ),
                    ]),
                ],
              ),
            ),
            if (upcoming)
              Padding(
                padding: const EdgeInsets.only(top: 8, left: 6),
                child: Icon(
                  Icons.chevron_right_rounded,
                  color: colors.muted,
                  size: 20,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _sourceNote() {
    final colors = VaktijaPalette.of(context);
    final year = _month.year;
    final available = _occasions.years.containsKey(year);
    final failed = _openingError || _occasions.errors.contains(year);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _copy(
            'Datumi odabranih mubarek dana određeni su prema kalendarskim podacima Uprave za vjerske poslove Republike Turske (Diyanet), koje prati i Islamska zajednica u Bosni i Hercegovini. Moguća su manja odstupanja.',
            'The dates of the selected blessed days are based on calendar data from the Presidency of Religious Affairs of the Republic of Türkiye (Diyanet), also followed by the Islamic Community in Bosnia and Herzegovina. Minor differences are possible.',
          ),
          style: TextStyle(color: colors.muted, fontSize: 11, height: 1.5),
        ),
        if (_occasions.years[year]?.projected == true)
          Text(
            _copy(
              'Datumi za ovu godinu su očekivani i podložni izmjenama.',
              'Dates for this year are projected and subject to change.',
            ),
            style: TextStyle(color: colors.muted, fontSize: 11),
          ),
        if (!OccasionRepository.supports(year))
          Text(
            _copy(
              'Datumi odabranih dana nisu objavljeni za ovu godinu. Namaska vremena su dostupna.',
              'Occasion dates are not published for this year. Prayer times are available.',
            ),
            style: TextStyle(color: colors.muted, fontSize: 12),
          ),
        if (_occasions.loading(year))
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              _copy('Provjera novijih datuma…', 'Checking for updated dates…'),
              style: TextStyle(color: colors.muted, fontSize: 11),
            ),
          ),
        if (failed)
          Row(
            children: [
              Expanded(
                child: Text(
                  available
                      ? _copy(
                          'Provjera nije uspjela. Prikazani su sačuvani datumi.',
                          'Could not refresh. Showing saved dates.',
                        )
                      : _copy(
                          'Datumi trenutno nisu dostupni.',
                          'Occasion dates are currently unavailable.',
                        ),
                  style: TextStyle(color: colors.secondary, fontSize: 11),
                ),
              ),
              TextButton(
                onPressed: () {
                  if (_openingError) {
                    unawaited(_open());
                  } else {
                    _refreshYears(force: true);
                  }
                },
                child: Text(_copy('Ponovo', 'Retry')),
              ),
            ],
          ),
      ],
    );
  }
}
