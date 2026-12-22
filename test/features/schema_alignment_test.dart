import 'package:flutter/services.dart';
import 'package:flutter_application_1/models/appointment.dart';
import 'package:flutter_application_1/models/chat.dart';
import 'package:flutter_application_1/models/customer_message.dart';
import 'package:flutter_application_1/models/enums.dart';
import 'package:flutter_application_1/models/sale.dart';
import 'package:flutter_application_1/models/service.dart';
import 'package:flutter_application_1/providers/data_providers.dart';
import 'package:flutter_application_1/repositories/mock/mock_repositories.dart';
import 'package:flutter_application_1/repositories/repositories.dart';
import 'package:flutter_application_1/services/cloudinary.dart';
import 'package:flutter_application_1/services/customer_notice.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers.dart';
import 'appointments/appointment_detail_screen_test.dart'
    show choosePayment, tapText;

const _pickerChannel = MethodChannel('plugins.flutter.io/image_picker');

void _fakePicker(WidgetTester tester) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    _pickerChannel,
    (call) async => call.method == 'pickImage' ? 'nail_result.jpg' : null,
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      _pickerChannel,
      null,
    ),
  );
}

class _FailingUploader implements PhotoUploader {
  @override
  bool get isConfigured => true;

  @override
  Future<UploadedPhoto> upload(Uint8List bytes, {required String fileName}) =>
      throw const PhotoUploadException();
}

class _NotConfiguredUploader extends _FailingUploader {
  @override
  bool get isConfigured => false;
}

class _FailingDesigns extends MockDesignRepository {
  @override
  Future<Map<String, Design>> designsForSales(Iterable<String> saleIds) =>
      throw Exception('designs.sale_id missing');
}

/// Answers each status check with the next of [answers], then the last.
class _ScriptedMessages implements CustomerMessageRepository {
  _ScriptedMessages(this.answers, {this.failRequest = false});

  final List<MessageStatus> answers;
  final bool failRequest;
  final requests = <CustomerMessageEvent>[];
  var _checks = 0;

  @override
  Future<String> request(
    String appointmentId,
    CustomerMessageEvent event,
  ) async {
    if (failRequest) throw Exception('offline');
    requests.add(event);
    return 'msg-${requests.length}';
  }

  @override
  Future<MessageStatus> status(String requestId) async =>
      answers[(_checks++).clamp(0, answers.length - 1)];
}

/// After pumpApp: opens Aina Sofea's confirmed booking from the Schedule.
Future<void> _openAina(WidgetTester tester) async {
  final card = cardOf('Aina Sofea');
  await tester.ensureVisible(card);
  await tester.tap(card);
  await tester.pumpAndSettle();
}

Future<void> _fillProducts(WidgetTester tester) async {
  await pickGelBrand(tester, 'Sephora');
  await tester.enterText(
    find.byKey(const ValueKey('pos_colour_code_field')),
    '#FFFFFF',
  );
  await tester.enterText(
    find.byKey(const ValueKey('pos_add_on_field')),
    'Glitter',
  );
}

void main() {
  group('FR-11: the nail photo is saved in designs, linked to the sale', () {
    testWidgets('a photo creates one private design with the sale id', (
      tester,
    ) async {
      _fakePicker(tester);
      final designs = MockDesignRepository();
      final uploader = MockPhotoUploader();
      await pumpApp(
        tester,
        overrides: [
          designRepositoryProvider.overrideWithValue(designs),
          photoUploaderProvider.overrideWithValue(uploader),
        ],
      );
      await _openAina(tester);
      await _fillProducts(tester);
      await choosePayment(tester, 'Cash');
      await tapText(tester, '+ Add photo');
      await tapText(tester, 'Mark completed & record sale');

      expect(find.text('Sale Recorded'), findsOneWidget);
      expect(uploader.uploads, ['apt-1.jpg']);
      expect(designs.items, hasLength(1));
      final design = designs.items.single;
      expect(design.saleId, startsWith('sale-'));
      expect(design.serviceId, 'svc-1');
      expect(design.gelPolishUsed, 'Sephora');
      expect(design.colourCode, '#FFFFFF');
      expect(design.addOn, 'Glitter');
      expect(design.imageUrl, 'https://example.com/mock/1.jpg');
      expect(design.cloudinaryPublicId, 'mock/1');
      expect(design.isPublic, isFalse);
    });

    testWidgets('without a photo nothing is uploaded or saved as a design', (
      tester,
    ) async {
      final designs = MockDesignRepository();
      final uploader = MockPhotoUploader();
      await pumpApp(
        tester,
        overrides: [
          designRepositoryProvider.overrideWithValue(designs),
          photoUploaderProvider.overrideWithValue(uploader),
        ],
      );
      await _openAina(tester);
      await choosePayment(tester, 'Cash');
      await tapText(tester, 'Mark completed & record sale');

      expect(find.text('Sale Recorded'), findsOneWidget);
      expect(uploader.uploads, isEmpty);
      expect(designs.items, isEmpty);
    });

    testWidgets('a photo needs the gel polish and colour used', (tester) async {
      _fakePicker(tester);
      final designs = MockDesignRepository();
      await pumpApp(
        tester,
        overrides: [designRepositoryProvider.overrideWithValue(designs)],
      );
      await _openAina(tester);
      await choosePayment(tester, 'Cash');
      await tapText(tester, '+ Add photo');
      await tapText(tester, 'Mark completed & record sale');

      expect(find.text('Sale Recorded'), findsNothing);
      expect(
        find.text('Needed to save the photo. Or remove the photo.'),
        findsNWidgets(2),
      );
      expect(designs.items, isEmpty);
    });

    testWidgets('a failed upload leaves the booking unchanged', (tester) async {
      _fakePicker(tester);
      final appointments = MockAppointmentRepository();
      await pumpApp(
        tester,
        overrides: [
          appointmentRepositoryProvider.overrideWithValue(appointments),
          photoUploaderProvider.overrideWithValue(_FailingUploader()),
        ],
      );
      await _openAina(tester);
      await _fillProducts(tester);
      await choosePayment(tester, 'Cash');
      await tapText(tester, '+ Add photo');
      await tapText(tester, 'Mark completed & record sale');

      expect(find.text('Sale Recorded'), findsNothing);
      expect(find.textContaining("Couldn't upload the photo."), findsOneWidget);
      expect(
        (await appointments.byId('apt-1')).status,
        AppointmentStatus.confirmed,
      );
    });

    testWidgets('without Cloudinary keys the photo button explains why', (
      tester,
    ) async {
      _fakePicker(tester);
      await pumpApp(
        tester,
        overrides: [
          photoUploaderProvider.overrideWithValue(_NotConfiguredUploader()),
        ],
      );
      await _openAina(tester);
      await tapText(tester, '+ Add photo');
      expect(find.textContaining("Photo upload isn't set up"), findsOneWidget);
      expect(find.text('0 / 1 photo'), findsOneWidget);
    });

    Sale sale() => Sale(
      saleId: 'sale-a',
      appointmentId: 'apt-6', // cus-2's completed visit
      serviceId: 'svc-2',
      amountRm: 50,
      paymentMethod: PaymentMethod.cash,
      paidAt: DateTime.utc(2026, 11, 1),
    );

    test('the customer profile gets each sale photo from designs', () async {
      final c = ProviderContainer(
        overrides: [
          salesRepositoryProvider.overrideWithValue(
            MockSalesRepository([sale()], MockAppointmentRepository()),
          ),
          designRepositoryProvider.overrideWithValue(
            MockDesignRepository([
              const Design(
                designId: 'd1',
                serviceId: 'svc-2',
                gelPolishUsed: 'OPI',
                colourCode: 'N12',
                imageUrl: 'https://res.cloudinary.com/x/1.jpg',
                cloudinaryPublicId: 'x/1',
                isPublic: false,
                saleId: 'sale-a',
              ),
            ]),
          ),
        ],
      );
      addTearDown(c.dispose);
      final sales = await c.read(customerSalesProvider('cus-2').future);
      expect(sales.single.imageUrl, 'https://res.cloudinary.com/x/1.jpg');
      expect(sales.single.gelPolishUsed, 'OPI');
      // Survives the offline copy.
      expect(Sale.fromJson(sales.single.toJson()).colourCode, 'N12');
    });

    // Tan Mei Ling's completed visit, apt-6.
    Future<void> openReceipt(WidgetTester tester) async {
      await goTab(tester, 'Customers');
      await tester.tap(find.text('Tan Mei Ling'));
      await tester.pumpAndSettle();
      final receipt = inCard('Gel Pedicure', find.text('View receipt ›'));
      await tester.ensureVisible(receipt);
      await tester.pumpAndSettle();
      await tester.tap(receipt);
      await tester.pumpAndSettle();
    }

    testWidgets('the receipt lists the products used (D27)', (tester) async {
      final appointments = MockAppointmentRepository();
      await pumpApp(
        tester,
        overrides: [
          appointmentRepositoryProvider.overrideWithValue(appointments),
          salesRepositoryProvider.overrideWithValue(
            MockSalesRepository([sale()], appointments),
          ),
          designRepositoryProvider.overrideWithValue(
            MockDesignRepository(const [
              Design(
                designId: 'd1',
                serviceId: 'svc-2',
                gelPolishUsed: 'Sephora',
                colourCode: '#FFFFFF',
                addOn: 'Glitter',
                imageUrl: '',
                cloudinaryPublicId: '',
                saleId: 'sale-a',
              ),
            ]),
          ),
        ],
      );
      await openReceipt(tester);
      for (final v in [
        'Gel Polish Used',
        'Sephora',
        'Colour Code',
        '#FFFFFF',
        'Add On',
        'Glitter',
      ]) {
        expect(inCard('PRODUCT USED', find.text(v)), findsOneWidget);
      }
      // Malaysia time, not 8 hours late.
      expect(find.textContaining(', 10:00 AM'), findsOneWidget);
    });

    test('a failed photo lookup is an error, not an empty gallery', () async {
      final c = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          salesRepositoryProvider.overrideWithValue(
            MockSalesRepository([sale()], MockAppointmentRepository()),
          ),
          designRepositoryProvider.overrideWithValue(_FailingDesigns()),
        ],
      );
      addTearDown(c.dispose);
      await expectLater(
        c.read(customerSalesProvider('cus-2').future),
        throwsException,
      );
    });
  });

  group('the customer is told about the owner’s decision', () {
    Future<ScaffoldMessengerState> host(WidgetTester tester) async {
      final key = GlobalKey<ScaffoldMessengerState>();
      await tester.pumpWidget(
        MaterialApp(
          scaffoldMessengerKey: key,
          home: const Scaffold(body: SizedBox()),
        ),
      );
      return key.currentState!;
    }

    Future<void> notify(
      WidgetTester tester,
      CustomerMessageRepository repo,
    ) async {
      final messenger = await host(tester);
      final done = notifyCustomer(
        messenger: messenger,
        repo: repo,
        appointmentId: 'apt-2',
        event: CustomerMessageEvent.confirmed,
        done: "Accepted Tan Mei Ling's booking",
        checkEvery: const Duration(seconds: 1),
        giveUpAfter: const Duration(seconds: 3),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await done;
      await tester.pumpAndSettle();
    }

    testWidgets('sent', (tester) async {
      final repo = _ScriptedMessages([
        const MessageStatus(MessageState.waiting),
        const MessageStatus(MessageState.sending),
        const MessageStatus(MessageState.sent),
      ]);
      await notify(tester, repo);
      expect(repo.requests, [CustomerMessageEvent.confirmed]);
      expect(
        find.text(
          "Accepted Tan Mei Ling's booking. Customer notified on WhatsApp.",
        ),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsNothing);
    });

    testWidgets('bot offline: sent later, no Retry', (tester) async {
      await notify(
        tester,
        _ScriptedMessages([
          const MessageStatus(MessageState.waiting, 'bot_off'),
        ]),
      );
      expect(
        find.text(
          "Accepted Tan Mei Ling's booking. The message will be sent when "
          'the bot is back online.',
        ),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsNothing);
    });

    testWidgets('still queued after the wait', (tester) async {
      await notify(
        tester,
        _ScriptedMessages([const MessageStatus(MessageState.waiting)]),
      );
      expect(
        find.text(
          "Accepted Tan Mei Ling's booking. The message to the customer is "
          'queued.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('failed: says why and Retry asks again', (tester) async {
      final repo = _ScriptedMessages([
        const MessageStatus(MessageState.failed, 'no_contact'),
      ]);
      await notify(tester, repo);
      expect(
        find.text(
          "Accepted Tan Mei Ling's booking, but the customer wasn't notified: "
          'there is no WhatsApp number for this customer.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(repo.requests, hasLength(2));
    });

    for (final reason in ['expired', 'outdated']) {
      testWidgets('failed as $reason: no Retry', (tester) async {
        await notify(
          tester,
          _ScriptedMessages([MessageStatus(MessageState.failed, reason)]),
        );
        expect(find.textContaining("wasn't notified"), findsOneWidget);
        expect(find.text('Retry'), findsNothing);
      });
    }

    testWidgets('could not queue: Retry', (tester) async {
      await notify(
        tester,
        _ScriptedMessages(const [
          MessageStatus(MessageState.sent),
        ], failRequest: true),
      );
      expect(find.textContaining("couldn't be queued"), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('each Requests decision sends its event', (tester) async {
      final messages = MockCustomerMessageRepository();
      await pumpApp(
        tester,
        overrides: [
          customerMessageRepositoryProvider.overrideWithValue(messages),
        ],
      );
      await goTab(tester, 'Requests');
      Future<void> decide(String customer, String button, String alert) async {
        await tester.ensureVisible(inCard(customer, find.text(button)));
        await tester.pumpAndSettle();
        await tester.tap(inCard(customer, find.text(button)));
        await tester.pumpAndSettle();
        await tapAlert(tester, alert);
      }

      await decide('Tan Mei Ling', 'Accept', 'Accept booking');
      await decide('Priya Raj', 'Reject', 'Reject request');
      await decide('Aina Sofea', 'Confirm Cancellation', 'Cancel booking');
      await decide('Nurul Izzah', 'Confirm Reschedule', 'Reschedule');
      expect(
        [for (final (_, e) in messages.requests) e],
        [
          CustomerMessageEvent.confirmed,
          CustomerMessageEvent.rejected,
          CustomerMessageEvent.cancellationApproved,
          CustomerMessageEvent.rescheduleApproved,
        ],
      );
    });
  });

  group('reschedule requests', () {
    test('Appointment reads the requested time columns', () {
      final a = Appointment.fromJson({
        'appointment_id': 'a',
        'customer_id': 'c',
        'service_id': 's',
        'start_at': '2026-12-20T02:00:00Z',
        'end_at': '2026-12-20T04:00:00Z',
        'status': 'rescheduleRequested',
        'requested_start_at': '2026-12-21T06:00:00Z',
        'requested_end_at': '2026-12-21T08:00:00Z',
        // Older device caches still have it; it is ignored.
        'deposit_status': 'received',
      });
      expect(a.requestedStartAt, DateTime.utc(2026, 12, 21, 6));
      expect(a.requestedEndAt, DateTime.utc(2026, 12, 21, 8));
      expect(
        Appointment.fromJson(a.toJson()).requestedStartAt,
        a.requestedStartAt,
      );
    });

    test('approving fails when the new time is taken, request stays', () async {
      final repo = MockAppointmentRepository();
      final request = await repo.byId('apt-9');
      // Someone else takes the requested time first.
      await repo.createManualBooking(
        customerId: 'cus-1',
        serviceId: 'svc-1',
        startAt: request.requestedStartAt!,
        endAt: request.requestedEndAt!,
      );
      await expectLater(
        repo.approveReschedule('apt-9'),
        throwsA(isA<SlotTakenException>()),
      );
      expect(
        (await repo.byId('apt-9')).status,
        AppointmentStatus.rescheduleRequested,
      );
    });
  });

  test('FAQ rows use the faq_id column', () {
    final faq = FaqEntry.fromJson({
      'faq_id': 'f-1',
      'question': 'Deposit?',
      'answer': 'RM15',
    });
    expect(faq.id, 'f-1');
    // The HTTP API still sends `id`.
    expect(
      FaqEntry.fromJson({'id': 'f-2', 'question': '', 'answer': ''}).id,
      'f-2',
    );
  });
}
