import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaktija/app/components/vaktija_color_picker.dart';

const colors = [
  (label: 'Sky', color: Color(0xff3388dd)),
  (label: 'Mint', color: Color(0xff33bb99)),
  (label: 'Gold', color: Color(0xffddaa22)),
  (label: 'Rose', color: Color(0xffdd5577)),
  (label: 'Violet', color: Color(0xff9955cc)),
];

void main() {
  testWidgets('picker renders supplied colors and reports the selected index', (
    tester,
  ) async {
    var selected = 1;
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, update) => VaktijaColorPicker(
              colors: colors,
              selectedIndex: selected,
              onChanged: (index) => update(() => selected = index),
            ),
          ),
        ),
      ),
    );
    final violet = tester.widget<Container>(
      find.byKey(const ValueKey('color-ring-4')),
    );
    expect(
      ((violet.decoration! as BoxDecoration).border! as Border).top.color,
      colors[4].color,
    );
    await tester.tap(find.text('Violet'));
    await tester.pumpAndSettle();
    expect(selected, 4);
    expect(
      tester.getSemantics(find.byKey(const ValueKey('color-option-4'))),
      isSemantics(
        label: 'Violet',
        isSelected: true,
        isButton: true,
        isEnabled: true,
        isInMutuallyExclusiveGroup: true,
        hasTapAction: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('disabled picker wraps on narrow screens with large labels', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(200, 640);
    addTearDown(tester.view.reset);
    for (final brightness in [Brightness.light, Brightness.dark]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: const Scaffold(
              body: VaktijaColorPicker(
                colors: colors,
                selectedIndex: 1,
                onChanged: null,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final first = find.byKey(const ValueKey('color-option-0'));
      final last = find.byKey(const ValueKey('color-option-4'));
      expect(
        tester.getTopLeft(last).dy,
        greaterThan(tester.getTopLeft(first).dy),
      );
      expect(tester.getSize(first).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(first).height, greaterThanOrEqualTo(48));
      expect(tester.widget<InkWell>(last).onTap, isNull);
      expect(tester.takeException(), isNull);
    }
  });
}
