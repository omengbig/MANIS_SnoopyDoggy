import 'dart:async';

import 'package:flutter_application_1/core/app.dart';
import 'package:flutter_application_1/core/utils/formatters.dart';
import 'package:flutter_application_1/models/appointment.dart';
import 'package:flutter_application_1/models/customer.dart';
import 'package:flutter_application_1/models/inventory_item.dart';
import 'package:flutter_application_1/models/sale.dart';
import 'package:flutter_application_1/models/service.dart';
import 'package:flutter_application_1/providers/data_providers.dart';
import 'package:flutter_application_1/repositories/mock/mock_repositories.dart';
import 'package:flutter_application_1/repositories/repositories.dart';
import 'package:flutter_application_1/services/chatbot_client.dart';
import 'package:flutter_application_1/services/offline.dart';
import 'package:flutter_application_1/widgets/async_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../helpers.dart';

/// One switch for every repository below.
class _Server {
  var down = false;

  /// While set, requests get no answer until it completes.
  Completer<void>? stall;

  Future<T> answer<T>(Future<T> Function() reply) async {
    await stall?.future;
    if (down) throw Exception('GET https://x.supabase.co 500');
    return reply();
  }
}

class _Appointments extends MockAppointmentRepository {
  _Appointments(this.server);
  final _Server server;
  @override
  Future<List<Appointment>> forDay(DateTime mytDay) =>
      server.answer(() => super.forDay(mytDay));
  @override
  Future<List<Appointment>> pending() => server.answer(super.pending);
  @override
  Future<List<Appointment>> forCustomer(String customerId) =>
      server.answer(() => super.forCustomer(customerId));
  @override
  Future<Appointment> byId(String appointmentId) =>
      server.answer(() => super.byId(appointmentId));
}

class _Customers extends MockCustomerRepository {
  _Customers(this.server);
  final _Server server;
  @override
  Future<List<Customer>> all() => server.answer(super.all);
}

class _Services extends MockServiceRepository {
  _Services(this.server) : super(MockAppointmentRepository());
  final _Server server;
  @override
  Future<List<Service>> all() => server.answer(super.all);
}

class _Inventory extends MockInventoryRepository {
  _Inventory(this.server);
  final _Server server;
  @override
  Future<List<InventoryItem>> all() => server.answer(super.all);
}

class _Sales extends MockSalesRepository {
  _Sales(this.server);
  final _Server server;
  @override
  Future<List<Sale>> forMonth(DateTime mytMonth) =>
      server.answer(() => super.forMonth(mytMonth));
}

class _Bot extends MockBotAdminRepository {
  _Bot(this.server);
  final _Server server;
  @override
  Future<List<ChatMessageLog>> fetchLogs({int limit = logPageSize}) =>
      server.answer(() => super.fetchLogs(limit: limit));
  @override
  Future<List<FaqEntry>> fetchFaqs() => server.answer(super.fetchFaqs);
}

Future<_Server> _pump(WidgetTester tester) async {
  final server = _Server();
  await pumpApp(
    tester,
    size: const Size(390, 3000),
    overrides: [
      appointmentRepositoryProvider.overrideWithValue(_Appointments(server)),
      customerRepositoryProvider.overrideWithValue(_Customers(server)),
      serviceRepositoryProvider.overrideWithValue(_Services(server)),
      inventoryRepositoryProvider.overrideWithValue(_Inventory(server)),
      salesRepositoryProvider.overrideWithValue(_Sales(server)),
      botAdminRepositoryProvider.overrideWithValue(_Bot(server)),
    ],
  );
  return server;
}

/// The silent retries take 200 + 400 + 800 ms.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 1500));
  await tester.pumpAndSettle();
}

final _notice = find.text('Couldn’t refresh. This may be out of date.');

void main() {
  testWidgets('a load with no answer: 10 s note, 20 s card, Retry (D08)', (
    tester,
  ) async {
    final server = await _pump(tester);
    server.stall = Completer();
    await tester.tap(find.byTooltip('Next day'));
    await tester.pump();
    expect(find.text('Loading schedule…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 9));
    expect(find.text('Still loading…'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Still loading…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 9));
    expect(find.byType(ErrorCard), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle(); // nothing is loading any more
    expect(find.text('Couldn’t load schedule'), findsOneWidget);
    expect(find.text('Check your connection and try again.'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(find.text('Loading schedule…'), findsOneWidget);
    server.stall!.complete();
    server.stall = null;
    await tester.pumpAndSettle();
    expect(find.byType(ErrorCard), findsNothing);
    expect(find.byType(LoadingCard), findsNothing);
  });

  testWidgets('the 20 s include the silent retries (D08)', (tester) async {
    var retries = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: AsyncView<int>(
          subject: 'schedule',
          value: const AsyncValue.loading(),
          onRetry: () => retries++,
          builder: (_) => const SizedBox(),
        ),
      ),
    );
    await tester.pump(loadLimit);
    expect(find.text('Couldn’t load schedule'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(retries, 1);
    expect(find.text('Loading schedule…'), findsOneWidget);
    await tester.pump(loadLimit);
    expect(find.text('Couldn’t load schedule'), findsOneWidget);
  });

  testWidgets('chatbot: no answer for 20 s shows the error card (D08)', (
    tester,
  ) async {
    final server = await _pump(tester);
    await goTab(tester, 'More');
    server.stall = Completer();
    await tester.tap(find.text('Bot Logs & FAQ'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 10));
    expect(find.text('Still loading…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(find.text('Couldn’t load chat logs'), findsOneWidget);
  });

  testWidgets('every list keeps its data and says it may be old (D10)', (
    tester,
  ) async {
    final server = await _pump(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ManisApp)),
    );

    /// Fails a refresh of the screen in front, then retries it.
    Future<void> check(String screen, String shown) async {
      expect(_notice, findsNothing, reason: '$screen, loaded');
      expect(find.text(shown), findsWidgets, reason: '$screen, loaded');
      server.down = true;
      container
        ..invalidate(servicesProvider)
        ..invalidate(customersProvider)
        ..invalidate(customerHistoryProvider)
        ..invalidate(dayBookingsProvider)
        ..invalidate(weekBookingsProvider)
        ..invalidate(pendingBookingsProvider)
        ..invalidate(bookingProvider)
        ..invalidate(inventoryProvider)
        ..invalidate(monthSalesProvider);
      await _settle(tester);
      expect(_notice, findsOneWidget, reason: screen);
      expect(find.text(shown), findsWidgets, reason: '$screen, kept');
      expect(find.byType(ErrorCard), findsNothing, reason: screen);

      server.down = false;
      await tester.tap(find.text('Retry'));
      await _settle(tester);
      expect(_notice, findsNothing, reason: '$screen, after Retry');
      // The other lists were left failed; load them again too.
      container
        ..invalidate(servicesProvider)
        ..invalidate(customersProvider)
        ..invalidate(pendingBookingsProvider)
        ..invalidate(dayBookingsProvider)
        ..invalidate(weekBookingsProvider)
        ..invalidate(inventoryProvider);
      await _settle(tester);
    }

    await check('Schedule, calendar', 'Aina Sofea');
    await tester.tap(find.bySemanticsLabel('List view'));
    await tester.pumpAndSettle();
    await check('Schedule, list', 'Aina Sofea');
    await tester.tap(find.text('Aina Sofea').first);
    await tester.pumpAndSettle();
    await check('Appointment', 'Aina Sofea');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await goTab(tester, 'Requests');
    await check('Requests', 'Tan Mei Ling');
    await goTab(tester, 'Inventory');
    await check('Inventory', 'Top coat');
    await goTab(tester, 'Customers');
    await check('Customers', 'Aina Sofea');
    await tester.tap(find.text('Aina Sofea'));
    await tester.pumpAndSettle();
    await check('Customer', 'Booking history');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await goTab(tester, 'More');
    await tester.tap(find.textContaining('Services').first);
    await tester.pumpAndSettle();
    await check('Services', 'Services');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sales and reports'));
    await tester.pumpAndSettle();
    await check('Reports', 'TOTAL REVENUE');
  });

  testWidgets('chatbot: a failed refresh keeps the chats (D10)', (
    tester,
  ) async {
    final server = await _pump(tester);
    await goTab(tester, 'More');
    await tester.tap(find.text('Bot Logs & FAQ'));
    await tester.pumpAndSettle();
    server.down = true;
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(_notice, findsOneWidget);
    expect(find.text('AI-generated reply'), findsWidgets);
    expect(find.byType(ErrorCard), findsNothing);

    server.down = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(_notice, findsNothing);
  });

  test(
    'a refresh with no answer serves the saved week, marked (D10)',
    () async {
      mockLatency = Duration.zero;
      final server = _Server();
      final c = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          appointmentRepositoryProvider.overrideWithValue(
            _Appointments(server),
          ),
        ],
      );
      addTearDown(c.dispose);
      final week = weekBookingsProvider(mondayOfWeek(todayMyt()));
      final fresh = await c.read(week.future);
      expect(isSavedCopy(fresh), isFalse);
      server.down = true;
      c.invalidate(week);
      final saved = await c.read(week.future);
      expect(saved, hasLength(fresh.length));
      expect(isSavedCopy(saved), isTrue);
    },
  );

  testWidgets('Add slot: a failed check says so and keeps the form (D16)', (
    tester,
  ) async {
    final server = await _pump(tester);
    await tester.tap(find.text('+ Add slot'));
    await tester.pumpAndSettle();
    server.down = true;
    ProviderScope.containerOf(tester.element(find.byType(ManisApp)))
      ..read(localStoreProvider)
          .write('bookings:day:${todayMyt().toIso8601String()}', 'unreadable')
      ..invalidate(dayBookingsProvider);
    final add = find.widgetWithText(FilledButton, 'Add slot');
    await tester.tap(add);
    await tester.pump();
    final busy = find.widgetWithText(FilledButton, 'Saving…');
    expect(tester.widget<FilledButton>(busy).onPressed, isNull);
    await _settle(tester);
    expect(
      find.text('Couldn’t add the slot. Please try again.'),
      findsOneWidget,
    );

    server.down = false;
    await tester.tap(add);
    await _settle(tester);
    // Loaded this time, so any message left is about the chosen time.
    expect(find.textContaining('Couldn’t add'), findsNothing);
    expect(find.text('Saving…'), findsNothing);
  });

  test('failed actions never show server text (D15)', () {
    String shown(Object e) => formatErrorMessage(e, 'Check your connection.');
    const generic = 'Something went wrong. Please try again.';
    expect(
      shown(
        const PostgrestException(
          message: 'violates foreign key constraint',
          code: '23503',
        ),
      ),
      generic,
    );
    expect(shown(Exception('https://x.supabase.co 500')), generic);
    expect(
      shown(const PostgrestException(message: 'RLS', code: '42501')),
      "That wasn't allowed. Log out and back in, then try again.",
    );
    expect(shown(TimeoutException('https://x')), 'Check your connection.');
    // Written by this app, so worth showing.
    expect(
      shown(StateError('This time overlaps an existing booking.')),
      'This time overlaps an existing booking.',
    );
    expect(shown(ArgumentError('Name is required.')), 'Name is required.');
    expect(shown(const SlotTakenException()), 'That time is no longer free.');
  });
}
