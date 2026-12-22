import 'package:flutter_application_1/services/chatbot_client.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';

/// Two customers, newest first like the API, interleaved. Hana wrote just
/// now and has a reply marked wrong; Bella wrote days ago and has an
/// unreviewed one.
class _TwoCustomers extends FakeBotAdmin {
  @override
  Future<List<ChatMessageLog>> fetchLogs({int limit = logPageSize}) async {
    final now = DateTime.now().toUtc();
    DateTime at(String customer, int minute) => now
        .subtract(Duration(days: customer == 'c-b' ? 3 : 0, hours: 1))
        .add(Duration(minutes: minute));
    ChatMessageLog m(
      String id,
      String customer,
      String name,
      MessageSender sender,
      String content,
      int minute, {
      ReplyVerdict feedback = ReplyVerdict.unreviewed,
    }) => ChatMessageLog(
      messageId: id,
      customerId: customer,
      customerName: name,
      sender: sender,
      content: content,
      createdAt: at(customer, minute),
      feedback: feedback,
    );
    return [
      m('h3', 'c-h', 'Hana Lee', MessageSender.customer, 'Thanks!', 5),
      m('b2', 'c-b', 'Bella Tan', MessageSender.bot, 'We open at 10am.', 4),
      m(
        'h2',
        'c-h',
        'Hana Lee',
        MessageSender.bot,
        'It takes two hours.',
        3,
        feedback: ReplyVerdict.wrong,
      ),
      m('b1', 'c-b', 'Bella Tan', MessageSender.customer, 'When open?', 2),
      m('h1', 'c-h', 'Hana Lee', MessageSender.customer, 'How long?', 1),
    ];
  }
}

void main() {
  testWidgets('UI-09: chat logs group each customer into one bubble thread', (
    tester,
  ) async {
    await pumpApp(
      tester,
      overrides: [
        botAdminRepositoryProvider.overrideWithValue(_TwoCustomers()),
      ],
    );
    await goTab(tester, 'More');
    await tester.tap(find.text('Bot Logs & FAQ'));
    await tester.pumpAndSettle();

    // One card per customer, each holding all of that customer's messages.
    expect(find.text('Customer'), findsNWidgets(2));
    final hana = cardOf('How long?');
    for (final msg in ['How long?', 'It takes two hours.', 'Thanks!']) {
      expect(find.descendant(of: hana, matching: find.text(msg)), findsOne);
    }
    expect(
      find.descendant(of: hana, matching: find.text('When open?')),
      findsNothing,
    );

    // Oldest first; customer bubbles on the left, AI replies on the right.
    final first = tester.getTopLeft(find.text('How long?'));
    final reply = tester.getTopLeft(find.text('It takes two hours.'));
    final last = tester.getTopLeft(find.text('Thanks!'));
    expect(first.dy, lessThan(reply.dy));
    expect(reply.dy, lessThan(last.dy));
    expect(reply.dx, greaterThan(first.dx));

    // Labels say who wrote what, in text not colour alone.
    expect(
      find.descendant(of: hana, matching: find.text('Hana Lee')),
      findsNWidgets(2),
    );
    expect(find.text('AI-generated reply · Flagged'), findsOneWidget);
    expect(find.text('AI-generated reply'), findsOneWidget); // Bella's

    // Only the flagged thread asks for review and offers the FAQ fix.
    expect(
      find.descendant(of: hana, matching: find.text('Needs review')),
      findsOne,
    );
    expect(find.text('Needs review'), findsOneWidget);
    expect(find.text('Flagged: incorrect reply'), findsOneWidget);

    // Flagged filter keeps the whole flagged conversation only.
    await tester.tap(find.text('Flagged'));
    await tester.pumpAndSettle();
    expect(find.text('How long?'), findsOneWidget);
    expect(find.text('Thanks!'), findsOneWidget);
    expect(find.text('When open?'), findsNothing);

    // Active: a message in the last 24 hours.
    await tester.tap(find.text('Active'));
    await tester.pumpAndSettle();
    expect(find.text('How long?'), findsOneWidget);
    expect(find.text('When open?'), findsNothing);

    // Unresolved: an AI reply nobody has reviewed.
    await tester.tap(find.text('Unresolved'));
    await tester.pumpAndSettle();
    expect(find.text('How long?'), findsNothing);
    expect(find.text('When open?'), findsOneWidget);

    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Update FAQ →'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Update FAQ →'));
    await tester.pumpAndSettle();
    expect(find.text('+ Add FAQ'), findsOneWidget);
  });
}
