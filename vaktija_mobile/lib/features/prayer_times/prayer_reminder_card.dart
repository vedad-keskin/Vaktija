import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../app/vaktija_palette.dart';
import 'prayer_reminders.dart';
import 'timetable.dart';

const _ringingBell = AssetImage('$prayerAssets/ringing-bell-on.png');
const _outlineBell = AssetImage('$prayerAssets/ringing-bell-off.png');
const _ringingAlarm = AssetImage('$prayerAssets/alarm-clock-on.png');
const _outlineAlarm = AssetImage('$prayerAssets/alarm-clock-off.png');
const _bellPad = 4.0;

class PrayerReminderCard extends StatefulWidget {
  const PrayerReminderCard({
    super.key,
    required this.front,
    required this.decoration,
    required this.minHeight,
    required this.bellInset,
    required this.name,
    required this.labels,
    required this.enabled,
    required this.onToggle,
    this.alarmEnabled = const {},
    this.onToggleAlarm,
    this.interactionMotion,
  });

  final Widget Function([
    Widget? bells,
    double shift,
    double bellX,
    double bellWidth,
    double seamGap,
  ])
  front;
  final BoxDecoration decoration;
  final double minHeight;
  final double bellInset;
  final String name;
  final PrayerLabels labels;
  final Set<PrayerReminder> enabled;
  final ValueChanged<PrayerReminder> onToggle;
  final Set<PrayerReminder> alarmEnabled;
  final ValueChanged<PrayerReminder>? onToggleAlarm;
  final Animation<double>? interactionMotion;

  @override
  State<PrayerReminderCard> createState() => _PrayerReminderCardState();
}

class _PrayerReminderCardState extends State<PrayerReminderCard>
    with SingleTickerProviderStateMixin {
  late final _slide = AnimationController(
    vsync: this,
    lowerBound: 0,
    upperBound: 1,
    value: 0,
    duration: const Duration(milliseconds: 320),
  );
  int? _pointer;
  Duration _pressedAt = Duration.zero;
  bool _held = false;
  bool _pressAllowed = false;
  double _origin = 0;
  double _travel = 0;
  bool _dragging = false;

  bool get _canInteract =>
      !_slide.isAnimating && (widget.interactionMotion?.value ?? 0) == 0;

  void _pointerDown(PointerDownEvent event) {
    if (_pointer != null) {
      _pressAllowed = false;
      return;
    }
    _pointer = event.pointer;
    _pressedAt = event.timeStamp;
    _held = false;
    _pressAllowed = _canInteract;
  }

  void _pointerUp(PointerUpEvent event) {
    if (event.pointer != _pointer) return;
    _held = event.timeStamp - _pressedAt >= kLongPressTimeout;
    _pointer = null;
  }

  void _pointerCancel(PointerCancelEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    _pressAllowed = false;
  }

  void _tapBells() {
    if (!_pressAllowed || _held || !_canInteract) return;
    _go(_slide.value == 0 ? 1 : 0);
  }

  void _dragStart(DragStartDetails _) {
    _dragging = true;
    _origin = _slide.value.sign;
  }

  void _dragUpdate(DragUpdateDetails details) {
    if (!_pressAllowed || !_canInteract || _travel <= 0) return;
    _slide.value = (_slide.value - details.delta.dx / _travel).clamp(0.0, 1.0);
  }

  void _dragEnd(DragEndDetails details) {
    if (!_dragging) return;
    _dragging = false;
    final velocity = details.primaryVelocity ?? 0;
    final moved = (_origin - _slide.value) * _travel;
    if (velocity >= 700 || (velocity > -700 && moved >= 40)) {
      _go(math.max(0, _origin - 1));
    } else if (velocity <= -700 || (velocity < 700 && moved <= -40)) {
      _go(math.min(1, _origin + 1));
    } else {
      _go(_origin);
    }
  }

  void _dragCancel() {
    if (!_dragging) return;
    _dragging = false;
    _go(_origin);
  }

  void _go(double target) {
    if (target != 0) {
      unawaited(precacheImage(_ringingBell, context));
      unawaited(precacheImage(_outlineBell, context));
      if (widget.onToggleAlarm != null) {
        unawaited(precacheImage(_ringingAlarm, context));
        unawaited(precacheImage(_outlineAlarm, context));
      }
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _slide.value = target;
    } else {
      _slide.animateTo(
        target,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _closeFromOutside(PointerEvent _) {
    if (_slide.value == 0) return;
    _go(0);
  }

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final heading = widget.onToggleAlarm == null
        ? (widget.labels.bosnian ? 'Obavijesti' : 'Reminders')
        : (widget.labels.bosnian
              ? 'Obavijesti i alarmi'
              : 'Reminders and alarms');
    final openLabel = '${widget.name} · $heading';

    return TapRegion(
      behavior: HitTestBehavior.translucent,
      onTapOutside: _closeFromOutside,
      child: MouseRegion(
        onExit: _closeFromOutside,
        child: Listener(
          onPointerDown: _pointerDown,
          onPointerUp: _pointerUp,
          onPointerCancel: _pointerCancel,
          child: AnimatedBuilder(
            animation: Listenable.merge([
              _slide,
              ?widget.interactionMotion,
            ]),
            builder: (context, _) {
              final slide = _slide.value;
              final settled = slide == 0 || slide.abs() == 1;
              // Border takes 1px on each edge, so the three glyphs fill the
              // card instead of overflowing it by that pair of pixels.
              final bell = (widget.minHeight - _bellPad * 2 - 2) / 3;
              final slotWidth = widget.onToggleAlarm == null
                  ? bell
                  : bell * 2 + 6;
              final seamOnRight = slide > 0;
              final seam = Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: SizedBox(
                  key: const ValueKey('prayer-reminder-seam'),
                  width: 1,
                  child: ColoredBox(color: VaktijaPalette.of(context).border),
                ),
              );
              final bells = Semantics(
                button: slide == 0,
                label: slide == 0 ? openLabel : null,
                value: slide == 0
                    ? '${widget.enabled.length}/3${widget.onToggleAlarm == null ? '' : ' · ${widget.alarmEnabled.length}/3'}'
                    : null,
                onTap: slide == 0 && _canInteract ? () => _go(1) : null,
                child: GestureDetector(
                  key: const ValueKey('prayer-reminder-bells'),
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTap: _tapBells,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!seamOnRight) ...[
                        seam,
                        SizedBox(width: widget.bellInset / 2),
                      ],
                      for (final alarm in [
                        false,
                        if (widget.onToggleAlarm != null) true,
                      ]) ...[
                        if (alarm) const SizedBox(width: 6),
                        SizedBox(
                          width: bell,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: _bellPad,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                for (final reminder in PrayerReminder.values)
                                  PrayerReminderBell(
                                    reminder,
                                    enabled:
                                        (alarm
                                                ? widget.alarmEnabled
                                                : widget.enabled)
                                            .contains(reminder),
                                    alarm: alarm,
                                    size: bell,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      if (seamOnRight) ...[
                        SizedBox(width: widget.bellInset / 2),
                        seam,
                      ],
                    ],
                  ),
                ),
              );
              return Semantics(
                container: true,
                explicitChildNodes: true,
                child: IgnorePointer(
                  ignoring: !_canInteract,
                  child: Container(
                    constraints: BoxConstraints(minHeight: widget.minHeight),
                    decoration: widget.decoration,
                    clipBehavior: Clip.antiAlias,
                    child: Material(
                      type: MaterialType.transparency,
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final width = constraints.maxWidth;
                          final inset = widget.bellInset;
                          _travel = width;
                          final gap = inset / 2;
                          final leftX = gap;
                          final closedX = math.max(
                            leftX,
                            width - gap - slotWidth,
                          );
                          final bellX = (closedX - slide * width).clamp(
                            leftX,
                            closedX,
                          );
                          final shift = -slide * width;
                          final optionsLeft = bellX + slotWidth + gap + 1;
                          final optionsRight = inset;
                          return ClipRect(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              excludeFromSemantics: true,
                              onHorizontalDragStart: _dragStart,
                              onHorizontalDragUpdate: _dragUpdate,
                              onHorizontalDragEnd: _dragEnd,
                              onHorizontalDragCancel: _dragCancel,
                              child: Stack(
                                children: [
                                  widget.front(
                                    bells,
                                    shift,
                                    bellX,
                                    slotWidth,
                                    gap,
                                  ),
                                  if (slide != 0 &&
                                      optionsLeft + optionsRight < width)
                                    Positioned(
                                      left: optionsLeft,
                                      top: 0,
                                      right: optionsRight,
                                      bottom: 0,
                                      child: ExcludeSemantics(
                                        excluding: !settled,
                                        child: IgnorePointer(
                                          ignoring: slide.abs() != 1,
                                          child: Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              for (final reminder
                                                  in PrayerReminder.values)
                                                Expanded(
                                                  child:
                                                      widget.onToggleAlarm ==
                                                          null
                                                      ? _option(reminder)
                                                      : _pair(reminder),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _pair(PrayerReminder reminder) {
    final label = reminder.label(widget.labels);
    return Column(
      children: [
        Expanded(
          child: Row(
            children: [
              Expanded(child: _glyph(reminder)),
              Expanded(child: _glyph(reminder, alarm: true)),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 0, 2, 4),
          child: ExcludeSemantics(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11, height: 1.15),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _option(PrayerReminder reminder) {
    final label = reminder.label(widget.labels);
    return _glyph(
      reminder,
      spoken: label,
      footer: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11, height: 1.15),
          ),
        ),
      ),
    );
  }

  Widget _glyph(
    PrayerReminder reminder, {
    bool alarm = false,
    String? spoken,
    Widget? footer,
  }) {
    final enabled = (alarm ? widget.alarmEnabled : widget.enabled).contains(
      reminder,
    );
    final label = reminder.label(widget.labels);
    final kind = alarm
        ? 'Alarm'
        : (widget.labels.bosnian ? 'Obavijest' : 'Reminder');
    void toggle() =>
        (alarm ? widget.onToggleAlarm! : widget.onToggle)(reminder);
    final icon = LayoutBuilder(
      builder: (context, constraints) {
        final side = math.min(constraints.maxWidth, constraints.maxHeight);
        final size = footer == null
            ? (side - 4).clamp(0.0, 40.0)
            : 25.0;
        return Center(
          child: PrayerReminderBell(
            reminder,
            enabled: enabled,
            size: size,
            alarm: alarm,
            animate: true,
          ),
        );
      },
    );
    return Semantics(
      label: spoken ?? '$kind, $label',
      toggled: enabled,
      onTap: toggle,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: () {
            if (_pressAllowed && !_held && _canInteract) toggle();
          },
          child: footer == null
              ? icon
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    icon,
                    const SizedBox(height: 2),
                    footer,
                  ],
                ),
        ),
      ),
    );
  }
}

class PrayerReminderBell extends StatelessWidget {
  const PrayerReminderBell(
    this.reminder, {
    super.key,
    required this.enabled,
    required this.size,
    this.animate = false,
    this.alarm = false,
  });

  final PrayerReminder reminder;
  final bool enabled;
  final double size;
  final bool animate;
  final bool alarm;

  @override
  Widget build(BuildContext context) {
    final colors = VaktijaPalette.of(context);
    final bell = SizedBox.square(
      dimension: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image(
            image: alarm
                ? (enabled ? _ringingAlarm : _outlineAlarm)
                : (enabled ? _ringingBell : _outlineBell),
            color: enabled ? colors.gold : colors.muted,
            colorBlendMode: BlendMode.srcIn,
            excludeFromSemantics: true,
            gaplessPlayback: true,
          ),
          if (reminder.minutes != 0)
            Align(
              alignment: Alignment(0, alarm ? .19 : .23),
              child: ExcludeSemantics(
                child: Text(
                  '${reminder.minutes}',
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    color: enabled ? colors.surface : colors.text,
                    fontSize: size * (alarm ? .36 : .44),
                    fontWeight: FontWeight.w700,
                    height: 1,
                    letterSpacing: 0,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    if (!animate || MediaQuery.disableAnimationsOf(context)) return bell;
    final state = enabled ? 1.0 : 0.0;

    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: state, end: state),
        curve: Curves.easeOutCubic,
        duration: const Duration(milliseconds: 170),
        child: bell,
        builder: (context, value, child) => Transform.rotate(
          alignment: const Alignment(0, -.55),
          angle: .14 * math.sin(value * math.pi),
          child: child,
        ),
      ),
    );
  }
}
