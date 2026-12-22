import 'dart:async';
import 'dart:async' as async show AsyncError;
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_application_1/widgets/async_view.dart';
import 'package:flutter_application_1/widgets/confirm_dialog.dart';
import 'package:flutter_application_1/widgets/readable.dart';
import 'package:flutter_application_1/core/theme/manis_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// How .wait reports each failed future.
final _wrapped = async.AsyncError(
  const SocketException('refused'),
  StackTrace.empty,
);

Widget _app(Widget home) => MaterialApp(
  theme: manisTheme(Brightness.light),
  home: Scaffold(body: home),
);

Widget _confirmButton(
  void Function(bool) onResult, {
  bool destructive = false,
}) => Builder(
  builder: (context) => TextButton(
    onPressed: () async {
      onResult(
        await confirmAction(
          context,
          title: 'Delete?',
          message: 'This cannot be undone.',
          confirmLabel: 'Delete',
          destructive: destructive,
        ),
      );
    },
    child: const Text('Open'),
  ),
);

void main() {
  group('AsyncView: loading, error and data states (SRS 3.1.1)', () {
    testWidgets('shows the data when it is ready', (tester) async {
      await tester.pumpWidget(
        _app(
          AsyncView<String>(
            subject: 'schedule',
            value: const AsyncValue.data('hello'),
            onRetry: () {},
            builder: (s) => Text(s),
          ),
        ),
      );
      expect(find.text('hello'), findsOneWidget);
      expect(find.byType(LoadingCard), findsNothing);
    });

    testWidgets('loading card names what is loading and moves', (tester) async {
      await tester.pumpWidget(
        _app(
          AsyncView<String>(
            subject: 'schedule',
            value: const AsyncValue.loading(),
            onRetry: () {},
            builder: (s) => Text(s),
          ),
        ),
      );
      expect(find.text('Loading schedule…'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, isNull); // indeterminate
    });
    for (final (name, error, message) in <(String, Object, String)>[
      (
        'no connection',
        TimeoutException('https://x.supabase.co timed out'),
        'Check your connection and try again.',
      ),
      (
        'no connection on one of two requests',
        ParallelWaitError((1, null), (null, _wrapped)),
        'Check your connection and try again.',
      ),
      (
        'no connection on one day of a week',
        ParallelWaitError([null], [_wrapped]),
        'Check your connection and try again.',
      ),
      (
        'server error',
        Exception('boom'),
        'Something went wrong. Please try again.',
      ),
    ]) {
      testWidgets('error card, $name: plain message, full-width Retry', (
        tester,
      ) async {
        await tester.pumpWidget(
          _app(
            AsyncView<String>(
              subject: 'schedule',
              value: AsyncValue.error(error, StackTrace.empty),
              onRetry: () {},
              builder: (s) => Text(s),
            ),
          ),
        );
        expect(find.text('Couldn’t load schedule'), findsOneWidget);
        expect(find.text(message), findsOneWidget);
        expect(find.textContaining('$error'), findsNothing);
        final card = tester.getSize(find.byType(Card)).width;
        final retry = find.widgetWithText(FilledButton, 'Retry');
        expect(tester.getSize(retry).width, card - 2 * 14);
      });
    }

    testWidgets('cards fit as a body and in a list at 200% text', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final cards = [
        LoadingCard('booking history', onRetry: () {}),
        const EmptyState('No new requests', hint: 'Pull down to check.'),
        ErrorCard(
          subject: 'booking history',
          error: Exception('boom'),
          onRetry: () {},
        ),
      ];
      for (final body in [
        ...cards,
        for (final card in cards) ListView(children: [card]),
      ]) {
        await tester.pumpWidget(
          _app(
            MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: body,
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.byType(Card), findsOneWidget);
      }
    });

    testWidgets('Retry calls onRetry once per tap', (tester) async {
      var retries = 0;
      await tester.pumpWidget(
        _app(
          AsyncView<String>(
            subject: 'schedule',
            value: AsyncValue.error(Exception('boom'), StackTrace.empty),
            onRetry: () => retries++,
            builder: (s) => Text(s),
          ),
        ),
      );
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(retries, 1);
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(retries, 2);
    });
  });

  group('EmptyState', () {
    testWidgets('shows the message', (tester) async {
      await tester.pumpWidget(_app(const EmptyState('No appointments')));
      expect(find.text('No appointments'), findsOneWidget);
    });

    testWidgets('shows the hint only when given', (tester) async {
      await tester.pumpWidget(_app(const EmptyState('No pending requests')));
      expect(find.text('Pull down to check for new requests.'), findsNothing);

      await tester.pumpWidget(
        _app(
          const EmptyState(
            'No pending requests',
            hint: 'Pull down to check for new requests.',
          ),
        ),
      );
      expect(find.text('Pull down to check for new requests.'), findsOneWidget);
    });
  });

  group('confrimAction (data-changing actions ask first)', () {
    testWidgets('returns true when the owner confirms', (tester) async {
      bool? answer;
      await tester.pumpWidget(_app(_confirmButton((r) => answer = r)));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Delete?'), findsOneWidget);
      expect(find.text('This cannot be undone.'), findsOneWidget);
      await tester.tap(find.widgetWithText(CupertinoDialogAction, 'Delete'));
      await tester.pumpAndSettle();
      expect(answer, isTrue);
      expect(find.byType(CupertinoAlertDialog), findsNothing);
    });

    testWidgets('returns false on Cancel', (tester) async {
      bool? answer;
      await tester.pumpWidget(_app(_confirmButton((r) => answer = r)));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CupertinoDialogAction, 'Cancel'));
      await tester.pumpAndSettle();
      expect(answer, isFalse);
    });

    testWidgets('a normal action makes the confirm button the default', (
      tester,
    ) async {
      await tester.pumpWidget(_app(_confirmButton((_) {})));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final confirm = tester.widget<CupertinoDialogAction>(
        find.widgetWithText(CupertinoDialogAction, 'Delete'),
      );
      expect(confirm.isDefaultAction, isTrue);
      expect(confirm.isDestructiveAction, isFalse);
    });

    testWidgets('a destructive action is red and Cancel is the default', (
      tester,
    ) async {
      await tester.pumpWidget(_app(_confirmButton((_) {}, destructive: true)));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final confirm = tester.widget<CupertinoDialogAction>(
        find.widgetWithText(CupertinoDialogAction, 'Delete'),
      );
      final cancel = tester.widget<CupertinoDialogAction>(
        find.widgetWithText(CupertinoDialogAction, 'Cancel'),
      );
      expect(confirm.isDestructiveAction, isTrue);
      expect(cancel.isDefaultAction, isTrue);
    });
  });

  group('showSnack', () {
    testWidgets('shows the message', (tester) async {
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showSnack(ScaffoldMessenger.of(context), 'Saved Top coat.'),
              child: const Text('Save'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Saved Top coat.'), findsOneWidget);
    });

    testWidgets('a new message replaces the old one', (tester) async {
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => Column(
              children: [
                TextButton(
                  onPressed: () =>
                      showSnack(ScaffoldMessenger.of(context), 'First'),
                  child: const Text('one'),
                ),
                TextButton(
                  onPressed: () =>
                      showSnack(ScaffoldMessenger.of(context), 'Second'),
                  child: const Text('two'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.text('one'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('two'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Second'), findsOneWidget);
      expect(find.text('First'), findsNothing);
    });
  });

  group('Readable (iPad column)', () {
    Future<EdgeInsets> insetsAt(WidgetTester tester, double width) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late EdgeInsets seen;
      await tester.pumpWidget(
        MaterialApp(
          home: Readable(
            builder: (_, insets) {
              seen = insets;
              return const SizedBox();
            },
          ),
        ),
      );
      return seen;
    }

    testWidgets('a phone keeps the 16 dp gutter', (tester) async {
      expect((await insetsAt(tester, 390)).left, 16);
    });

    testWidgets('an iPad centres a 720 dp column', (tester) async {
      expect((await insetsAt(tester, 1000)).left, (1000 - readableWidth) / 2);
    });
  });
}
