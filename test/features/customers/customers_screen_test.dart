import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers.dart';

void main() {
  testWidgets(
    'lists every customer with Figma CUSTOMER DIRECTORY header and filters by name or number',
    (tester) async {
      await pumpApp(tester);
      await goTab(tester, 'Customers');
      expect(find.text('CUSTOMER DIRECTORY'), findsOneWidget);
      expect(find.text('All customers'), findsOneWidget);
      expect(find.text('5 customers'), findsOneWidget);
      for (final name in [
        'Aina Sofea',
        'Nurul Izzah',
        'Priya Raj',
        'Sarah Lim',
        'Tan Mei Ling',
      ]) {
        expect(find.text(name), findsOneWidget);
      }
      expect(
        inCard('Aina Sofea', find.text('Allergy: Acetone')),
        findsOneWidget,
      );

      await tester.enterText(find.byType(TextField), 'priya');
      await tester.pumpAndSettle();
      expect(find.text('1 of 5 customers'), findsOneWidget);
      expect(find.text('Aina Sofea'), findsNothing);

      await tester.enterText(find.byType(TextField), '6705');
      await tester.pumpAndSettle();
      expect(find.text('Sarah Lim'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'nobody');
      await tester.pumpAndSettle();
      expect(find.text('No customers match "nobody"'), findsOneWidget);
    },
  );

  testWidgets(
    'profile shows CUSTOMER PROFILE details, UI-only gallery, booking history, and receipt screen',
    (tester) async {
      await pumpApp(tester);
      await goTab(tester, 'Customers');
      await tester.tap(find.text('Tan Mei Ling'));
      await tester.pumpAndSettle();

      expect(find.text('Customer profile'), findsOneWidget);
      expect(find.text('CUSTOMER PROFILE'), findsOneWidget);
      expect(find.text('WhatsApp: +60123456702'), findsOneWidget);
      expect(find.textContaining('Square'), findsOneWidget);
      expect(find.text('Allergy information not provided.'), findsOneWidget);
      expect(find.text('No known allergies'), findsNothing);
      expect(find.text('Nail-art gallery'), findsOneWidget);
      expect(find.text('Booking history'), findsOneWidget);
      // apt-6 (Gel Pedicure, yesterday) is completed; apt-2 is today.
      expect(find.text('Gel Pedicure'), findsOneWidget);
      expect(find.text('Completed'), findsOneWidget);
      expect(find.text('Pending'), findsOneWidget);

      final receiptBtn = find.text('View receipt ›').first;
      await tester.ensureVisible(receiptBtn);
      await tester.pumpAndSettle();
      await tester.tap(receiptBtn);
      await tester.pumpAndSettle();

      expect(find.text('Booking Receipt'), findsOneWidget);
      expect(find.text('BOOKING DETAILS'), findsOneWidget);
      expect(find.text('PAYMENT SUMMARY'), findsOneWidget);
      expect(find.text('Total Paid'), findsOneWidget);
      expect(find.text('Deposit'), findsNothing);
      // Nothing saved for this visit: both cards say so.
      expect(find.text('PRODUCT USED'), findsOneWidget);
      expect(find.text('No products recorded for this visit.'), findsOneWidget);
      expect(find.text('Nail-art picture'), findsOneWidget);
      expect(
        find.text('No nail-art photo attached to this receipt.'),
        findsOneWidget,
      );

      final downloadBtn = find.text('Download Receipt');
      await tester.ensureVisible(downloadBtn);
      await tester.pumpAndSettle();
      await tester.tap(downloadBtn);
      await tester.pumpAndSettle();
      expect(
        find.text("Receipt download isn't available yet."),
        findsOneWidget,
      );

      final shareBtn = find.text('Share Receipt as PNG');
      await tester.ensureVisible(shareBtn);
      await tester.pumpAndSettle();
      await tester.tap(shareBtn);
      await tester.pumpAndSettle();
      expect(find.text("Receipt sharing isn't available yet."), findsOneWidget);
    },
  );

  testWidgets(
    'Edit profile and notes updates name, phone, and customer_profiles everywhere',
    (tester) async {
      await pumpApp(tester);
      await goTab(tester, 'Customers');
      await tester.tap(find.text('Sarah Lim'));
      await tester.pumpAndSettle();
      expect(find.text('No notes yet.'), findsOneWidget);

      final editBtn = find.text('Edit profile and notes');
      await tester.ensureVisible(editBtn);
      await tester.pumpAndSettle();
      await tester.tap(editBtn);
      await tester.pumpAndSettle();

      expect(find.text('Edit profile and notes'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('customer_name_field')),
        'Sarah Lim-Tan',
      );
      await tester.enterText(
        find.byKey(const ValueKey('customer_phone_field')),
        '+60129998888',
      );
      await tester.enterText(
        find.byKey(const ValueKey('customer_shape_field')),
        'Almond',
      );
      await tester.enterText(
        find.byKey(const ValueKey('customer_allergy_field')),
        'Latex',
      );
      await tester.enterText(
        find.byKey(const ValueKey('customer_notes_field')),
        'Prefers nude colours.',
      );

      final saveBtn = find.text('Save changes');
      await tester.ensureVisible(saveBtn);
      await tester.pumpAndSettle();
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(find.text('Sarah Lim-Tan'), findsOneWidget);
      expect(find.text('WhatsApp: +60129998888'), findsOneWidget);
      expect(find.text('Allergy alert'), findsOneWidget);
      expect(find.text('Latex'), findsOneWidget);
      expect(find.textContaining('Almond'), findsOneWidget);
      expect(find.text('Prefers nude colours.'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        inCard('Sarah Lim-Tan', find.text('Allergy: Latex')),
        findsOneWidget,
      );
    },
  );

  testWidgets('directory actions menu deletes a customer after confirmation', (
    tester,
  ) async {
    await pumpApp(tester);
    await goTab(tester, 'Customers');

    final menuBtn = find.byTooltip('Profile actions for Sarah Lim');
    await tester.ensureVisible(menuBtn);
    await tester.pumpAndSettle();
    await tester.tap(menuBtn);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Delete profile'));
    await tester.pumpAndSettle();

    expect(find.text('Delete this Customer Profile?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();

    expect(find.text('Sarah Lim deleted'), findsOneWidget);
    expect(find.text('Sarah Lim'), findsNothing);
    expect(find.text('4 customers'), findsOneWidget);
  });
}
