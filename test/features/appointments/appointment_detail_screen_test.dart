import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers.dart';

const _pickerChannel = MethodChannel('plugins.flutter.io/image_picker');

Future<void> openDetail(WidgetTester tester, String customer) async {
  await pumpApp(tester);
  final card = cardOf(customer);
  await tester.ensureVisible(card);
  await tester.tap(card);
  await tester.pumpAndSettle();
}

Future<void> choosePayment(WidgetTester tester, String label) async {
  final select = find.text('Select Payment');
  await tester.ensureVisible(select);
  await tester.tap(select);
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

Future<void> tapText(WidgetTester tester, String label) async {
  final target = find.text(label);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('UI-04 shows Figma appointment detail, allergy card, '
      'and product fields', (tester) async {
    await openDetail(tester, 'Aina Sofea');
    expect(find.text('Appointment detail'), findsOneWidget);
    expect(find.text('Confirmed'), findsOneWidget);
    expect(find.textContaining('Deposit'), findsNothing);
    expect(find.text('Booked through'), findsOneWidget);
    expect(find.text('WhatsApp'), findsOneWidget);
    expect(find.text('+60123456701'), findsOneWidget);
    expect(find.text('Allergy notes'), findsOneWidget);
    expect(find.text('Allergy: Acetone'), findsOneWidget);
    expect(find.textContaining('Use acetone-free remover.'), findsOneWidget);
    expect(
      find.text(
        'Acetone sensitivity recorded. Review treatment notes before '
        'starting.',
      ),
      findsOneWidget,
    );
    expect(find.text('Gel Manicure'), findsWidgets);
    expect(find.text('Complete appointment'), findsOneWidget);
    expect(find.text('Final amount'), findsOneWidget);
    expect(find.text('Gel polish used (brand)'), findsOneWidget);
    expect(find.text('Colour code'), findsOneWidget);
    expect(find.text('Add-on (optional)'), findsOneWidget);
    expect(find.text('Payment method'), findsOneWidget);
    expect(find.text('0 / 1 photo'), findsOneWidget);
    expect(find.text('+ Add photo'), findsOneWidget);
  });

  testWidgets('requires selecting a payment method before recording sale', (
    tester,
  ) async {
    await openDetail(tester, 'Nurul Izzah');
    await tapText(tester, 'Mark completed & record sale');

    expect(
      find.text('Select a payment method to record the sale.'),
      findsOneWidget,
    );
    expect(find.text('Sale Recorded'), findsNothing);
  });

  testWidgets('rejects a final amount of 0', (tester) async {
    await openDetail(tester, 'Nurul Izzah');
    await tester.enterText(find.widgetWithText(TextFormField, '120.00'), '0');
    await choosePayment(tester, 'Cash');
    await tapText(tester, 'Mark completed & record sale');

    expect(
      find.text('Enter a valid final amount greater than 0.'),
      findsOneWidget,
    );
    expect(find.text('Sale Recorded'), findsNothing);
  });

  testWidgets(
    'BR-12: selecting Cash and completing records sale, shows Sale Recorded '
    'receipt, deducts stock, and adds history',
    (tester) async {
      await openDetail(tester, 'Nurul Izzah');
      await choosePayment(tester, 'Cash');
      await tapText(tester, 'Mark completed & record sale');

      // Shows Sale Recorded receipt view (UI-04 record sale cash, 275:383).
      expect(find.text('Sale Recorded'), findsOneWidget);
      expect(find.text('SALE & BOOKING LEDGER'), findsOneWidget);
      expect(find.text('Total'), findsOneWidget);
      expect(find.text('RM 120.00'), findsWidgets);
      expect(find.text('Cash Payment Recorded'), findsNothing);
      expect(find.text('Cash Tendered'), findsNothing);
      expect(find.text('Back to Schedule'), findsNothing);
      // No product fields were filled and no photo was attached.
      expect(find.text('PRODUCT USED'), findsNothing);
      expect(find.text('Nail-art picture'), findsNothing);

      await tester.pageBack();
      await tester.pumpAndSettle();

      // FR-11: the visit shows in the customer's history.
      await goTab(tester, 'Customers');
      await tester.tap(find.text('Nurul Izzah'));
      await tester.pumpAndSettle();
      expect(find.text('Acrylic Extensions'), findsWidgets);
      expect(find.text('Completed'), findsWidgets);

      // FR-07: one pack of tips used.
      await goTab(tester, 'Inventory');
      expect(find.text('5 packs · Reorder at 2'), findsOneWidget);

      // FR-12: the sale is in this month's report (seeded RM 570 + RM 120).
      GoRouter.of(tester.element(find.byType(Scaffold).first))
          .go('/more/reports');
      await tester.pumpAndSettle();
      expect(find.text('RM 690.00'), findsOneWidget);
    },
  );

  testWidgets(
    "Touch 'n Go completion shows ledger, product used, nail photo and "
    'receipt actions without QR or reference ID',
    (tester) async {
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
      await openDetail(tester, 'Aina Sofea');

      await pickGelBrand(tester, 'Sephora');
      await tester.enterText(
        find.byKey(const ValueKey('pos_colour_code_field')),
        '#FFFFFF',
      );
      await tester.enterText(
        find.byKey(const ValueKey('pos_add_on_field')),
        'Glitter, Cuticle cut',
      );
      await choosePayment(tester, 'Touch ’n Go eWallet');

      await tapText(tester, '+ Add photo');
      expect(find.text('1 / 1 photo'), findsOneWidget);
      expect(find.text('Remove photo'), findsOneWidget);

      await tapText(tester, 'Mark completed & record sale');

      expect(find.text('Sale Recorded'), findsOneWidget);
      expect(find.text('Total Due'), findsOneWidget);
      expect(find.text('RM 60.00'), findsNWidgets(2));
      expect(find.text('PRODUCT USED'), findsOneWidget);
      expect(find.text('Gel Polish Used'), findsOneWidget);
      expect(find.text('Sephora'), findsOneWidget);
      expect(find.text('#FFFFFF'), findsOneWidget);
      // Add-ons appear in both the ledger and the product card.
      expect(find.text('Glitter, Cuticle cut'), findsNWidgets(2));
      expect(find.text('Nail-art picture'), findsOneWidget);
      expect(find.textContaining('Scan Touch'), findsNothing);
      expect(find.text('Salon Merchant Account'), findsNothing);
      expect(find.text('TNG Reference ID'), findsNothing);
      expect(find.text('Back to Schedule'), findsNothing);

      await tapText(tester, 'Download Receipt');
      expect(
        find.text("Receipt download isn't available yet."),
        findsOneWidget,
      );
      await tapText(tester, 'Share Receipt as PNG');
      expect(find.text("Receipt sharing isn't available yet."), findsOneWidget);
    },
  );

  testWidgets('pending booking can be cancelled but not completed', (
    tester,
  ) async {
    // Pending requests are no longer listed on the schedule; open directly.
    await pumpApp(tester);
    GoRouter.of(tester.element(find.byType(Scaffold).first))
        .go('/appointments/apt-2'); // Tan Mei Ling, pending
    await tester.pumpAndSettle();
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Complete appointment'), findsNothing);
    expect(find.text('Mark completed & record sale'), findsNothing);

    final cancelBtn = find.text('Cancel appointment');
    await tester.ensureVisible(cancelBtn);
    await tester.tap(cancelBtn);
    await tester.pumpAndSettle();
    await tapAlert(tester, 'Cancel booking');
    expect(
      find.text('Booking cancelled. Customer notified on WhatsApp.'),
      findsOneWidget,
    );
    expect(find.text('Cancelled'), findsOneWidget);
  });
}
