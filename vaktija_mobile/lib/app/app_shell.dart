import 'dart:async';
import 'update_visuals.dart';
import 'local_writes.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';

import '../features/calendar/calendar_page.dart';
import '../features/duas/dua_catalog.dart';
import '../features/duas/duas_page.dart';
import '../features/notifications/notifications_page.dart';
import '../features/prayer_times/prayer_page.dart';
import '../features/prayer_times/prayer_reminder_controller.dart';
import '../features/prayer_times/prayer_reminders.dart';
import '../features/prayer_times/prayer_repository.dart';
import '../features/prayer_times/prayer_widgets.dart';
import '../features/prayer_times/timetable.dart';
import '../features/qibla/qibla_page.dart';
import '../features/settings/settings_page.dart';
import '../features/widgets/widgets_page.dart';
import 'mobile_header.dart';
import '../features/prayer_times/prayer_controls.dart';
import 'method_choice.dart';
import 'play_update_card.dart';
import 'vaktija_palette.dart';

enum _Overlay { none, menu, cities }

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.repository,
    required this.onThemeChanged,
    this.startupComplete = true,
    this.headerLogo,
  });

  final PrayerRepository repository;
  final ValueChanged<bool> onThemeChanged;
  final bool startupComplete;
  final GlobalKey? headerLogo;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _fullscreenChannel = MethodChannel('vaktija/fullscreen');
  static const _fullscreenPreference = 'fullscreen';
  static const _updatesChannel = MethodChannel('vaktija/updates');
  static const _updatePromptPreference = 'playUpdatePromptAt';
  bool _checkingUpdates = false;
  bool _checkPending = false;
  bool _pendingUserInitiated = false;
  int? _versionCode;
  bool _installingUpdate = false;
  PlayUpdateStage? _updateStage;
  double? _updateProgress;
  bool _updateHidden = false;
  int _updateRevision = 0;
  late final _fullscreenTransition = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  )..addStatusListener(_syncSystemBars);

  late final _fullscreenMotion = _fullscreenTransition.drive(
    CurveTween(curve: const Interval(0, .6, curve: Curves.easeInOut)),
  );
  late final _fullscreenRowsMotion = _fullscreenTransition.drive(
    CurveTween(curve: const Interval(.6, 1, curve: Curves.easeInOut)),
  );

  late PrayerCity _city;
  PrayerMethod? _method;
  late bool _bosnian;
  late bool _hour12;
  late bool _showIntro;
  late final PrayerReminderController _reminderController;
  bool _fullscreen = false;
  bool _systemFullscreen = false;
  final _headerKey = GlobalKey();
  final _cityPopup = OverlayPortalController();
  final _readerMenuAnchor = LayerLink();
  final _bookmarks = <DuaCollection, List<String>>{};
  Future<bool> _bookmarkWrite = Future.value(true);
  var _overlay = _Overlay.none;
  var _section = MobileSection.prayerTimes;
  late final _widgets = PrayerWidgets(widget.repository);
  StreamSubscription<Uri?>? _widgetTaps;
  bool _pendingWidgetTap = false;
  DateTime? _calendarDate;

  PrayerCatalog get _catalog => widget.repository.catalog;
  DuaCollection? get _readingCollection => switch (_section) {
    MobileSection.duas => DuaCollection.duas,
    MobileSection.dhikr => DuaCollection.dhikr,
    _ => null,
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      _updatesChannel.setMethodCallHandler((call) async {
        if (call.method == 'state') {
          _updateRevision++;
          _receiveUpdateState(call.arguments as Map<Object?, Object?>?);
        }
      });
    }
    PrayerReminders.calendarTarget.addListener(_onCalendarNotification);
    if (PrayerWidgets.supported) {
      _widgetTaps = HomeWidget.widgetClicked.listen(_onWidgetTap);
      unawaited(
        HomeWidget.initiallyLaunchedFromHomeWidget().then(_onWidgetTap),
      );
    }
    final preferences = widget.repository.preferences;
    // Lay out the saved view underneath the splash before it fades away.
    _fullscreen = preferences.getBool(_fullscreenPreference) == true;
    if (_fullscreen) _fullscreenTransition.value = 1;
    _city = _catalog.city(preferences.getInt('city'));
    _method = switch (preferences.getString('method')) {
      'angle' => PrayerMethod.angle,
      'iz' => PrayerMethod.iz,
      _ => null,
    };
    final locale = WidgetsBinding.instance.platformDispatcher.locale;
    final savedLanguage = preferences.getString('language');
    _bosnian = savedLanguage != null
        ? savedLanguage == 'bs'
        : const {
                'bs',
                'hr',
                'sr',
                'cnr',
                'sl',
                'mk',
                'sq',
                'bg',
                'el',
                'ro',
                'tr',
              }.contains(locale.languageCode) ||
              const {
                'BA',
                'HR',
                'RS',
                'ME',
                'SI',
                'MK',
                'AL',
                'XK',
                'BG',
                'GR',
                'RO',
                'TR',
              }.contains(locale.countryCode);
    _hour12 = preferences.getString('clock') == '12';
    _showIntro = preferences.getBool('intro') != false;
    _reminderController = PrayerReminderController(
      widget.repository,
      widgets: _widgets,
      city: _city,
      method: _method,
      labels: _catalog.labels(_bosnian),
      onSaveError: () {
        if (!mounted || _section == MobileSection.prayerTimes) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_reminderController.error!)));
      },
    );
    _finishStartup();
  }

  @override
  void didUpdateWidget(AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.startupComplete) _finishStartup();
  }

  void _finishStartup() {
    if (!widget.startupComplete) return;
    _syncSystemBars(_fullscreenTransition.status);
    _syncWidgets();
    if (_method == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _chooseMethod());
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _consumeWidgetTap();
      _onCalendarNotification();
      unawaited(_checkForUpdates());
      if (PrayerReminders.supported) {
        unawaited(
          PrayerReminders.initialize(_catalog.labels(_bosnian)).catchError((
            Object error,
          ) {
            debugPrint('Could not initialize notifications: $error');
          }),
        );
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.startupComplete) {
      _onCalendarNotification();
      unawaited(_checkForUpdates());
      _syncWidgets();
      unawaited(_reminderController.checkStatus());
      _reminderController.updateConfiguration(
        _city,
        _method,
        _catalog.labels(_bosnian),
        refresh: true,
      );
    }
  }

  void _syncWidgets({bool refreshReminders = false}) {
    final labels = _catalog.labels(_bosnian);
    _reminderController.updateConfiguration(
      _city,
      _method,
      labels,
      refresh: refreshReminders,
    );
    unawaited(_widgets.configure(_city, _method, labels, hour12: _hour12));
  }

  bool get _updatesVisible =>
      mounted &&
      widget.startupComplete &&
      _method != null &&
      _overlay == _Overlay.none &&
      (ModalRoute.of(context)?.isCurrent ?? true) &&
      (WidgetsBinding.instance.lifecycleState == null ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed);

  Future<void> _checkForUpdates({bool userInitiated = false}) async {
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        !_updatesVisible ||
        _installingUpdate)
      return;
    if (_checkingUpdates) {
      _checkPending = true;
      _pendingUserInitiated |= userInitiated;
      return;
    }
    userInitiated |= _pendingUserInitiated;
    _pendingUserInitiated = false;
    _checkingUpdates = true;
    _checkPending = false;
    var starting = userInitiated;
    try {
      final revision = _updateRevision;
      final state = await _updatesChannel
          .invokeMapMethod<String, Object?>('check')
          .timeout(const Duration(seconds: 15));
      if (!_updatesVisible || revision != _updateRevision) return;
      _receiveUpdateState(state);
      final status = state?['status'];
      if (status == 'available' &&
          _updateStage != null &&
          _updateStage != PlayUpdateStage.downloadFailed) {
        return;
      }
      if (status != 'available' &&
          !(userInitiated && (status == 'failed' || status == 'canceled'))) {
        return;
      }
      final code = state?['versionCode'] as int?;
      if (code == null || code <= 0) return;
      final prefs = widget.repository.preferences;
      final key = '$_updatePromptPreference.$code';
      final now = DateTime.now().millisecondsSinceEpoch;
      final previous = prefs.getInt(key);
      if (!userInitiated &&
          previous != null &&
          now - previous < const Duration(days: 1).inMilliseconds) {
        return;
      }
      if (!_updatesVisible || revision != _updateRevision) return;
      // Save before consent so dismissal and process death keep the cooldown.
      if (!await prefs.setInt(key, now)) return;
      if (!_updatesVisible || revision != _updateRevision) return;
      starting = true;
      final accepted = await _updatesChannel.invokeMethod<bool>('start');
      if (!mounted) return;
      if (accepted != true) {
        _receiveUpdateState({'status': 'canceled'});
      } else if (_updateStage == null ||
          _updateStage == PlayUpdateStage.downloadFailed) {
        _receiveUpdateState({'status': 'pending'});
      }
    } catch (error) {
      debugPrint('Could not check Google Play updates: $error');
      if (starting && mounted) _receiveUpdateState({'status': 'failed'});
    } finally {
      _checkingUpdates = false;
      if (_checkPending && _updatesVisible)
        unawaited(_checkForUpdates(userInitiated: _pendingUserInitiated));
    }
  }

  void _receiveUpdateState(Map<Object?, Object?>? state) {
    if (!mounted) return;
    final code = state?['versionCode'] as int?;
    if (code != null &&
        code > 0 &&
        _versionCode != null &&
        code < _versionCode!) {
      return;
    }
    final newer = code != null && code > 0 && code != _versionCode;
    if (code != null && code > 0) _versionCode = code;
    final status = state?['status'];
    final next = switch (status) {
      'pending' || 'downloading' => PlayUpdateStage.downloading,
      'downloaded' => PlayUpdateStage.ready,
      'installing' => PlayUpdateStage.installing,
      'failed' =>
        _installingUpdate || _updateStage == PlayUpdateStage.installFailed
            ? PlayUpdateStage.installFailed
            : PlayUpdateStage.downloadFailed,
      _ => null,
    };
    if (!newer) {
      // Play can briefly report available before its download status catches up.
      if (status == 'available' && _updateStage == PlayUpdateStage.downloading)
        return;
      final downloaded =
          _updateStage == PlayUpdateStage.ready ||
          _updateStage == PlayUpdateStage.installFailed ||
          _updateStage == PlayUpdateStage.saveFailed ||
          _updateStage == PlayUpdateStage.installing;
      if (downloaded &&
          (next == PlayUpdateStage.downloading || status == 'available')) {
        return;
      }
      if (_installingUpdate &&
          _updateStage == PlayUpdateStage.installing &&
          next == PlayUpdateStage.ready) {
        return;
      }
    }
    final total = state?['total'] as num? ?? 0;
    final downloaded = state?['downloaded'] as num? ?? 0;
    setState(() {
      if (status == 'failed' ||
          status == 'canceled' ||
          status == 'unavailable') {
        _installingUpdate = false;
      }
      if (newer || next != _updateStage) _updateHidden = false;
      _updateStage = next;
      _updateProgress = total > 0 ? (downloaded / total).clamp(0.0, 1.0) : null;
    });
  }

  Future<void> _installUpdate() async {
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        !_updatesVisible ||
        _installingUpdate)
      return;
    setState(() {
      _installingUpdate = true;
      _updateStage = PlayUpdateStage.installing;
    });
    var saved = false;
    try {
      if (_reminderController.saving ||
          _reminderController.savingTimetableNotification) {
        throw StateError('Reminder settings are still being saved');
      }
      await _bookmarkWrite.timeout(const Duration(seconds: 8));
      await LocalWrites.flush().timeout(const Duration(seconds: 8));
      saved = true;
      if (!mounted ||
          !_installingUpdate ||
          _updateStage != PlayUpdateStage.installing)
        return;
      if (!_updatesVisible) {
        if (mounted) {
          setState(() {
            _installingUpdate = false;
            _updateStage = PlayUpdateStage.ready;
          });
        }
        return;
      }
      await _updatesChannel.invokeMethod<void>('complete');
    } catch (error) {
      debugPrint('Could not finish Google Play update: $error');
      if (mounted) {
        setState(() {
          _installingUpdate = false;
          _updateStage = saved
              ? PlayUpdateStage.installFailed
              : PlayUpdateStage.saveFailed;
        });
      }
    }
  }

  void _onCalendarNotification() {
    final value = PrayerReminders.calendarTarget.value;
    if (!mounted || value == null || !widget.startupComplete || _method == null)
      return;
    PrayerReminders.calendarTarget.value = null;
    setState(() => _calendarDate = DateTime.parse(value));
    _selectSection(MobileSection.calendar);
  }

  void _onWidgetTap(Uri? uri) {
    if (!mounted || uri?.scheme != 'vaktija' || uri?.host != 'widgets') return;
    _pendingWidgetTap = true;
    _consumeWidgetTap();
  }

  void _consumeWidgetTap() {
    if (!mounted ||
        !_pendingWidgetTap ||
        !widget.startupComplete ||
        _method == null) {
      return;
    }
    _pendingWidgetTap = false;
    _selectSection(MobileSection.prayerTimes);
  }

  Future<void> _chooseMethod() async {
    if (!mounted) return;
    final method = await showDialog<PrayerMethod>(
      context: context,
      barrierDismissible: false,
      barrierColor: const Color(0xb8001511),
      builder: (context) => MethodChoice(labels: _catalog.labels(_bosnian)),
    );
    if (mounted && method != null) _selectMethod(method);
  }

  void _selectMethod(PrayerMethod method) {
    setState(() {
      _method = method;
      _setOverlay(_Overlay.none);
    });
    unawaited(
      _persist(
        'method',
        () => widget.repository.preferences.setString('method', method.name),
        syncWidgets: true,
      ),
    );
    unawaited(_checkForUpdates());
  }

  Future<void> _persist(
    String key,
    Future<bool> Function() operation, {
    bool syncWidgets = false,
    bool refreshReminders = false,
  }) async {
    try {
      await LocalWrites.run(key, operation);
      if (syncWidgets && mounted) {
        _syncWidgets(refreshReminders: refreshReminders);
        _consumeWidgetTap();
      }
    } catch (error) {
      debugPrint('Could not save Vaktija preferences: $error');
    }
  }

  void _toggleOverlay(_Overlay overlay) => setState(() {
    _setOverlay(_overlay == overlay ? _Overlay.none : overlay);
  });

  void _selectSection(MobileSection section) {
    if (_readingCollection != null && section != _section) {
      FocusScope.of(context).unfocus();
    }
    setState(() {
      _setOverlay(_Overlay.none);
      _section = section;
    });
  }

  List<String> _bookmarksFor(DuaCollection collection) =>
      _bookmarks.putIfAbsent(
        collection,
        () =>
            widget.repository.preferences.getStringList(
              collection.bookmarkKey,
            ) ??
            [],
      );

  Future<bool> _saveBookmarks(DuaCollection collection, List<String> ids) {
    _bookmarks[collection] = ids;
    final preferences = widget.repository.preferences;
    // Finish writes in order even if the reader closes and reopens.
    return _bookmarkWrite = _bookmarkWrite.then((_) async {
      try {
        await LocalWrites.run(
          collection.bookmarkKey,
          () => preferences.setStringList(collection.bookmarkKey, ids),
        );
        return true;
      } catch (_) {
        return false;
      }
    });
  }

  void _closeOverlay() {
    setState(() => _setOverlay(_Overlay.none));
    unawaited(_checkForUpdates());
  }

  bool _closeMenuOnPageDrag(ScrollStartNotification notification) {
    if (_overlay != _Overlay.menu || notification.dragDetails == null) {
      return false;
    }
    if (notification.context?.findAncestorWidgetOfExactType<VaktijaMenu>() !=
        null) {
      return false;
    }
    _closeOverlay();
    return false;
  }

  void _setFullscreen(bool enabled) {
    setState(() {
      _fullscreen = enabled;
      _setOverlay(_Overlay.none);
    });
    if (MediaQuery.disableAnimationsOf(context)) {
      _fullscreenTransition.value = enabled ? 1 : 0;
    } else if (enabled) {
      _fullscreenTransition.forward();
    } else {
      _fullscreenTransition.reverse();
    }
    unawaited(
      _persist(
        _fullscreenPreference,
        () => widget.repository.preferences.setBool(
          _fullscreenPreference,
          enabled,
        ),
      ),
    );
  }

  void _syncSystemBars(AnimationStatus status) {
    if (!widget.startupComplete || status.isAnimating) return;
    final enabled = status == AnimationStatus.completed;
    if (_systemFullscreen == enabled) return;
    _systemFullscreen = enabled;
    unawaited(_setSystemFullscreen(enabled));
  }

  Future<void> _setSystemFullscreen(bool enabled) async {
    try {
      switch (defaultTargetPlatform) {
        case TargetPlatform.android:
          await _fullscreenChannel.invokeMethod<void>('setEnabled', enabled);
        case TargetPlatform.iOS:
          await SystemChrome.setEnabledSystemUIMode(
            enabled ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
          );
        default:
          break;
      }
    } on PlatformException catch (error) {
      debugPrint('Could not update fullscreen system bars: $error');
    } on MissingPluginException catch (error) {
      debugPrint('Fullscreen system bars are unavailable: $error');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      _updatesChannel.setMethodCallHandler(null);
    }
    PrayerReminders.calendarTarget.removeListener(_onCalendarNotification);
    _reminderController.dispose();
    unawaited(_widgetTaps?.cancel());
    if (_systemFullscreen) unawaited(_setSystemFullscreen(false));
    _fullscreenTransition.dispose();
    super.dispose();
  }

  void _setOverlay(_Overlay overlay) {
    _overlay = overlay;
    if (overlay == _Overlay.cities) {
      _cityPopup.show();
    } else if (_cityPopup.isShowing) {
      _cityPopup.hide();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = VaktijaPalette.of(context);
    final labels = _catalog.labels(_bosnian);
    final preferences = widget.repository.preferences;
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final showUpdate =
        widget.startupComplete &&
        _updateStage != null &&
        !_updateHidden &&
        _overlay == _Overlay.none &&
        keyboardInset == 0;
    final safeInsets = MediaQuery.viewPaddingOf(context);
    final padding = MediaQuery.paddingOf(context);

    final collection = _readingCollection;
    final reading = collection != null;
    final scrollingHeader = _section != MobileSection.prayerTimes;
    final mobileHeader = MobileHeader(
      key: _headerKey,
      labels: labels,
      city: _city,
      logoKey: widget.headerLogo,
      showLogo: widget.startupComplete,
      footer: _section == MobileSection.prayerTimes
          ? ListenableBuilder(
              listenable: _reminderController,
              builder: (context, _) => PrayerControls(
                labels: labels,
                paused: _reminderController.paused,
                onPause: _reminderController.supported && _method != null
                    ? () => _reminderController.setPaused(
                        !_reminderController.paused,
                      )
                    : null,
                onFullscreen: () => _setFullscreen(true),
              ),
            )
          : null,
      menuOpen: _overlay == _Overlay.menu,
      citiesOpen: _overlay == _Overlay.cities,
      cityPopup: _cityPopup,
      cityInsets: safeInsets.copyWith(
        bottom: keyboardInset > safeInsets.bottom
            ? keyboardInset
            : safeInsets.bottom,
      ),
      cityChoices: (height) => CityChoices(
        labels: labels,
        city: _city,
        cities: _catalog.cities,
        maxHeight: height,
        onCity: (city) {
          setState(() {
            _city = city;
            _setOverlay(_Overlay.none);
          });
          unawaited(
            _persist(
              'city',
              () => preferences.setInt('city', city.id),
              syncWidgets: true,
            ),
          );
        },
      ),
      onHome: () => _selectSection(MobileSection.prayerTimes),
      onMenu: () => _toggleOverlay(_Overlay.menu),
      onCities: () => _toggleOverlay(_Overlay.cities),
    );
    final menu = Align(
      alignment: Alignment.topCenter,
      child: VaktijaMenu(
        open: _overlay == _Overlay.menu,
        labels: labels,
        section: _section,
        method: _method,
        onSection: _selectSection,
        onMethod: _selectMethod,
        onTheme: (dark) {
          widget.onThemeChanged(dark);
          unawaited(
            _persist(
              'theme',
              () => preferences.setString('theme', dark ? 'dark' : 'light'),
            ),
          );
        },
        onLanguage: (bosnian) {
          setState(() => _bosnian = bosnian);
          unawaited(
            _persist(
              'language',
              () => preferences.setString('language', bosnian ? 'bs' : 'en'),
              syncWidgets: true,
            ),
          );
        },
        onDismiss: _closeOverlay,
      ),
    );
    final sectionHeader = scrollingHeader
        ? CompositedTransformTarget(
            link: _readerMenuAnchor,
            child: mobileHeader,
          )
        : mobileHeader;

    final reserveUpdate =
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android &&
        !_fullscreen;
    final updateCard = showUpdate
        ? PlayUpdateCard(
            stage: _updateStage!,
            bosnian: _bosnian,
            progress: _updateProgress,
            onDismiss: () => setState(() => _updateHidden = true),
            onAction: () => unawaited(
              _updateStage == PlayUpdateStage.downloadFailed
                  ? _checkForUpdates(userInitiated: true)
                  : _installUpdate(),
            ),
          )
        : null;

    return PopScope<Object?>(
      canPop:
          (!widget.startupComplete || !_fullscreen) &&
          _section == MobileSection.prayerTimes &&
          _overlay == _Overlay.none,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || !widget.startupComplete) return;
        if (_fullscreen) {
          _setFullscreen(false);
        } else if (_overlay != _Overlay.none) {
          _closeOverlay();
        } else if (_section != MobileSection.prayerTimes) {
          _selectSection(MobileSection.prayerTimes);
        }
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value:
            (colors.dark
                    ? SystemUiOverlayStyle.light
                    : SystemUiOverlayStyle.dark)
                .copyWith(
                  statusBarColor: Colors.transparent,
                  systemNavigationBarColor: const Color(0xff041e1b),
                  systemNavigationBarIconBrightness: Brightness.light,
                  systemNavigationBarContrastEnforced: false,
                ),
        child: Scaffold(
          // The city popup accounts for the keyboard without resizing the header.
          resizeToAvoidBottomInset: reading,
          backgroundColor: const Color(0xff041e1b),
          // Leave the fixed header its space on short landscape screens.
          body: UpdateLayout(
            reserve: reserveUpdate,
            panel: updateCard,
            color: colors.surface,
            child: TweenAnimationBuilder<EdgeInsets>(
              tween: EdgeInsetsTween(
                end: EdgeInsets.only(
                  top: padding.top,
                  bottom: reserveUpdate ? 0 : padding.bottom,
                ),
              ),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              curve: Curves.easeInOut,
              builder: (context, insets, child) => ExcludeFocus(
                excluding: _installingUpdate,
                child: AbsorbPointer(
                  absorbing: _installingUpdate,
                  child: Padding(
                    padding: padding.copyWith(top: 0, bottom: insets.bottom),
                    child: ColoredBox(
                      color: colors.surface,
                      child: Padding(
                        padding: EdgeInsets.only(top: insets.top),
                        child: child,
                      ),
                    ),
                  ),
                ),
              ),
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                removeBottom: true,
                removeLeft: true,
                removeRight: true,
                child: Column(
                  children: [
                    if (!scrollingHeader)
                      AnimatedBuilder(
                        animation: _fullscreenTransition,
                        builder: (context, child) {
                          final progress = _fullscreenMotion.value;
                          if (progress == 1) return const SizedBox.shrink();
                          final changing = _fullscreen || progress > 0;
                          return ClipRect(
                            child: Align(
                              alignment: Alignment.topCenter,
                              heightFactor: 1 - progress,
                              child: Opacity(
                                opacity: 1 - progress,
                                child: ExcludeFocus(
                                  excluding: changing,
                                  child: ExcludeSemantics(
                                    excluding: changing,
                                    child: IgnorePointer(
                                      ignoring: changing,
                                      child: child,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                        child: mobileHeader,
                      ),
                    Expanded(
                      child: NotificationListener<ScrollStartNotification>(
                        onNotification: _closeMenuOnPageDrag,
                        child: Stack(
                          children: [
                            IndexedStack(
                              index: _section.index,
                              sizing: StackFit.expand,
                              children: [
                                PrayerPage(
                                  repository: widget.repository,
                                  reminderController: _reminderController,
                                  active: _section == MobileSection.prayerTimes,
                                  city: _city,
                                  method: _method,
                                  labels: labels,
                                  hour12: _hour12,
                                  fullscreen: _fullscreen,
                                  fullscreenMotion: _fullscreenMotion,
                                  fullscreenRowsMotion: _fullscreenRowsMotion,
                                  onEnterFullscreen: () => _setFullscreen(true),
                                  onExitFullscreen: () => _setFullscreen(false),
                                ),
                                for (final section in MobileSection.values.skip(
                                  1,
                                ))
                                  if (section == _section && collection != null)
                                    DuasPage(
                                      key: ValueKey(collection),
                                      collection: collection,
                                      header: sectionHeader,
                                      language: _bosnian ? 'bs' : 'en',
                                      bookmarks: _bookmarksFor(collection),
                                      onSaveBookmarks: (ids) =>
                                          _saveBookmarks(collection, ids),
                                      onBack: () => _selectSection(
                                        MobileSection.prayerTimes,
                                      ),
                                    )
                                  else if (section == _section &&
                                      section == MobileSection.calendar)
                                    CalendarPage(
                                      reminderController: _reminderController,
                                      initialDate: _calendarDate,
                                      header: sectionHeader,
                                      repository: widget.repository,
                                      city: _city,
                                      method: _method,
                                      labels: labels,
                                      hour12: _hour12,
                                      onBack: () => _selectSection(
                                        MobileSection.prayerTimes,
                                      ),
                                    )
                                  else if (section == _section &&
                                      section == MobileSection.qibla)
                                    QiblaPage(
                                      header: sectionHeader,
                                      city: _city,
                                      language: _bosnian ? 'bs' : 'en',
                                      onBack: () => _selectSection(
                                        MobileSection.prayerTimes,
                                      ),
                                    )
                                  else if (section == _section &&
                                      section == MobileSection.notifications)
                                    NotificationsPage(
                                      hour12: _hour12,
                                      header: sectionHeader,
                                      controller: _reminderController,
                                      onBack: () => _selectSection(
                                        MobileSection.prayerTimes,
                                      ),
                                    )
                                  else if (section == _section &&
                                      section == MobileSection.widgets)
                                    WidgetsPage(
                                      header: sectionHeader,
                                      labels: labels,
                                      prepare: () => _widgets.preparePreview(
                                        _city,
                                        _method,
                                        labels,
                                        hour12: _hour12,
                                      ),
                                      configuration:
                                          '${_city.id}.${_method?.name}.${_hour12 ? '12' : '24'}',
                                      onBack: () => _selectSection(
                                        MobileSection.prayerTimes,
                                      ),
                                    )
                                  else if (section == _section &&
                                      section == MobileSection.settings)
                                    SettingsPage(
                                      header: sectionHeader,
                                      labels: labels,
                                      hour12: _hour12,
                                      showIntro: _showIntro,
                                      reminders: _reminderController,
                                      onClock: (hour12) {
                                        if (hour12 == _hour12) return;
                                        setState(() => _hour12 = hour12);
                                        unawaited(
                                          _persist(
                                            'clock',
                                            () => preferences.setString(
                                              'clock',
                                              hour12 ? '12' : '24',
                                            ),
                                            syncWidgets: true,
                                            refreshReminders: true,
                                          ),
                                        );
                                      },
                                      onIntro: (enabled) {
                                        if (enabled == _showIntro) return;
                                        setState(() => _showIntro = enabled);
                                        unawaited(
                                          _persist(
                                            'intro',
                                            () => preferences.setBool(
                                              'intro',
                                              enabled,
                                            ),
                                          ),
                                        );
                                      },
                                      onBack: () => _selectSection(
                                        MobileSection.prayerTimes,
                                      ),
                                    )
                                  else
                                    const SizedBox.shrink(),
                              ],
                            ),
                            if (_overlay != _Overlay.none)
                              Positioned.fill(
                                child: GestureDetector(
                                  onTap: _closeOverlay,
                                  behavior: _overlay == _Overlay.menu
                                      ? HitTestBehavior.translucent
                                      : HitTestBehavior.opaque,
                                  excludeFromSemantics: true,
                                ),
                              ),
                            Positioned.fill(
                              child: scrollingHeader
                                  ? CompositedTransformFollower(
                                      link: _readerMenuAnchor,
                                      targetAnchor: Alignment.bottomLeft,
                                      showWhenUnlinked: false,
                                      // Constrain the menu inside the follower's full hit area.
                                      child: Padding(
                                        padding: EdgeInsets.only(
                                          bottom:
                                              _readerMenuAnchor
                                                  .leaderSize
                                                  ?.height ??
                                              0,
                                        ),
                                        child: menu,
                                      ),
                                    )
                                  : menu,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
