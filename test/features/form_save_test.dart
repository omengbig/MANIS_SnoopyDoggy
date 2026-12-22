import 'dart:async';

import 'package:flutter_application_1/models/customer.dart';
import 'package:flutter_application_1/models/inventory_item.dart';
import 'package:flutter_application_1/providers/data_providers.dart';
import 'package:flutter_application_1/repositories/mock/mock_repositories.dart';
import 'package:flutter_application_1/services/chatbot_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers.dart';

/// Fails the first save, then holds the next one until [gate] completes.
mixin _Flaky {
  final gate = Completer<void>();
  var attempts = 0;

  Future<void> attempt() async {
    if (++attempts == 1) throw TimeoutException('https://x.supabase.co');
    await gate.future;
  }
}

class _Customers extends MockCustomerRepository with _Flaky {
  @override
  Future<Customer> save(Customer customer) async {
    await attempt();
    return super.save(customer);
  }
}

class _Inventory extends MockInventoryRepository with _Flaky {
  /// Reading the list again after the save fails.
  var listDown = false;

  @override
  Future<List<InventoryItem>> all() =>
      listDown ? Future.error(TimeoutException('down')) : super.all();

  @override
  Future<InventoryItem> save(InventoryItem item) async {
    await attempt();
    return super.save(item);
  }
}

class _Faqs extends FakeBotAdmin with _Flaky {
  @override
  Future<FaqEntry> saveFaq({
    String? id,
    required String question,
    required String answer,
  }) async {
    await attempt();
    return super.saveFaq(id: id, question: question, answer: answer);
  }
}

/// D13: a failed save leaves the form open with what was typed; the next one
/// runs once and only then closes the form.
Future<void> _failThenSave(
  WidgetTester tester, {
  required _Flaky repo,
  required String field,
  required String typed,
  required String save,
  required String error,
}) async {
  final input = find.byKey(ValueKey(field));
  await tester.enterText(input, typed);
  await tester.tap(find.text(save));
  await tester.pumpAndSettle();
  expect(find.text(error), findsOneWidget);
  expect(input, findsOneWidget);
  expect(find.widgetWithText(TextFormField, typed), findsOneWidget);

  await tester.tap(find.text(save));
  await tester.pump();
  final busy = find.widgetWithText(FilledButton, 'Saving…');
  expect(tester.widget<FilledButton>(busy).onPressed, isNull);
  repo.gate.complete();
  await tester.pumpAndSettle();
  expect(repo.attempts, 2);
  expect(input, findsNothing);
}

const _offline = "Couldn't save. Check your connection and try again.";

void main() {
  testWidgets('customer page: edit form survives a failed save', (
    tester,
  ) async {
    final repo = _Customers();
    await pumpApp(
      tester,
      overrides: [customerRepositoryProvider.overrideWithValue(repo)],
    );
    await goTab(tester, 'Customers');
    await tester.tap(find.text('Sarah Lim'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit profile and notes'));
    await tester.pumpAndSettle();
    await _failThenSave(
      tester,
      repo: repo,
      field: 'customer_allergy_field',
      typed: 'Latex',
      save: 'Save changes',
      error: _offline,
    );
    expect(find.textContaining('Latex'), findsWidgets);
  });

  testWidgets('customer list: edit form survives a failed save', (
    tester,
  ) async {
    final repo = _Customers();
    await pumpApp(
      tester,
      overrides: [customerRepositoryProvider.overrideWithValue(repo)],
    );
    await goTab(tester, 'Customers');
    await tester.tap(find.byTooltip('Profile actions for Sarah Lim'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Edit').last);
    await tester.pumpAndSettle();
    await _failThenSave(
      tester,
      repo: repo,
      field: 'customer_name_field',
      typed: 'Sarah Lim Wei',
      save: 'Save changes',
      error: _offline,
    );
    expect(find.text('Sarah Lim Wei updated'), findsOneWidget);
  });

  testWidgets('inventory: add form survives a failed save, no duplicate', (
    tester,
  ) async {
    final repo = _Inventory();
    await pumpApp(
      tester,
      size: const Size(390, 3000),
      overrides: [inventoryRepositoryProvider.overrideWithValue(repo)],
    );
    await goTab(tester, 'Inventory');
    await tester.tap(find.text('+ Add item'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('inventory_unit_field')),
      'bottle',
    );
    await _failThenSave(
      tester,
      repo: repo,
      field: 'inventory_name_field',
      typed: 'Primer',
      save: 'Save item',
      error: _offline,
    );
    expect(find.text('Primer updated'), findsOneWidget);
    expect(find.text('Primer'), findsOneWidget);
  });

  testWidgets('inventory: saved, but the list cannot be read again', (
    tester,
  ) async {
    final repo = _Inventory()
      ..attempts = 1
      ..gate.complete();
    await pumpApp(
      tester,
      size: const Size(390, 3000),
      overrides: [inventoryRepositoryProvider.overrideWithValue(repo)],
    );
    await goTab(tester, 'Inventory');
    await tester.tap(find.text('+ Add item'));
    await tester.pumpAndSettle();
    for (final MapEntry(:key, :value) in {
      'name': 'Primer',
      'unit': 'bottle',
    }.entries) {
      await tester.enterText(
        find.byKey(ValueKey('inventory_${key}_field')),
        value,
      );
    }
    repo.listDown = true;
    await tester.tap(find.text('Save item'));
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pumpAndSettle();
    // Saying it failed would make the owner add it twice.
    expect(find.text('Save item'), findsNothing);
    expect(find.text(_offline), findsNothing);
    expect(find.text('Primer updated'), findsOneWidget);
  });

  testWidgets('FAQ: editor survives a failed save', (tester) async {
    final repo = _Faqs();
    await pumpApp(
      tester,
      size: const Size(390, 3000),
      overrides: [botAdminRepositoryProvider.overrideWithValue(repo)],
    );
    await goTab(tester, 'More');
    await tester.tap(find.text('Bot Logs & FAQ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('FAQ Entries'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+ Add FAQ'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('faq_question_field')),
      'Do you take walk-ins?',
    );
    await _failThenSave(
      tester,
      repo: repo,
      field: 'faq_answer_field',
      typed: 'Yes, before 6 PM.',
      save: 'Save FAQ',
      error: 'Failed to save FAQ entry.',
    );
    expect(find.text('Do you take walk-ins?'), findsOneWidget);
  });
}
