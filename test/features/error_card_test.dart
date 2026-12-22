import 'dart:async';

import 'package:flutter_application_1/models/appointment.dart';
import 'package:flutter_application_1/models/customer.dart';
import 'package:flutter_application_1/models/sale.dart';
import 'package:flutter_application_1/models/service.dart';
import 'package:flutter_application_1/providers/data_providers.dart';
import 'package:flutter_application_1/repositories/mock/mock_repositories.dart';
import 'package:flutter_application_1/screens/schedule/slot_management.dart';
import 'package:flutter_application_1/services/chatbot_client.dart';
import 'package:flutter_application_1/widgets/async_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers.dart';

class _FlakyAppointments extends MockAppointmentRepository {
  var down = true;

  @override
  Future<List<Appointment>> forDay(DateTime mytDay) => down
      ? Future.error(TimeoutException('https://x.supabase.co'))
      : super.forDay(mytDay);

  @override
  Future<List<Appointment>> forCustomer(String customerId) => down
      ? Future.error(TimeoutException('https://x.supabase.co'))
      : super.forCustomer(customerId);
}

class _FlakySales extends MockSalesRepository {
  var down = true;

  @override
  Future<List<Sale>> forCustomer(String customerId) => down
      ? Future.error(TimeoutException('https://x.supabase.co'))
      : super.forCustomer(customerId);
}

class _FlakyCustomers extends MockCustomerRepository {
  var down = true;

  @override
  Future<List<Customer>> all() => down
      ? Future.error(TimeoutException('https://x.supabase.co'))
      : super.all();
}

class _NoServices extends MockServiceRepository {
  _NoServices() : super(MockAppointmentRepository());

  @override
  Future<List<Service>> all() =>
      Future.error(TimeoutException('https://x.supabase.co'));
}

/// Like Supabase: the session is gone before the server fails to answer.
class _OfflineSignOut extends MockAuthRepository {
  _OfflineSignOut() : super(signedIn: true);

  final server = Completer<void>();

  @override
  Future<void> signOut() async {
    await super.signOut();
    await server.future;
  }
}

class _FlakyBot extends MockBotAdminRepository {
  var down = true, faqsDown = false;

  @override
  Future<List<FaqEntry>> fetchFaqs() => faqsDown
      ? Future.error(Exception('Failed to load FAQs (500)'))
      : super.fetchFaqs();

  @override
  Future<List<ChatMessageLog>> fetchLogs({int limit = logPageSize}) => down
      ? Future.error(Exception('Failed to load logs (500)'))
      : super.fetchLogs(limit: limit);
}

/// The silent retries take 200 + 400 + 800 ms.
Future<void> _waitForCard(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 1500));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('schedule: card within 2 s, Retry shows loading, then loads', (
    tester,
  ) async {
    final repo = _FlakyAppointments();
    await pumpApp(
      tester,
      overrides: [appointmentRepositoryProvider.overrideWithValue(repo)],
    );
    await _waitForCard(tester);
    expect(find.text('Couldn’t load schedule'), findsOneWidget);
    expect(find.text('Check your connection and try again.'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(find.byType(ErrorCard), findsNothing);
    expect(find.text('Loading schedule…'), findsOneWidget);
    await _waitForCard(tester);
    expect(find.byType(ErrorCard), findsOneWidget);

    repo.down = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(ErrorCard), findsNothing);
    expect(find.text('Aina Sofea'), findsWidgets);
  });

  testWidgets('customer: failed booking history has its own Retry', (
    tester,
  ) async {
    final repo = _FlakyAppointments();
    await pumpApp(
      tester,
      overrides: [appointmentRepositoryProvider.overrideWithValue(repo)],
    );
    await goTab(tester, 'Customers');
    await tester.tap(find.text('Aina Sofea'));
    await tester.pumpAndSettle();
    await _waitForCard(tester);
    final title = find.text('Couldn’t load booking history');
    await tester.ensureVisible(title);
    expect(title, findsOneWidget);

    repo.down = false;
    // The demo sales read appointments too, so the gallery has its own card.
    final retry = find.descendant(
      of: find.ancestor(of: title, matching: find.byType(ErrorCard)),
      matching: find.text('Retry'),
    );
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(title, findsNothing);
  });

  testWidgets('chatbot: no server text on screen, Retry loads', (tester) async {
    final bot = _FlakyBot();
    await pumpApp(
      tester,
      overrides: [botAdminRepositoryProvider.overrideWithValue(bot)],
    );
    await goTab(tester, 'More');
    await tester.tap(find.text('Bot Logs & FAQ'));
    await tester.pumpAndSettle();
    expect(find.text('Couldn’t load chat logs'), findsOneWidget);
    expect(find.textContaining('500'), findsNothing);

    bot.down = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(ErrorCard), findsNothing);
  });

  testWidgets('chatbot: failed FAQs leave the chat logs readable (D15)', (
    tester,
  ) async {
    final bot = _FlakyBot()
      ..down = false
      ..faqsDown = true;
    await pumpApp(
      tester,
      overrides: [botAdminRepositoryProvider.overrideWithValue(bot)],
    );
    await goTab(tester, 'More');
    await tester.tap(find.text('Bot Logs & FAQ'));
    await tester.pumpAndSettle();
    expect(find.byType(ErrorCard), findsNothing);
    expect(find.text('AI-generated reply'), findsWidgets);

    await tester.tap(find.text('FAQ Entries'));
    await tester.pumpAndSettle();
    expect(find.text('Couldn’t load FAQs'), findsOneWidget);
    expect(find.text('No FAQ entries yet'), findsNothing);

    bot.faqsDown = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(ErrorCard), findsNothing);
    expect(find.text('Knowledge base'), findsOneWidget); // same tab
  });

  testWidgets('customer: failed photos are not an empty gallery (D19)', (
    tester,
  ) async {
    final sales = _FlakySales();
    await pumpApp(
      tester,
      overrides: [salesRepositoryProvider.overrideWithValue(sales)],
    );
    await goTab(tester, 'Customers');
    await tester.tap(find.text('Aina Sofea'));
    await tester.pumpAndSettle();
    await _waitForCard(tester);
    expect(find.text('Couldn’t load nail-art gallery'), findsOneWidget);
    expect(find.textContaining('No nail-art photos yet'), findsNothing);

    sales.down = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(ErrorCard), findsNothing);
    expect(find.text('Nail-art gallery'), findsOneWidget);
  });

  testWidgets('manual booking: failed customers have a Retry', (tester) async {
    final customers = _FlakyCustomers();
    await pumpApp(
      tester,
      size: const Size(390, 3000),
      overrides: [customerRepositoryProvider.overrideWithValue(customers)],
    );
    await goTab(tester, 'Requests');
    await tester.tap(find.text('+ Create manual booking'));
    await tester.pumpAndSettle();
    await _waitForCard(tester);
    expect(find.text('Couldn’t load customers'), findsOneWidget);
    // A new customer can still be typed in.
    final name = find.widgetWithText(TextFormField, 'e.g. Aina Sofea');
    await tester.enterText(name, 'Walk-in');

    customers.down = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(ErrorCard), findsNothing);
    expect(find.text('Existing customer (optional)'), findsOneWidget);
    expect(find.text('Walk-in'), findsOneWidget);
  });

  testWidgets('manual booking: failed services have a Retry (D14)', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        retry: loadRetry,
        overrides: [serviceRepositoryProvider.overrideWithValue(_NoServices())],
        child: MaterialApp(
          home: ManualBookingScreen(initialDay: DateTime.utc(2026, 12, 22)),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await _waitForCard(tester);
    expect(find.text('Couldn’t load services'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('log out offline: leaves at once and says why (D16, D17)', (
    tester,
  ) async {
    final auth = _OfflineSignOut();
    await pumpApp(tester, auth: auth);
    await goTab(tester, 'More');
    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();
    await tapAlert(tester, 'Log out');
    // Still waiting for the server, but no longer looks signed in.
    expect(find.text('Welcome'), findsOneWidget);

    auth.server.completeError(TimeoutException('https://x.supabase.co'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome'), findsOneWidget);
    expect(
      find.textContaining("You're logged out on this device"),
      findsOneWidget,
    );
  });
}
