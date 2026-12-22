import 'package:flutter_application_1/models/customer.dart';
import 'package:flutter_application_1/providers/data_providers.dart';
import 'package:flutter_application_1/repositories/mock/mock_repositories.dart';
import 'package:flutter_application_1/repositories/supabase_repositories.dart';
import 'package:flutter_application_1/services/offline.dart';
import 'package:flutter_application_1/widgets/async_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../helpers.dart';

const _unavailable = 'Allergy information unavailable';

/// Like Supabase when `customers` loads and `customer_profiles` doesn't.
class _FlakyProfiles extends MockCustomerRepository {
  _FlakyProfiles({this.down = true});
  bool down;

  List<Customer> _strip(List<Customer> list) => !down
      ? list
      : [
          for (final c in list)
            Customer(
              customerId: c.customerId,
              whatsappPhone: c.whatsappPhone,
              name: c.name,
              profile: const CustomerProfile.unavailable(),
            ),
        ];

  @override
  Future<List<Customer>> all() async => _strip(await super.all());

  @override
  Future<List<Customer>> byIds(Set<String> customerIds) async =>
      _strip(await super.byIds(customerIds));
}

SupabaseCustomerRepository _supabase({
  required bool profilesFail,
}) => SupabaseCustomerRepository(
  SupabaseClient(
    'https://example.supabase.co',
    'test-anon-key',
    httpClient: MockClient((req) async {
      final profiles = req.url.path.endsWith('/customer_profiles');
      final failed = profiles && profilesFail;
      return http.Response(
        failed
            ? '{"code":"42501","message":"permission denied"}'
            : profiles
            ? '[]'
            : '[{"customer_id":"cus-1","whatsapp_phone":"1","name":"Aina"}]',
        failed ? 403 : 200,
        request: req,
        headers: {'content-type': 'application/json'},
      );
    }),
  ),
);

Future<_FlakyProfiles> _pump(WidgetTester tester) async {
  final repo = _FlakyProfiles();
  await pumpApp(
    tester,
    overrides: [customerRepositoryProvider.overrideWithValue(repo)],
  );
  return repo;
}

Future<void> _retry(WidgetTester tester, _FlakyProfiles repo) async {
  repo.down = false;
  await tester.tap(find.text('Retry'));
  await tester.pumpAndSettle();
  expect(find.byType(AllergyUnavailableCard), findsNothing);
  expect(find.text(_unavailable), findsNothing);
}

void main() {
  test('a failed profile load differs from having no profile (D11)', () async {
    for (final fails in [true, false]) {
      final repo = _supabase(profilesFail: fails);
      expect((await repo.all()).single.profile.loadFailed, fails);
      expect((await repo.byIds({'cus-1'})).single.profile.loadFailed, fails);
    }
  });

  test('a failed profile load is not kept as the offline copy', () async {
    mockLatency = Duration.zero;
    final store = LocalStore();
    final repo = _FlakyProfiles(down: false);
    final c = ProviderContainer(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        customerRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(c.dispose);
    await c.read(customersProvider.future);
    await c.read(pendingBookingsProvider.future);
    final customers = store.read('customers');
    final bookings = store.read('bookings:pending');
    expect(customers, contains('Acetone'));
    expect(bookings, isNotNull);

    repo.down = true;
    c
      ..invalidate(customersProvider)
      ..invalidate(pendingBookingsProvider);
    final shown = await c.read(customersProvider.future);
    await c.read(pendingBookingsProvider.future);
    expect(shown.every((x) => x.profile.loadFailed), isTrue);
    expect(store.read('customers'), customers);
    expect(store.read('bookings:pending'), bookings);
  });

  testWidgets('customer profile: says unavailable and blocks editing', (
    tester,
  ) async {
    final repo = await _pump(tester);
    await goTab(tester, 'Customers');
    await tester.tap(find.text('Aina Sofea'));
    await tester.pumpAndSettle();
    expect(find.text(_unavailable), findsOneWidget);
    expect(find.text('Allergy information not provided.'), findsNothing);
    expect(find.text('No notes yet.'), findsNothing);
    final edit = find.widgetWithText(OutlinedButton, 'Edit profile and notes');
    expect(tester.widget<OutlinedButton>(edit).onPressed, isNull);

    await _retry(tester, repo);
    expect(find.text('Acetone'), findsOneWidget);
    expect(tester.widget<OutlinedButton>(edit).onPressed, isNotNull);
  });

  testWidgets('customer list: flags each customer and blocks editing', (
    tester,
  ) async {
    final repo = await _pump(tester);
    await goTab(tester, 'Customers');
    expect(inCard('Aina Sofea', find.text(_unavailable)), findsOneWidget);
    await tester.tap(find.byTooltip('Profile actions for Aina Sofea'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit profile'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('customer_allergy_field')), findsNothing);
    await tester.tapAt(Offset.zero); // close the menu
    await tester.pumpAndSettle();

    await _retry(tester, repo);
    expect(inCard('Aina Sofea', find.text('Allergy: Acetone')), findsOneWidget);
  });

  testWidgets('schedule and appointment detail say unavailable', (
    tester,
  ) async {
    final repo = await _pump(tester);
    expect(inCard('Aina Sofea', find.text(_unavailable)), findsOneWidget);
    await tester.tap(find.text('Aina Sofea'));
    await tester.pumpAndSettle();
    expect(find.text('Appointment detail'), findsOneWidget);
    expect(find.byType(AllergyUnavailableCard), findsOneWidget);

    await _retry(tester, repo);
    expect(find.text('Allergy: Acetone'), findsOneWidget);
    // The schedule underneath was reloaded too.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text(_unavailable), findsNothing);
  });

  testWidgets('requests say unavailable, not "not provided"', (tester) async {
    final repo = await _pump(tester);
    await goTab(tester, 'Requests');
    expect(find.text('Allergy information unavailable.'), findsWidgets);
    expect(find.text('Allergy information not provided.'), findsNothing);
    await _retry(tester, repo);
    expect(find.text('Allergy information unavailable.'), findsNothing);
  });
}
