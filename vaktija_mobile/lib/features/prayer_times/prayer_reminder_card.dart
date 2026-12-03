import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../app/vaktija_palette.dart';
import 'prayer_reminders.dart';
import 'timetable.dart';

const _ringingBell = AssetImage('$prayerAssets/ringing-bell-on.png');
const _outlineBell = AssetImage('$prayerAssets/ringing-bell-off.png');
const prayerReminderStripHeight = 21.0;
const prayerReminderStripWidth = 60.0;

class PrayerReminderCard extends StatefulWidget {
  const PrayerReminderCard({
    super.key,
    required this.front,
    required this.decoration,
    required this.minHeight,
    required this.name,
    required this.labels,
    required this.enabled,
    required this.onToggle,
    this.interactionMotion,
    this.paused = false,
  });

  final Widget Function([Widget? bells, double shift]) front;
  final BoxDecoration decoration;
  final double minHeight;
  final String name;
  final PrayerLabels labels;
  final Set<PrayerReminder> enabled;
  final ValueChanged<PrayerReminder> onToggle;
  final Animation<double>? interactionMotion;
  final bool paused;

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
    final heading = widget.labels.bosnian ? 'Obavijesti' : 'Reminders';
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
            animation: Listenable.merge([_slide, ?widget.interactionMotion]),
            builder: (context, _) {
              final slide = _slide.value;
              final settled = slide == 0 || slide.abs() == 1;
              final bells = PrayerReminderLaunch(
                onOpen: _tapBells,
                child: Semantics(
                  button: slide == 0,
                  label: slide == 0 ? openLabel : null,
                  value: slide == 0 ? '${widget.enabled.length}/3' : null,
                  onTap: slide == 0 && _canInteract ? () => _go(1) : null,
                  child: FittedBox(
                    key: const ValueKey('prayer-reminder-bells'),
                    fit: BoxFit.scaleDown,
                    child: SizedBox(
                      width: prayerReminderStripWidth,
                      height: prayerReminderStripHeight,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          for (final reminder in PrayerReminder.values)
                            PrayerReminderBell(
                              reminder,
                              enabled: widget.enabled.contains(reminder),
                              paused: widget.paused,
                              size: 18,
                            ),
                        ],
                      ),
                    ),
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
                          _travel = width;
                          final shift = -slide * width;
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
                                  widget.front(bells, shift),
                                  if (slide != 0)
                                    Positioned(
                                      left: width + shift,
                                      top: 0,
                                      bottom: 0,
                                      width: width,
                                      child: ExcludeSemantics(
                                        excluding: !settled,
                                        child: IgnorePointer(
                                          ignoring: slide.abs() != 1,
                                          child: Padding(
                                            padding: const EdgeInsets.fromLTRB(
                                              10,
                                              7,
                                              10,
                                              2,
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  openLabel,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    color: VaktijaPalette.of(
                                                      context,
                                                    ).secondary,
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                                Expanded(
                                                  child: Row(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .stretch,
                                                    children: [
                                                      for (final reminder
                                                          in PrayerReminder
                                                              .values)
                                                        Expanded(
                                                          child: _option(
                                                            reminder,
                                                          ),
                                                        ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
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

  Widget _option(PrayerReminder reminder) {
    final enabled = widget.enabled.contains(reminder);
    final label = reminder.label(widget.labels);
    void toggle() => widget.onToggle(reminder);
    return Semantics(
      label: enabled && widget.paused
          ? "$label, ${widget.labels.bosnian ? 'uključeno, pauzirano' : 'enabled, paused'}"
          : label,
      toggled: enabled,
      onTap: toggle,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: () {
            if (_pressAllowed && !_held && _canInteract) toggle();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 5,
                children: [
                  PrayerReminderBell(
                    reminder,
                    enabled: enabled,
                    paused: widget.paused,
                    size: 25,
                    animate: true,
                  ),
                  Text(
                    label,
                    style: const TextStyle(fontSize: 11, height: 1.15),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PrayerReminderLaunch extends StatelessWidget {
  const PrayerReminderLaunch({
    super.key,
    required this.onOpen,
    required this.child,
  });

  final VoidCallback onOpen;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

class PrayerReminderBell extends StatelessWidget {
  const PrayerReminderBell(
    this.reminder, {
    super.key,
    required this.enabled,
    required this.size,
    this.animate = false,
    this.badge,
    this.paused = false,
  });

  final PrayerReminder reminder;
  final bool enabled;
  final double size;
  final bool animate;
  final String? badge;
  final bool paused;

  @override
  Widget build(BuildContext context) {
    final colors = VaktijaPalette.of(context);
    final sleeping = enabled && paused;
    final activeColor = sleeping
        ? (colors.dark ? const Color(0xff9cabbc) : const Color(0xff61748a))
        : colors.gold;
    final bell = SizedBox.square(
      dimension: size,
      child: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [
          Image(
            image: enabled ? _ringingBell : _outlineBell,
            color: enabled ? activeColor : colors.muted,
            colorBlendMode: BlendMode.srcIn,
            excludeFromSemantics: true,
            gaplessPlayback: true,
          ),
          if (badge != null || reminder.minutes != 0)
            Align(
              alignment: const Alignment(0, .23),
              child: ExcludeSemantics(
                child: Text(
                  badge ?? '${reminder.minutes}',
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    color: enabled ? colors.surface : colors.text,
                    fontSize: size * .44,
                    fontWeight: FontWeight.w700,
                    height: 1,
                    letterSpacing: 0,
                  ),
                ),
              ),
            ),
          if (sleeping)
            Positioned(
              right: -size * .18,
              top: -size * .10,
              child: Text(
                'Z',
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  color: activeColor,
                  fontSize: size * .28,
                  height: 1,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
        ],
      ),
    );
    if (!animate || sleeping || MediaQuery.disableAnimationsOf(context))
      return bell;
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
