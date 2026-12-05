import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaktija/app/components/vaktija_search_field.dart';

void main() {
  testWidgets('search delegates changes and shows clear only when available', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    var query = '';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VaktijaSearchField(
            controller: controller,
            hintText: 'Search',
            clearLabel: 'Clear search',
            onClear: controller.clear,
            onChanged: (value) => query = value,
          ),
        ),
      ),
    );
    expect(find.byTooltip('Clear search'), findsNothing);
    await tester.enterText(find.byType(TextField), 'prayer');
    await tester.pump();
    expect(query, 'prayer');
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();
    expect(controller.text, isEmpty);
    expect(find.byTooltip('Clear search'), findsNothing);
    controller.text = 'saved';
    await tester.pump();
    expect(find.byTooltip('Clear search'), findsOneWidget);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VaktijaSearchField(controller: controller, hintText: 'Search'),
        ),
      ),
    );
    expect(find.byType(IconButton), findsNothing);
  });
}
