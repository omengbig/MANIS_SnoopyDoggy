import 'package:flutter_application_1/core/utils/formatters.dart';
import 'package:flutter_application_1/screens/requests/requests_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';

void main() {
  group('UI-03 Appointment requests (FR-10)', () {
    testWidgets('lists the new booking requests', (tester) async {
      await pumpApp(tester);
      await goTab(tester, 'Requests');
      expect(find.text('Tan Mei Ling'), findsOneWidget);
      expect(find.text('Priya Raj'), findsOneWidget);
      expect(find.text('Sarah Lim'), findsOneWidget);
    });

    testWidgets('only requests appear, not Confirmed bookings', (tester) async {
      await pumpApp(tester);
      await goTab(tester, 'Requests');
      // cus-1 Aina Sofea has a confirmed booking today and a cancellation
      // request later: only the request card is listed.
      expect(
        find.descendant(
          of: find.byType(RequestsScreen),
          matching: find.text('Aina Sofea'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('each request shows its service', (tester) async {
      await pumpApp(tester);
      await goTab(tester, 'Requests');
      expect(
        inCard('Tan Mei Ling', find.text('Custom Nail Art')),
        findsOneWidget,
      );
      expect(
        inCard('Priya Raj', find.text('Polygel Extensions')),
        findsOneWidget,
      );
      expect(inCard('Sarah Lim', find.text('Gel Manicure')), findsOneWidget);
    });

    testWidgets('each request shows its date and time in Malaysia time', (
      tester,
    ) async {
      await pumpApp(tester);
      await goTab(tester, 'Requests');
      expect(
        inCard(
          'Tan Mei Ling',
          find.text('${formatDate(todayMyt())} · 1:00 PM – 3:30 PM'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('each new booking has Accept and Reject buttons', (
      tester,
    ) async {
      await pumpApp(tester);
      await goTab(tester, 'Requests');
      expect(find.text('Accept'), findsNWidgets(3));
      // 3 new bookings + 1 reschedule.
      expect(find.text('Reject'), findsNWidgets(4));
      expect(find.text('Confirm Cancellation'), findsOneWidget);
      expect(find.text('Confirm Reschedule'), findsOneWidget);
    });

    testWidgets('Accept asks first and names the customer', (tester) async {
      await pumpApp(tester);
      await goTab(tester, 'Requests');
      await tester.tap(inCard('Tan Mei Ling', find.text('Accept')));
      await tester.pumpAndSettle();
      expect(find.text('Accept Tan Mei Ling’s booking?'), findsOneWidget);
    });

    testWidgets('Reject asks first and says the slot will be freed', (
      tester,
    ) async {
      await pumpApp(tester);
      await goTab(tester, 'Requests');
      await tester.tap(inCard('Priya Raj', find.text('Reject')));
      await tester.pumpAndSettle();
      expect(find.text('Reject Priya Raj’s booking request?'), findsOneWidget);
      expect(find.textContaining('free the slot'), findsOneWidget);
    });

    testWidgets('rejecting one request removes only that card', (tester) async {
      await pumpApp(tester);
      await goTab(tester, 'Requests');
      await tester.tap(inCard('Tan Mei Ling', find.text('Reject')));
      await tester.pumpAndSettle();
      await tapAlert(tester, 'Reject request');
      expect(find.text('Tan Mei Ling'), findsNothing);
      expect(find.text('Priya Raj'), findsOneWidget);
    });

    testWidgets('large text stacks the buttons', (tester) async {
      await pumpApp(tester, textScale: 2);
      await goTab(tester, 'Requests');
      final accept = tester.getTopLeft(
        inCard('Tan Mei Ling', find.text('Accept')),
      );
      final reject = tester.getTopLeft(
        inCard('Tan Mei Ling', find.text('Reject')),
      );
      expect(reject.dy, greaterThan(accept.dy));
    });
  });
}
