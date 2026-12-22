import 'dart:async';
import 'dart:async' as async show AsyncError;
import 'dart:io';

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
          eyebrow: 'SERVICE',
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

  group('confirmAction (data-changing actions ask first)', () {
    testWidgets('returns true when the owner confirms', (tester) async {
      bool? answer;
      await tester.pumpWidget(_app(_confirmButton((r) => answer = r)));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Delete?'), findsOneWidget);
      expect(find.text('This cannot be undone.'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(answer, isTrue);
      expect(find.byType(Dialog), findsNothing);
    });

    testWidgets('returns false on Cancel', (tester) async {
      bool? answer;
      await tester.pumpWidget(_app(_confirmButton((r) => answer = r)));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(answer, isFalse);
    });

    testWidgets('returns false on a tap outside', (tester) async {
      bool? answer;
      await tester.pumpWidget(_app(_confirmButton((r) => answer = r)));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(answer, isFalse);
    });

    testWidgets('only a destructive action is red', (tester) async {
      for (final destructive in [true, false]) {
        await tester.pumpWidget(
          _app(_confirmButton((_) {}, destructive: destructive)),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        final confirm = find.widgetWithText(FilledButton, 'Delete');
        final color = tester
            .widget<FilledButton>(confirm)
            .style
            ?.backgroundColor
            ?.resolve({});
        expect(color, destructive ? ManisColors.light.danger : null);
        await tester.tap(confirm);
        await tester.pumpAndSettle();
      }
    });

    testWidgets('a notice has one button', (tester) async {
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => confirmAction(
                context,
                eyebrow: 'OWNER ACCOUNT',
                title: 'No connection',
                confirmLabel: 'OK',
                cancelLabel: null,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.byType(OutlinedButton), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'OK'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
    });

    testWidgets('a full card fits a small screen at 200% text', (tester) async {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      bool? answer;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async => answer = await confirmAction(
                context,
                eyebrow: 'CONFIRM BOOKING',
                title: 'Reschedule Nurul Izzah’s booking?',
                subject: 'Classic manicure',
                detail: 'Sun, 22 Nov 2026 · 10:30 AM – 1:00 PM',
                requested: 'Mon, 23 Nov 2026 · 6:30 PM – 8:30 PM',
                message: 'This will move the booking.',
                confirmLabel: 'Reschedule',
                cancelLabel: 'Keep request',
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // The buttons stack and can be scrolled to.
      final keep = find.widgetWithText(OutlinedButton, 'Keep request');
      await tester.ensureVisible(keep);
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(keep).dy,
        greaterThan(
          tester.getTopLeft(find.widgetWithText(FilledButton, 'Reschedule')).dy,
        ),
      );
      await tester.tap(keep);
      await tester.pumpAndSettle();
      expect(answer, isFalse);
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
