import 'package:flutter/material.dart';
import 'update_visuals.dart';

import 'components/vaktija_button.dart';
import 'components/vaktija_card.dart';
import 'vaktija_palette.dart';

enum PlayUpdateStage {
  downloading,
  ready,
  installing,
  downloadFailed,
  installFailed,
  saveFailed,
}

class PlayUpdateCard extends StatelessWidget {
  const PlayUpdateCard({
    super.key,
    required this.stage,
    required this.bosnian,
    required this.onAction,
    required this.onDismiss,
    this.progress,
  });

  final PlayUpdateStage stage;
  final bool bosnian;
  final double? progress;
  final VoidCallback onAction;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = VaktijaPalette.of(context);
    String copy(String bs, String en) => bosnian ? bs : en;
    final downloading = stage == PlayUpdateStage.downloading;
    final installing = stage == PlayUpdateStage.installing;
    final failed =
        stage == PlayUpdateStage.downloadFailed ||
        stage == PlayUpdateStage.installFailed ||
        stage == PlayUpdateStage.saveFailed;
    final title = switch (stage) {
      PlayUpdateStage.downloading => copy(
        'Preuzimanje ažuriranja…',
        'Downloading update…',
      ),
      PlayUpdateStage.ready => copy('Ažuriranje je spremno', 'Update ready'),
      PlayUpdateStage.installing => copy(
        'Instaliranje ažuriranja…',
        'Installing update…',
      ),
      PlayUpdateStage.downloadFailed => copy(
        'Preuzimanje nije uspjelo',
        'Download interrupted',
      ),
      PlayUpdateStage.saveFailed => copy(
        'Postavke nisu sačuvane',
        'Could not save settings',
      ),
      PlayUpdateStage.installFailed => copy(
        'Ažuriranje nije uspjelo',
        'Could not install update',
      ),
    };
    final detail = switch (stage) {
      PlayUpdateStage.downloading => copy(
        'Možete nastaviti koristiti aplikaciju.',
        'You can keep using the app.',
      ),
      PlayUpdateStage.ready => copy(
        'Ponovo pokrenite aplikaciju da završite ažuriranje.',
        'Restart the app to finish updating.',
      ),
      PlayUpdateStage.installing => copy(
        'Google Play će završiti ažuriranje i ponovo pokrenuti aplikaciju.',
        'Google Play will finish updating and restart the app.',
      ),
      PlayUpdateStage.downloadFailed => copy(
        'Provjerite vezu i pokušajte ponovo.',
        'Check your connection and try again.',
      ),
      PlayUpdateStage.saveFailed => copy(
        'Pokušajte ponovo prije ponovnog pokretanja.',
        'Retry saving before restarting.',
      ),
      PlayUpdateStage.installFailed => copy(
        'Pokušajte ponovo pokrenuti aplikaciju.',
        'Try restarting the app again.',
      ),
    };
    return VaktijaCard(
      key: const ValueKey('play-update-card'),
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 12),
      child: Builder(
        builder: (context) {
          final content = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    failed
                        ? Icons.refresh_rounded
                        : Icons.system_update_rounded,
                    color: colors.heroGold,
                    size: 24,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Semantics(
                      header: true,
                      liveRegion: true,
                      child: Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium!
                            .copyWith(
                              decoration: TextDecoration.none,
                              color: colors.text,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                  ),
                  if (downloading || failed)
                    IconButton(
                      tooltip: copy('Sakrij ažuriranje', 'Hide update'),
                      onPressed: onDismiss,
                      icon: Icon(
                        Icons.close_rounded,
                        color: colors.secondary,
                        size: 20,
                      ),
                    )
                  else
                    const SizedBox(height: 40),
                ],
              ),
              if (!downloading && !(stage == PlayUpdateStage.ready))
                Text(
                  detail,
                  style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                    color: colors.secondary,
                    fontSize: 14,
                    decoration: TextDecoration.none,
                  ),
                ),
              if (downloading ||
                  installing ||
                  stage == PlayUpdateStage.ready) ...[
                const SizedBox(height: 6),
                UpdateProgress(
                  key: const ValueKey('play-update-progress'),
                  value: stage == PlayUpdateStage.ready
                      ? 1
                      : installing
                      ? null
                      : progress,
                  color: colors.heroGold,
                  backgroundColor: colors.selected,
                  label: title,
                  pixel: false,
                ),
              ],
              if (!downloading && !installing) ...[
                const SizedBox(height: 6),
                TweenAnimationBuilder<double>(
                  key: const ValueKey('play-update-actions'),
                  tween: Tween(begin: 0, end: 1),
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 250),
                  curve: Curves.easeOutCubic,
                  builder: (context, value, child) => IgnorePointer(
                    ignoring: value < 1,
                    child: Opacity(
                      opacity: value,
                      child: Transform.translate(
                        offset: Offset(0, 8 * (1 - value)),
                        child: child,
                      ),
                    ),
                  ),
                  child: OverflowBar(
                    alignment: MainAxisAlignment.end,
                    spacing: 8,
                    overflowSpacing: 8,
                    children: [
                      VaktijaButton(
                        label: copy('Kasnije', 'Later'),
                        pill: true,
                        backgroundColor: Colors.transparent,
                        onPressed: onDismiss,
                        outline: BorderSide.none,
                        color: colors.secondary,
                      ),
                      VaktijaButton(
                        label: stage == PlayUpdateStage.downloadFailed
                            ? copy('Pokušaj ponovo', 'Try again')
                            : copy('Ponovo pokreni', 'Restart'),
                        icon: stage == PlayUpdateStage.downloadFailed
                            ? Icons.refresh_rounded
                            : Icons.restart_alt_rounded,
                        onPressed: onAction,
                        pill: true,
                        color: colors.sky,
                        backgroundColor: colors.heroText,
                        outline: BorderSide.none,
                      ),
                    ],
                  ),
                ),
              ],
            ],
          );
          return MediaQuery.disableAnimationsOf(context)
              ? content
              : AnimatedSize(
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.bottomCenter,
                  child: content,
                );
        },
      ),
    );
  }
}
