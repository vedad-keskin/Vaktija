import 'package:flutter/material.dart';

import '../vaktija_palette.dart';

class VaktijaColorPicker extends StatelessWidget {
  const VaktijaColorPicker({
    super.key,
    required this.colors,
    required this.selectedIndex,
    required this.onChanged,
  }) : assert(selectedIndex >= 0 && selectedIndex < 5);

  final List<({String label, Color color})> colors;
  final int selectedIndex;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    assert(colors.length == 5, 'Provide exactly five labeled colors.');
    final palette = VaktijaPalette.of(context);
    return LayoutBuilder(
      builder: (context, bounds) {
        final columns = (bounds.maxWidth / 48).floor().clamp(1, 5);
        return Wrap(
          runSpacing: 4,
          children: [
            for (var index = 0; index < colors.length; index++)
              SizedBox(
                width: bounds.maxWidth / columns,
                child: Semantics(
                  label: colors[index].label,
                  button: true,
                  selected: selectedIndex == index,
                  enabled: onChanged != null,
                  inMutuallyExclusiveGroup: true,
                  excludeSemantics: true,
                  onTap: onChanged == null ? null : () => onChanged!(index),
                  child: InkWell(
                    key: ValueKey('color-option-$index'),
                    onTap: onChanged == null ? null : () => onChanged!(index),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 48),
                      padding: const EdgeInsets.symmetric(
                        vertical: 9,
                        horizontal: 2,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: selectedIndex == index
                              ? palette.accent
                              : Colors.transparent,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            key: ValueKey('color-ring-$index'),
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: colors[index].color,
                                width: 28 * .24,
                              ),
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            colors[index].label,
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 11, color: palette.text),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
