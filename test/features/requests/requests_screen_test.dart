import 'package:flutter_application_1/core/utils/formatters.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';

Future<void> decide(WidgetTester tester, String customer, String button) async {
  await tester.ensureVisible(inCard(customer, find.text(button)));
  await tester.pumpAndSettle();
  await tester.tap(inCard(customer, find.text(button)));
  await tester.pumpAndSettle();
  await tapAlert(tester, switch (button) {
    'Accept' => 'Accept booking',
    'Confirm Cancellation' => 'Cancel booking',
    'Confirm Reschedule' => 'Reschedule',
    _ => 'Reject request',
  });
}

void main() {
  testWidgets(
    'renders Figma BOOKING INBOX header, type pills, allergy alert, and inline result notices',
    (tester) async {
      await pumpApp(tester);
      await goTab(tester, 'Requests');

      expect(find.text('Appointment requests'), findsOneWidget);
      expect(find.text('BOOKING INBOX'), findsOneWidget);
      expect(find.text('5 new bookings'), findsOneWidget);
      expect(find.text('Review requests.'), findsOneWidget);
      expect(inCard('Tan Mei Ling', find.text('New Booking')), findsOneWidget);
      expect(inCard('Aina Sofea', find.text('Cancellation')), findsOneWidget);
      expect(inCard('Nurul Izzah', find.text('Reschedule')), findsOneWidget);
      expect(
        inCard('Tan Mei Ling', find.text('Allergy alert')),
        findsOneWidget,
      );

      // Accepting shows the green inline Booking confirmed notice (UI-03_D2).
      await decide(tester, 'Tan Mei Ling', 'Accept');
      expect(find.text('Tan Mei Ling’s booking is confirmed'), findsOneWidget);
      expect(find.text('4 new bookings'), findsOneWidget);

      // Rejecting shows the dark Request rejected notice (UI-03_E1).
      await decide(tester, 'Priya Raj', 'Reject');
      expect(find.text('Request rejected'), findsOneWidget);
      expect(find.text('Priya Raj’s request was cancelled.'), findsOneWidget);
      expect(find.text('3 new bookings'), findsOneWidget);
    },
  );

  testWidgets('no deposit, slot-hold or pending wording is shown', (
    tester,
  ) async {
    await pumpApp(tester);
    await goTab(tester, 'Requests');
    for (final word in ['eposit', 'RM15', 'lot held', 'lot not held']) {
      expect(find.textContaining(word), findsNothing, reason: word);
    }
    expect(
      find.textContaining(RegExp('pending', caseSensitive: false)),
      findsNothing,
    );
  });

  testWidgets('accept removes the card; Schedule shows Confirmed', (
    tester,
  ) async {
    await pumpApp(tester);
    await goTab(tester, 'Requests');
    await decide(tester, 'Tan Mei Ling', 'Accept');
    expect(find.text('Tan Mei Ling'), findsNothing);
    expect(
      find.text(
        "Accepted Tan Mei Ling's booking. Customer notified on WhatsApp.",
      ),
      findsOneWidget,
    );

    await goTab(tester, 'Schedule');
    expect(inCard('Tan Mei Ling', find.text('Confirmed')), findsOneWidget);
    expect(find.text('2 of 5 slots free'), findsOneWidget); // still blocked
  });

  testWidgets('reject cancels the request and frees the slot', (tester) async {
    await pumpApp(tester);
    await goTab(tester, 'Requests');
    await decide(tester, 'Tan Mei Ling', 'Reject');
    expect(find.text('Tan Mei Ling'), findsNothing);

    await goTab(tester, 'Schedule');
    expect(inCard('Tan Mei Ling', find.text('Cancelled')), findsOneWidget);
    expect(find.text('3 of 5 slots free'), findsOneWidget);
  });

  testWidgets('cancelling the dialog changes nothing', (tester) async {
    await pumpApp(tester);
    await goTab(tester, 'Requests');
    await tester.tap(inCard('Priya Raj', find.text('Reject')));
    await tester.pumpAndSettle();
    await tapAlert(tester, 'Keep request');
    expect(find.text('Priya Raj'), findsOneWidget);
  });

  testWidgets('a cancellation has one Confirm Cancellation button', (
    tester,
  ) async {
    await pumpApp(tester);
    await goTab(tester, 'Requests');
    expect(
      inCard('Aina Sofea', find.text('Confirm Cancellation')),
      findsOneWidget,
    );
    expect(inCard('Aina Sofea', find.text('Reject')), findsNothing);
    expect(inCard('Aina Sofea', find.text('Keep booking')), findsNothing);
  });

  testWidgets('confirming a cancellation removes it from Requests', (
    tester,
  ) async {
    await pumpApp(tester);
    await goTab(tester, 'Requests');
    await decide(tester, 'Aina Sofea', 'Confirm Cancellation');
    expect(find.text('Aina Sofea'), findsNothing);
    expect(find.text('Cancellation confirmed'), findsOneWidget);
    expect(
      find.text(
        "Cancelled Aina Sofea's booking. Slot freed. Customer notified on WhatsApp.",
      ),
      findsOneWidget,
    );
  });

  testWidgets('a reschedule shows the requested schedule', (tester) async {
    await pumpApp(tester);
    await goTab(tester, 'Requests');
    final today = todayMyt();
    // Seed: apt-9 moves from day+2 10:30 AM to day+4 6:30 PM – 9:00 PM.
    expect(
      inCard('Nurul Izzah', find.text('Requested Schedule:')),
      findsOneWidget,
    );
    expect(
      inCard(
        'Nurul Izzah',
        find.text(formatDate(today.add(const Duration(days: 4)))),
      ),
      findsOneWidget,
    );
    expect(
      inCard('Nurul Izzah', find.text('6:30 PM – 9:00 PM')),
      findsOneWidget,
    );
    expect(
      inCard(
        'Nurul Izzah',
        find.text(
          '${formatDate(today.add(const Duration(days: 2)))} · '
          '10:30 AM – 1:00 PM',
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets('confirming a reschedule moves the booking', (tester) async {
    await pumpApp(tester);
    await goTab(tester, 'Requests');
    await decide(tester, 'Nurul Izzah', 'Confirm Reschedule');
    expect(find.text('Nurul Izzah'), findsNothing);
    expect(find.text('Nurul Izzah’s booking is rescheduled'), findsOneWidget);
    expect(
      find.text(
        "Rescheduled Nurul Izzah's booking. Customer notified on WhatsApp.",
      ),
      findsOneWidget,
    );
  });

  testWidgets('rejecting a reschedule keeps the booking time', (tester) async {
    await pumpApp(tester);
    await goTab(tester, 'Requests');
    await decide(tester, 'Nurul Izzah', 'Reject');
    expect(find.text('Nurul Izzah'), findsNothing);
    expect(find.text('Reschedule rejected'), findsOneWidget);
    expect(
      find.text(
        "Rejected Nurul Izzah's reschedule. Booking unchanged. Customer notified on WhatsApp.",
      ),
      findsOneWidget,
    );
  });

  testWidgets('no requests shows the empty text', (tester) async {
    await pumpApp(tester);
    await goTab(tester, 'Requests');
    for (final name in [
      'Tan Mei Ling',
      'Priya Raj',
      'Sarah Lim',
      'Nurul Izzah',
    ]) {
      await decide(tester, name, 'Reject');
    }
    await decide(tester, 'Aina Sofea', 'Confirm Cancellation');
    expect(find.text('No new requests'), findsOneWidget);
  });
}
