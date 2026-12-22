import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';

Future<void> _openInventory(WidgetTester tester) async {
  await pumpApp(tester);
  await goTab(tester, 'Inventory');
}

void main() {
  group('UI-05 Inventory (FR-07, FR-08, BR-13)', () {
    testWidgets('shows all six needed items', (tester) async {
      await _openInventory(tester);
      for (final name in [
        'Gel polish – Blush Pink',
        'Gel polish – Wine Red',
        'Base coat',
        'Top coat',
        'Acetone-free remover',
        'Nail tips (coffin)',
      ]) {
        expect(find.text(name), findsOneWidget, reason: name);
      }
    });

    testWidgets('stock level is written out for every state', (tester) async {
      await _openInventory(tester);
      expect(inCard('Top coat', find.text('In stock')), findsOneWidget);
      expect(inCard('Base coat', find.text('Low stock')), findsOneWidget);
      expect(
        inCard('Acetone-free remover', find.text('Out of stock')),
        findsOneWidget,
      );
    });

    testWidgets('BR-13: at the reorder level an item counts as low', (
      tester,
    ) async {
      await _openInventory(tester);
      expect(
        inCard('Base coat', find.text('2 bottles · Reorder at 2')),
        findsOneWidget,
      );
    });

    testWidgets('quantity text uses the unit and its plural', (tester) async {
      await _openInventory(tester);
      expect(
        inCard('Top coat', find.text('5 bottles · Reorder at 2')),
        findsOneWidget,
      );
      expect(
        inCard('Nail tips (coffin)', find.text('6 packs · Reorder at 2')),
        findsOneWidget,
      );
      expect(
        inCard('Acetone-free remover', find.text('0 bottles · Reorder at 1')),
        findsOneWidget,
      );
    });

    testWidgets('each item has a menu and no +/- buttons (D31)', (
      tester,
    ) async {
      await _openInventory(tester);
      expect(find.byTooltip('More actions for Top coat'), findsOneWidget);
      expect(
        inCard('Top coat', find.byIcon(CupertinoIcons.minus)),
        findsNothing,
      );
      expect(
        inCard('Top coat', find.byIcon(CupertinoIcons.plus)),
        findsNothing,
      );
    });

    testWidgets('the Add item button is available', (tester) async {
      await _openInventory(tester);
      expect(find.byTooltip('Add item'), findsOneWidget);
    });

    testWidgets('the All / Low stock / Out of stock filter is available', (
      tester,
    ) async {
      await _openInventory(tester);
      expect(find.text('All items (6)'), findsOneWidget);
      expect(find.text('Low stock (1)'), findsOneWidget);
      expect(find.text('Out of stock (1)'), findsOneWidget);
    });

    testWidgets('restocking a low item brings it back to In stock', (
      tester,
    ) async {
      await _openInventory(tester);
      expect(inCard('Base coat', find.text('Low stock')), findsOneWidget);
      await setStock(tester, 'Base coat', 3);
      expect(inCard('Base coat', find.text('In stock')), findsOneWidget);
      expect(
        inCard('Base coat', find.text('3 bottles · Reorder at 2')),
        findsOneWidget,
      );
    });
  });
}
