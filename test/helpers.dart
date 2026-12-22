import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_application_1/core/app.dart';
import 'package:flutter_application_1/repositories/mock/mock_repositories.dart';
import 'package:flutter_application_1/repositories/repositories.dart';
import 'package:flutter_application_1/services/offline.dart';
import 'package:flutter_application_1/services/chatbot_client.dart';
import 'package:flutter_application_1/services/cloudinary.dart';
import 'package:flutter_application_1/providers/data_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Pumps the whole app on fresh mock data.
Future<void> pumpApp(
  WidgetTester tester, {
  bool signedIn = true,
  AuthRepository? auth,
  Size size = const Size(390, 1600),
  double textScale = 1,
  EdgeInsets viewPadding = EdgeInsets.zero,
  List<Override> overrides = const [],
  Stream<bool> connectivity = const Stream.empty(),
}) async {
  mockLatency = Duration.zero;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.view.padding = FakeViewPadding(
    top: viewPadding.top,
    bottom: viewPadding.bottom,
  );
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    ProviderScope(
      retry: loadRetry,
      overrides: [
        authRepositoryProvider.overrideWithValue(
          auth ?? MockAuthRepository(signedIn: signedIn),
        ),
        // No connectivity plugin in tests; stay online unless a test says so.
        connectivityProvider.overrideWithValue(connectivity),
        // Picked photo paths in tests are fake.
        readPhotoBytesProvider.overrideWithValue(
          (_) async => Uint8List.fromList([1, 2, 3]),
        ),
        ...overrides,
      ],
      child: const ManisApp(),
    ),
  );
  await tester.pumpAndSettle();
}

/// From the Welcome screen, opens Login.
Future<void> openLogin(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
  await tester.pumpAndSettle();
}

/// Taps a bottom-navigation destination.
Future<void> goTab(WidgetTester tester, String label) async {
  await tester.tap(
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label)),
  );
  await tester.pumpAndSettle();
}

/// Taps an action in the open iOS alert.
Future<void> tapAlert(WidgetTester tester, String label) async {
  await tester.tap(
    find.descendant(
      of: find.byType(CupertinoAlertDialog),
      matching: find.text(label),
    ),
  );
  await tester.pumpAndSettle();
}

/// The card containing [text].
Finder cardOf(String text) =>
    find.ancestor(of: find.text(text), matching: find.byType(Card)).first;

Finder inCard(String cardText, Finder matching) =>
    find.descendant(of: cardOf(cardText), matching: matching);

/// On Inventory: sets [item]'s quantity through its edit form.
Future<void> setStock(WidgetTester tester, String item, int quantity) async {
  await tester.tap(find.byTooltip('More actions for $item'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Edit item'));
  await tester.pumpAndSettle();
  await tester.enterText(
    find.byKey(const ValueKey('inventory_quantity_field')),
    '$quantity',
  );
  await tester.tap(find.text('Save stock update'));
  await tester.pumpAndSettle();
}

/// 120 stored messages; returns only the newest [limit] like the API.
class FakeBotAdmin implements BotAdminRepository {
  final limits = <int>[];
  final _faqs = <FaqEntry>[];
  var _nextFaqId = 1;

  @override
  Future<List<ChatMessageLog>> fetchLogs({int limit = logPageSize}) async {
    limits.add(limit);
    return [
      for (var i = 0; i < limit && i < 120; i++)
        ChatMessageLog(
          messageId: 'm$i',
          customerId: 'cus-1',
          sender: i.isEven ? MessageSender.customer : MessageSender.bot,
          content: 'Message $i',
          createdAt: DateTime.utc(2026, 12, 6).subtract(Duration(minutes: i)),
        ),
    ];
  }

  @override
  Future<List<FaqEntry>> fetchFaqs() async => List.unmodifiable(_faqs);

  @override
  Future<void> setMessageFeedback(String id, ReplyVerdict f) async {}

  @override
  Future<FaqEntry> saveFaq({
    String? id,
    required String question,
    required String answer,
  }) async {
    if (id == null) {
      final entry = FaqEntry(
        id: 'faq-${_nextFaqId++}',
        question: question,
        answer: answer,
        updatedAt: DateTime.utc(2026, 12, 6),
      );
      _faqs.insert(0, entry);
      return entry;
    }
    final idx = _faqs.indexWhere((f) => f.id == id);
    final updated = FaqEntry(
      id: id,
      question: question,
      answer: answer,
      updatedAt: DateTime.utc(2026, 12, 6),
    );
    if (idx >= 0) {
      _faqs[idx] = updated;
    } else {
      _faqs.insert(0, updated);
    }
    return updated;
  }

  @override
  Future<void> deleteFaq(String id) async {
    _faqs.removeWhere((f) => f.id == id);
  }
}

/// Opens the gel polish brand dropdown on the detail screen and picks [brand].
Future<void> pickGelBrand(WidgetTester tester, String brand) async {
  final scroll = find.byType(Scrollable).first;
  for (final target in [find.text('Select Brand'), find.text(brand)]) {
    await tester.scrollUntilVisible(target, 200, scrollable: scroll);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }
}
