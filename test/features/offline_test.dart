import 'dart:async';

import 'package:flutter_application_1/repositories/mock/mock_repositories.dart';
import 'package:flutter_application_1/services/offline.dart';
import 'package:flutter_application_1/providers/data_providers.dart';
import 'package:flutter_application_1/models/inventory_item.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers.dart';

const wine = 'Gel polish – Wine Red';

class _CountingInventory extends MockInventoryRepository {
  final saved = <InventoryItem>[];
  var failAll = false;

  @override
  Future<List<InventoryItem>> all() =>
      failAll ? Future.error(StateError('network down')) : super.all();

  @override
  Future<InventoryItem> save(InventoryItem item) {
    saved.add(item);
    return super.save(item);
  }
}

class _Offline extends Online {
  @override
  bool build() => false;
}

void main() {
  test(
    'NFR-SUS-03: last good response is served when the network fails',
    () async {
      mockLatency = Duration.zero;
      final repo = _CountingInventory();
      final c = ProviderContainer(
        overrides: [inventoryRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(c.dispose);

      repo.failAll = true;
      await expectLater(c.read(inventoryProvider.future), throwsStateError);

      repo.failAll = false;
      c.invalidate(inventoryProvider);
      expect(await c.read(inventoryProvider.future), hasLength(6));

      repo.failAll = true;
      c.invalidate(inventoryProvider);
      expect(await c.read(inventoryProvider.future), hasLength(6));
    },
  );

  testWidgets(
    'NFR-04: offline stock edit is queued, then synced on reconnect',
    (tester) async {
      final repo = _CountingInventory();
      final net = StreamController<bool>();
      addTearDown(net.close);
      await pumpApp(
        tester,
        connectivity: net.stream,
        overrides: [inventoryRepositoryProvider.overrideWithValue(repo)],
      );
      await goTab(tester, 'Inventory');

      net.add(false);
      await tester.pumpAndSettle();
      await setStock(tester, wine, 2);
      expect(repo.saved, isEmpty, reason: 'nothing sent while offline');
      expect(
        inCard(wine, find.text('2 bottles · Reorder at 2')),
        findsOneWidget,
      );
      expect(find.textContaining('1 waiting.'), findsOneWidget);

      net.add(true);
      await tester.pumpAndSettle();
      expect(repo.saved.single.quantity, 2);
      expect(
        inCard(wine, find.text('2 bottles · Reorder at 2')),
        findsOneWidget,
      );
    },
  );

  test('queued edits survive an app restart and sync when online', () async {
    mockLatency = Duration.zero;
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    const edited = InventoryItem(
      itemId: 'inv-3',
      name: 'Base coat',
      unit: 'bottle',
      quantity: 7,
      reorderLevel: 2,
    );

    final before = ProviderContainer(
      overrides: [
        localStoreProvider.overrideWithValue(LocalStore(prefs)),
        onlineProvider.overrideWith(_Offline.new),
      ],
    );
    before.read(pendingStockProvider.notifier).add(edited);
    before.dispose();

    final repo = _CountingInventory();
    final after = ProviderContainer(
      overrides: [
        localStoreProvider.overrideWithValue(LocalStore(prefs)),
        inventoryRepositoryProvider.overrideWithValue(repo),
        connectivityProvider.overrideWithValue(const Stream.empty()),
      ],
    );
    addTearDown(after.dispose);
    expect(after.read(pendingStockProvider), contains('inv-3'));
    await pumpEventQueue();
    expect(repo.saved.single.quantity, 7);
    expect(after.read(pendingStockProvider), isEmpty);
  });
}
