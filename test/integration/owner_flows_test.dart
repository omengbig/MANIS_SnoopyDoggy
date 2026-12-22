import 'package:flutter_application_1/repositories/mock/mock_repositories.dart';
import 'package:flutter_application_1/repositories/mock/seed.dart';
import 'package:flutter_application_1/providers/data_providers.dart';
import 'package:flutter_application_1/models/appointment.dart';
import 'package:flutter_application_1/models/enums.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers.dart';

class _Offline extends Online {
  @override
  bool build() => false;
}

class _FailingAppointments extends MockAppointmentRepository {
  @override
  Future<Appointment> changeStatus(
    String appointmentId,
    AppointmentStatus next,
  ) async => throw Exception('network down');
}

Future<void> _logIn(WidgetTester tester) async {
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Enter your email'),
    mockOwnerEmail,
  );
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Enter your password'),
    mockOwnerPassword,
  );
  await tester.tap(find.text('Log in'));
  await tester.pumpAndSettle();
}

Future<void> _confirm(WidgetTester tester, String customer) async {
  await tester.tap(inCard(customer, find.text('Accept')));
  await tester.pumpAndSettle();
  await tapAlert(tester, 'Accept booking');
}

Future<void> _reject(WidgetTester tester, String customer) async {
  await tester.tap(inCard(customer, find.text('Reject')));
  await tester.pumpAndSettle();
  await tapAlert(tester, 'Reject request');
}

void main() {
  testWidgets('owner journey: log in, confirm a request, see it on Schedule, '
      'log out', (tester) async {
    await pumpApp(tester, signedIn: false);
    await openLogin(tester);
    await _logIn(tester);
    expect(find.text('2 of 5 slots free'), findsOneWidget);
    // Her Pending request is on Requests only, not the schedule.
    expect(find.text('Tan Mei Ling'), findsNothing);

    await goTab(tester, 'Requests');
    await _confirm(tester, 'Tan Mei Ling');
    expect(
      find.text(
        "Accepted Tan Mei Ling's booking. Customer notified on WhatsApp.",
      ),
      findsOneWidget,
    );

    await goTab(tester, 'Schedule');
    expect(inCard('Tan Mei Ling', find.text('Confirmed')), findsOneWidget);
    expect(find.text('2 of 5 slots free'), findsOneWidget);

    await goTab(tester, 'More');
    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();
    await tapAlert(tester, 'Log out');
    expect(find.widgetWithText(FilledButton, 'Log in'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('rejecting a request frees its slot on the schedule (BR-02)', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(find.text('2 of 5 slots free'), findsOneWidget);
    await goTab(tester, 'Requests');
    await _reject(tester, 'Tan Mei Ling');
    expect(
      find.text(
        "Rejected Tan Mei Ling's request. Slot freed. Customer notified on WhatsApp.",
      ),
      findsOneWidget,
    );
    await goTab(tester, 'Schedule');
    expect(find.text('3 of 5 slots free'), findsOneWidget);
    expect(inCard('Tan Mei Ling', find.text('Cancelled')), findsOneWidget);
  });

  testWidgets('confirming every request empties the list and the badge', (
    tester,
  ) async {
    await pumpApp(tester);
    await goTab(tester, 'Requests');
    for (final name in ['Tan Mei Ling', 'Priya Raj', 'Sarah Lim']) {
      await _confirm(tester, name);
    }
    await tester.tap(inCard('Aina Sofea', find.text('Confirm Cancellation')));
    await tester.pumpAndSettle();
    await tapAlert(tester, 'Cancel booking');
    await tester.tap(inCard('Nurul Izzah', find.text('Confirm Reschedule')));
    await tester.pumpAndSettle();
    await tapAlert(tester, 'Reschedule');

    expect(find.text('No new requests'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(Badge), matching: find.text('5')),
      findsNothing,
    );
  });

  testWidgets("confirmed request move to tomorrow's schedule as Confirmed", (
    tester,
  ) async {
    await pumpApp(tester);
    await goTab(tester, 'Requests');
    await _confirm(tester, 'Priya Raj');
    await _confirm(tester, 'Sarah Lim');
    await goTab(tester, 'Schedule');
    await tester.tap(find.byTooltip('Next day'));
    await tester.pumpAndSettle();
    expect(inCard('Priya Raj', find.text('Confirmed')), findsOneWidget);
    expect(inCard('Sarah Lim', find.text('Confirmed')), findsOneWidget);
    expect(find.text('3 of 5 slots free'), findsOneWidget);
  });

  testWidgets(
    'NFR-04: offline, change buttons are disabled and a banner shows',
    (tester) async {
      await pumpApp(
        tester,
        overrides: [onlineProvider.overrideWith(_Offline.new)],
      );
      expect(
        find.text(
          "You're offline. Showing saved data; stock changes sync when you reconnect.",
        ),
        findsOneWidget,
      );
      await goTab(tester, 'Requests');
      final confirm = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Accept').first,
      );
      expect(confirm.onPressed, isNull);
    },
  );

  testWidgets('a failed save shows a message and keeps the request', (
    tester,
  ) async {
    await pumpApp(
      tester,
      overrides: [
        appointmentRepositoryProvider.overrideWithValue(_FailingAppointments()),
      ],
    );
    await goTab(tester, 'Requests');
    await _confirm(tester, 'Tan Mei Ling');
    expect(
      find.text('Something went wrong. Please try again.'),
      findsOneWidget,
    );
    expect(find.text('Tan Mei Ling'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find
                .descendant(
                  of: cardOf('Tan Mei Ling'),
                  matching: find.widgetWithText(FilledButton, 'Accept'),
                )
                .first,
          )
          .onPressed,
      isNotNull,
      reason: 'the owner can try again',
    );
  });

  testWidgets('inventory journey: use stock down to Low, then restock', (
    tester,
  ) async {
    await pumpApp(tester);
    await goTab(tester, 'Inventory');
    const polish = 'Gel polish – Blush Pink';
    expect(inCard(polish, find.text('In stock')), findsOneWidget);
    await setStock(tester, polish, 2);
    expect(inCard(polish, find.text('Low stock')), findsOneWidget);
    await setStock(tester, polish, 3);
    expect(inCard(polish, find.text('In stock')), findsOneWidget);
  });

  testWidgets('a wrong password keeps the owner out of every tab', (
    tester,
  ) async {
    await pumpApp(tester, signedIn: false);
    await openLogin(tester);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Enter your email'),
      mockOwnerEmail,
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Enter your password'),
      'wrong',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
    await tester.pumpAndSettle();
    expect(find.text('Incorrect email or password.'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Tan Mei Ling'), findsNothing);
  });
}
