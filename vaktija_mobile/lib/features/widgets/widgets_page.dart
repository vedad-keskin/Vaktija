import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/components/vaktija_dialog.dart';
import '../../app/components/vaktija_button.dart';
import '../../app/components/vaktija_card.dart';
import '../../app/components/vaktija_page_heading.dart';
import '../../app/components/vaktija_tile_label.dart';
import '../../app/vaktija_palette.dart';
import '../prayer_times/timetable.dart';

class WidgetsPage extends StatefulWidget {
  const WidgetsPage({
    super.key,
    required this.header,
    required this.labels,
    required this.prepare,
    required this.configuration,
    required this.onBack,
  });

  final Widget header;
  final PrayerLabels labels;
  final Future<void> Function() prepare;
  final String configuration;
  final VoidCallback onBack;

  @override
  State<WidgetsPage> createState() => _WidgetsPageState();
}

class _WidgetsPageState extends State<WidgetsPage> with WidgetsBindingObserver {
  static const _channel = MethodChannel('vaktija/widgets');
  late Future<Map<String, Uint8List>> _previews;
  String? _openingLayout;
  Map<String, Uint8List> _previewImages = {};
  DateTime? _previewDate;

  bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  String _copy(String bs, String en) => widget.labels.bosnian ? bs : en;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _previews = _load();
  }

  @override
  void didUpdateWidget(WidgetsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.configuration != widget.configuration ||
        oldWidget.labels.bosnian != widget.labels.bosnian) {
      _previews = _load();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _previewDate != null &&
        !DateUtils.isSameDay(_previewDate, DateTime.now())) {
      _reload();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<Map<String, Uint8List>> _load() async {
    if (!_supported) return {};
    await widget.prepare();
    final images = await _channel.invokeMapMethod<String, Uint8List>(
      'previews',
    );
    if (images == null) throw StateError('Widget previews unavailable');
    return images;
  }

  void _reload() => setState(() {
    _previews = _load();
  });

  Future<void> _customize(String layout) async {
    if (_openingLayout != null) return;
    setState(() => _openingLayout = layout);
    try {
      final opened = await _channel.invokeMethod<bool>('customize', layout);
      if (!mounted || opened == true) return;
      setState(() => _openingLayout = null);
      await showDialog<void>(
        context: context,
        builder: (context) => VaktijaDialog(
          title: _copy('Dodajte vidžet', 'Add a widget'),
          content: Text(
            _copy(
              'Dodirnite i držite prazno mjesto na početnom ekranu telefona, '
                  'odaberite Vidžeti, zatim Vaktija. Prevucite željeni vidžet na ekran.',
              'Touch and hold an empty area on your phone’s home screen, '
                  'choose Widgets, then Vaktija. Drag your preferred widget onto the screen.',
            ),
          ),
          actions: [
            VaktijaButton(
              pill: true,
              onPressed: () => Navigator.pop(context),
              label: _copy('U redu', 'OK'),
            ),
          ],
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _copy(
                'Nije moguće otvoriti postavke vidžeta. Pokušajte ponovo.',
                'Could not open widget settings. Please try again.',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _openingLayout = null);
    }
  }

  @override
  Widget build(BuildContext context) {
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
                  VaktijaPageHeading(
                    title: _copy('Vidžeti', 'Widgets'),
                    backLabel: _copy(
                      'Nazad na vaktiju',
                      'Back to prayer times',
                    ),
                    onBack: widget.onBack,
                    description: _copy(
                      'Namaska vremena na početnom ekranu telefona.',
                      'Prayer times on your phone’s home screen.',
                    ),
                  ),
                  const SizedBox(height: 22),
                  if (!_supported)
                    Text(
                      _copy(
                        'Vidžeti su trenutno dostupni na Androidu.',
                        'Widgets are currently available on Android.',
                      ),
                      textAlign: TextAlign.center,
                    )
                  else
                    FutureBuilder<Map<String, Uint8List>>(
                      future: _previews,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState == ConnectionState.done &&
                            snapshot.hasData &&
                            !identical(_previewImages, snapshot.data)) {
                          _previewImages = snapshot.data!;
                          _previewDate = DateTime.now();
                        }
                        return Column(
                          children: [
                            if (snapshot.hasError) ...[
                              Text(
                                _copy(
                                  'Pregled nije dostupan. Pokušajte ponovo.',
                                  'Previews are unavailable. Please try again.',
                                ),
                              ),
                              VaktijaButton(
                                pill: true,
                                onPressed:
                                    snapshot.connectionState ==
                                        ConnectionState.waiting
                                    ? null
                                    : _reload,
                                label: _copy('Pokušaj ponovo', 'Try again'),
                              ),
                            ],
                            for (final layout in const [
                              'LIST',
                              'GRID',
                              'COUNTDOWN',
                              'OCCASION',
                              'FASTING',
                              'CHECKLIST',
                            ])
                              _card(
                                colors,
                                layout,
                                _previewImages[layout],
                                loading:
                                    snapshot.connectionState !=
                                    ConnectionState.done,
                              ),
                          ],
                        );
                      },
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _card(
    VaktijaPalette colors,
    String layout,
    Uint8List? preview, {
    required bool loading,
  }) {
    final (title, description) = switch (layout) {
      'CHECKLIST' => (
        _copy('Evidencija namaza', 'Prayer Checklist'),
        _copy(
          'Označite pet dnevnih namaza.',
          'Check off your five prayers.',
        ),
      ),
      'LIST' => (
        _copy('Lista namaza', 'Prayer List'),
        _copy(
          'Sva namaska vremena u preglednoj listi.',
          'Your daily prayer times in a clear list.',
        ),
      ),
      'GRID' => (
        _copy('Mreža namaza', 'Prayer Grid'),
        _copy(
          'Namaska vremena u dvije kolone.',
          'Prayer times in a compact two-column layout.',
        ),
      ),
      'FASTING' => (
        _copy('Odbrojavanje posta', 'Fasting Countdown'),
        _copy('Vrijeme do sehura ili iftara.', 'Time until suhoor or iftar.'),
      ),
      'OCCASION' => (
        _copy('Odbrojavanje događaja', 'Occasion Countdown'),
        _copy(
          'Dani do odabrane prilike, svetog mjeseca ili neparne noći ramazana.',
          'Days until an occasion, sacred month, or odd night of Ramadan.',
        ),
      ),
      _ => (
        _copy('Odbrojavanje namaza', 'Prayer Countdown'),
        _copy('Vrijeme do sljedećeg namaza.', 'Time until the next prayer.'),
      ),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: VaktijaCard(
        padding: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [colors.selected, colors.sky],
                ),
              ),
              padding: const EdgeInsets.all(20),
              child: preview != null
                  ? Image.memory(
                      preview,
                      gaplessPlayback: true,
                      fit: BoxFit.contain,
                      excludeFromSemantics: true,
                    )
                  : SizedBox(
                      height:
                          ['COUNTDOWN', 'FASTING', 'OCCASION'].contains(layout)
                          ? 80
                          : 180,
                      child: Center(
                        child: loading
                            ? const CircularProgressIndicator()
                            : Icon(
                                Icons.widgets_outlined,
                                size: 40,
                                color: colors.muted,
                              ),
                      ),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  VaktijaTileLabel(title: title, subtitle: description),
                  const SizedBox(height: 14),
                  VaktijaButton(
                    key: ValueKey('customize-$layout'),
                    pill: true,
                    width: double.infinity,
                    minimumHeight: 48,
                    backgroundColor: colors.heroGold,
                    color: colors.sky,
                    outline: BorderSide.none,
                    icon: Icons.tune_rounded,
                    iconSize: 18,
                    loading:
                        _openingLayout == layout ||
                        (loading && _openingLayout == null),
                    onPressed: _openingLayout != null || loading
                        ? null
                        : () => _customize(layout),
                    label: loading
                        ? _copy('Priprema…', 'Preparing…')
                        : _copy('Prilagodi i dodaj', 'Customize and add'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
