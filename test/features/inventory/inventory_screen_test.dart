import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers.dart';

const wine = 'Gel polish – Wine Red';
const base = 'Base coat';
const remover = 'Acetone-free remover';

Future<void> openInventory(WidgetTester tester) async {
  await pumpApp(tester);
  await goTab(tester, 'Inventory');
  await tester.pumpAndSettle();
}

Future<void> openEditMenu(WidgetTester tester, String itemName) async {
  await tester.tap(find.byTooltip('More actions for $itemName'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Edit item'));
  await tester.pumpAndSettle();
}

Finder fieldByHintOrText(String text) =>
    find.widgetWithText(TextFormField, text);

void main() {
  testWidgets(
    'renders Figma SALON SUPPLIES header, search, counted filter pills, and item menu',
    (tester) async {
      await openInventory(tester);
      expect(find.text('SALON SUPPLIES'), findsOneWidget);
      expect(find.text('Stock levels'), findsOneWidget);
      expect(find.text('All items (6)'), findsOneWidget);
      expect(find.text('Low stock (1)'), findsOneWidget);
      expect(find.text('Out of stock (1)'), findsOneWidget);

      // Search filters items by name.
      await tester.enterText(
        find.widgetWithText(TextField, 'Search items'),
        'Wine',
      );
      await tester.pumpAndSettle();
      expect(find.text(wine), findsOneWidget);
      expect(find.text('Top coat'), findsNothing);
    },
  );

  testWidgets('going down to the reorder level shows Low stock', (
    tester,
  ) async {
    await openInventory(tester);
    expect(inCard(wine, find.text('In stock')), findsOneWidget);
    await setStock(tester, wine, 2);
    expect(inCard(wine, find.text('Low stock')), findsOneWidget);
    expect(find.text('Saved $wine: 2 bottles.'), findsOneWidget);
  });

  testWidgets('AC-07.3: cannot go below 0', (tester) async {
    await openInventory(tester);
    await openEditMenu(tester, base);
    expect(find.text('Update stock'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('inventory_quantity_field')),
      '-1',
    );
    await tester.tap(find.text('Save stock update'));
    await tester.pumpAndSettle();
    expect(find.text('Cannot be below 0.'), findsOneWidget);
  });

  testWidgets('editing an item updates its values and shows updated banner', (
    tester,
  ) async {
    await openInventory(tester);
    await openEditMenu(tester, base);
    expect(find.text('INVENTORY / EDIT ITEM'), findsOneWidget);
    expect(find.text('Current stock'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('inventory_name_field')),
      'Base gel',
    );
    await tester.enterText(
      find.byKey(const ValueKey('inventory_unit_field')),
      'jar',
    );
    await tester.enterText(
      find.byKey(const ValueKey('inventory_quantity_field')),
      '4',
    );
    await tester.enterText(
      find.byKey(const ValueKey('inventory_reorder_field')),
      '1',
    );
    final saveBtn = find.text('Save stock update');
    await tester.ensureVisible(saveBtn);
    await tester.pumpAndSettle();
    await tester.tap(saveBtn);
    await tester.pumpAndSettle();

    expect(find.text('Base gel updated'), findsOneWidget);
    expect(find.text(base), findsNothing);
    expect(
      inCard('Base gel', find.text('4 jars · reorder at 1')),
      findsOneWidget,
    );
  });

  testWidgets('editing rejects a blank name or unit', (tester) async {
    await openInventory(tester);
    await openEditMenu(tester, base);
    await tester.enterText(
      find.byKey(const ValueKey('inventory_name_field')),
      ' ',
    );
    await tester.enterText(
      find.byKey(const ValueKey('inventory_unit_field')),
      '',
    );
    final saveBtn = find.text('Save stock update');
    await tester.ensureVisible(saveBtn);
    await tester.pumpAndSettle();
    await tester.tap(saveBtn);
    await tester.pumpAndSettle();
    expect(find.text('Required.'), findsNWidgets(2));
  });

  testWidgets('Low stock and Out of stock filters show matching items', (
    tester,
  ) async {
    await openInventory(tester);

    await tester.tap(find.text('Low stock (1)'));
    await tester.pumpAndSettle();
    expect(find.text(base), findsOneWidget);
    expect(find.text(remover), findsNothing);
    expect(find.text('Top coat'), findsNothing);

    await tester.tap(find.text('Out of stock (1)'));
    await tester.pumpAndSettle();
    expect(find.text(remover), findsOneWidget);
    expect(find.text(base), findsNothing);
    expect(find.text('Top coat'), findsNothing);
  });

  testWidgets('adding an item via + Add item puts it in the list', (
    tester,
  ) async {
    await openInventory(tester);
    final addBtn = find.byTooltip('Add item');
    await tester.ensureVisible(addBtn);
    await tester.pumpAndSettle();
    await tester.tap(addBtn);
    await tester.pumpAndSettle();

    expect(find.text('New inventory item'), findsOneWidget);
    await tester.tap(find.text('Save item'));
    await tester.pumpAndSettle();
    expect(find.text('Required.'), findsNWidgets(2));

    await tester.enterText(
      find.byKey(const ValueKey('inventory_name_field')),
      'Cuticle oil',
    );
    await tester.enterText(
      find.byKey(const ValueKey('inventory_unit_field')),
      'bottle',
    );
    await tester.enterText(
      find.byKey(const ValueKey('inventory_quantity_field')),
      '1',
    );
    await tester.enterText(
      find.byKey(const ValueKey('inventory_reorder_field')),
      '2',
    );
    await tester.tap(find.text('Save item'));
    await tester.pumpAndSettle();

    expect(find.text('Cuticle oil updated'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Cuticle oil'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(inCard('Cuticle oil', find.text('Low stock')), findsOneWidget);
  });

  testWidgets(
    'deleting an item via item menu confirms and shows deleted notice',
    (tester) async {
      await openInventory(tester);
      await tester.tap(find.byTooltip('More actions for $wine'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete item'));
      await tester.pumpAndSettle();

      expect(find.text('Delete inventory item?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete item'));
      await tester.pumpAndSettle();

      expect(find.text('$wine deleted'), findsOneWidget);
      expect(find.text(wine), findsNothing);
      expect(find.text('All items (5)'), findsOneWidget);
    },
  );

  testWidgets('AC-08.3: restocking clears the Low stock label', (tester) async {
    await openInventory(tester);
    expect(inCard(base, find.text('Low stock')), findsOneWidget);
    await setStock(tester, base, 3);
    expect(inCard(base, find.text('In stock')), findsOneWidget);
  });
}
