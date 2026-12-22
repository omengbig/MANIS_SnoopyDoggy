import 'package:flutter_application_1/repositories/mock/mock_repositories.dart';
import 'package:flutter_application_1/providers/data_providers.dart';
import 'package:flutter_application_1/models/service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers.dart';

Finder field(String label) => find.widgetWithText(TextFormField, label);

Future<void> openServices(WidgetTester tester) async {
  await pumpApp(tester);
  await goTab(tester, 'More');
  await tester.tap(find.text('Services'));
  await tester.pumpAndSettle();
}

Future<void> save(WidgetTester tester, [String label = 'Save service']) async {
  final button = find.widgetWithText(FilledButton, label);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('AC-06.4: price ≤ 0 is rejected and values are kept', (
    tester,
  ) async {
    await openServices(tester);
    await tester.tap(find.byTooltip('Add service'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Service name'), 'Chrome Powder');
    await tester.enterText(field('Price (RM)'), '0');
    await save(tester);
    expect(find.text('Price must be more than RM 0.'), findsOneWidget);
    expect(find.text('Chrome Powder'), findsOneWidget);

    await tester.enterText(field('Duration (minutes)'), '200');
    await save(tester);
    expect(find.text('Duration must be 45–180 minutes.'), findsOneWidget);
  });

  testWidgets('prices that parse but are not money are rejected', (
    tester,
  ) async {
    await openServices(tester);
    await tester.tap(find.byTooltip('Add service'));
    await tester.pumpAndSettle();
    for (final bad in ['NaN', 'Infinity', '1e3', '60.555', '-5']) {
      await tester.enterText(field('Price (RM)'), bad);
      await save(tester);
      expect(
        find.text('Enter a price like 60 or 60.50.'),
        findsOneWidget,
        reason: bad,
      );
    }
  });

  testWidgets('duplicate check ignores extra spaces', (tester) async {
    await openServices(tester);
    await tester.tap(find.byTooltip('Add service'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Service name'), '  gel   manicure ');
    await tester.enterText(field('Price (RM)'), '60');
    await save(tester);
    expect(
      find.text('A service called "gel manicure" already exists.'),
      findsOneWidget,
    );
  });

  testWidgets('duplicate name is flagged', (tester) async {
    await openServices(tester);
    await tester.tap(find.byTooltip('Add service'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Service name'), 'gel manicure');
    await tester.enterText(field('Price (RM)'), '60');
    await save(tester);
    expect(
      find.text('A service called "gel manicure" already exists.'),
      findsOneWidget,
    );
  });

  testWidgets('editing a price updates the list', (tester) async {
    await openServices(tester);
    await tester.tap(find.text('Gel Manicure'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Price (RM)'), '65');
    await save(tester, 'Save changes');
    // Figma `4:207`: price beside the name, then type and duration.
    expect(inCard('Gel Manicure', find.text('RM 65.00')), findsOneWidget);
    expect(
      inCard('Gel Manicure', find.text('Manicure · 2 hours')),
      findsOneWidget,
    );
  });

  testWidgets('BR-15: deleting a booked service only deactivates it', (
    tester,
  ) async {
    await openServices(tester);
    expect(inCard('Gel Manicure', find.text('Deactivate')), findsOneWidget);
    await tester.tap(find.text('Gel Manicure'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete service'));
    await tester.pumpAndSettle();
    await tapAlert(tester, 'Delete');
    expect(
      find.text(
        'Gel Manicure has bookings, so it was deactivated instead of deleted.',
      ),
      findsOneWidget,
    );
    expect(find.text('Gel Manicure'), findsNothing);
    await tester.tap(find.text('Inactive (2)'));
    await tester.pumpAndSettle();
    expect(inCard('Gel Manicure', find.text('Activate')), findsOneWidget);
  });

  testWidgets('deleting an unbooked service removes it', (tester) async {
    await openServices(tester);
    await tester.tap(find.text('Inactive (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('French Tips'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete service'));
    await tester.pumpAndSettle();
    await tapAlert(tester, 'Delete');
    expect(find.text('French Tips'), findsNothing);
  });

  testWidgets('service type is chosen from an iOS action sheet', (
    tester,
  ) async {
    await openServices(tester);
    await tester.tap(find.text('Gel Manicure'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Service type'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pedicure'));
    await tester.pumpAndSettle();
    await save(tester, 'Save changes');
    expect(
      inCard('Gel Manicure', find.text('Pedicure · 2 hours')),
      findsOneWidget,
    );
  });

  testWidgets('pull to refresh shows services added in the database', (
    tester,
  ) async {
    final repo = MockServiceRepository(MockAppointmentRepository(), []);
    await pumpApp(
      tester,
      overrides: [serviceRepositoryProvider.overrideWithValue(repo)],
    );
    await goTab(tester, 'More');
    await tester.tap(find.text('Services'));
    await tester.pumpAndSettle();
    expect(find.text('No services yet'), findsOneWidget);

    // Added elsewhere (Supabase dashboard, another device).
    await repo.save(
      const Service(
        serviceId: '',
        name: 'Cat Eye Gel',
        serviceType: 'Manicure',
        priceRm: 85,
        durationMax: 150,
      ),
    );
    await tester.drag(find.text('No services yet'), const Offset(0, 300));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Cat Eye Gel'), findsOneWidget);
    expect(find.text('RM 85.00'), findsOneWidget);
    expect(find.text('Manicure · 2 hr 30 min'), findsOneWidget);
  });
}
