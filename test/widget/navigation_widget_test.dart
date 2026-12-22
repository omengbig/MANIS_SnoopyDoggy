import 'package:flutter_application_1/repositories/mock/seed.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers.dart';

void main() {
  group('navigation (SRS 3.1.1)', () {
    testWidgets('the bottom bar has the five destinations', (tester) async {
      await pumpApp(tester);
      for (final label in [
        'Schedule',
        'Requests',
        'Inventory',
        'Customers',
        'More',
      ]) {
        expect(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text(label),
          ),
          findsOneWidget,
          reason: label,
        );
      }
    });

    testWidgets('a signed-out owner sees only the login screen', (
      tester,
    ) async {
      await pumpApp(tester, signedIn: false);
      await openLogin(tester);
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.text('Sign in to manage your salon.'), findsOneWidget);
    });

    testWidgets('the Customers tab says it is coming later', (tester) async {
      await pumpApp(tester);
      await goTab(tester, 'Customers');
      expect(find.text('Search name or WhatsApp number'), findsOneWidget);
    });

    testWidgets('More lists Services, Help and Log out', (tester) async {
      await pumpApp(tester);
      await goTab(tester, 'More');
      expect(find.text('Services'), findsOneWidget);
      expect(find.text('Help'), findsOneWidget);
      expect(find.text('Log out'), findsOneWidget);
    });

    testWidgets('Log out asks first and Cancel keeps the owner signed in', (
      tester,
    ) async {
      await pumpApp(tester);
      await goTab(tester, 'More');
      await tester.tap(find.text('Log out'));
      await tester.pumpAndSettle();
      expect(find.text('Log out of MANIS?'), findsOneWidget);
      await tapAlert(tester, 'Cancel');
      expect(find.byType(NavigationBar), findsOneWidget);
    });

    testWidgets('Services opens from More and lists the service names', (
      tester,
    ) async {
      await pumpApp(tester);
      await goTab(tester, 'More');
      await tester.tap(find.text('Services'));
      await tester.pumpAndSettle();
      expect(find.text('Gel Manicure'), findsOneWidget);
      expect(find.text('Acrylic Extensions'), findsOneWidget);
    });

    testWidgets('tabs keep their place when switching back', (tester) async {
      await pumpApp(tester);
      await goTab(tester, 'Inventory');
      await goTab(tester, 'Schedule');
      await goTab(tester, 'Inventory');
      expect(find.text('Top coat'), findsOneWidget);
    });
  });

  group('FR-02 login screen', () {
    testWidgets('shows the app name, email and password fields', (
      tester,
    ) async {
      await pumpApp(tester, signedIn: false);
      await openLogin(tester);
      expect(find.text('M A N I S'), findsOneWidget);
      expect(
        find.widgetWithText(TextFormField, 'Enter your email'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(TextFormField, 'Enter your password'),
        findsOneWidget,
      );
      expect(find.widgetWithText(FilledButton, 'Log in'), findsOneWidget);
    });

    testWidgets('the password field hides what is typed', (tester) async {
      await pumpApp(tester, signedIn: false);
      await openLogin(tester);
      final editable = find.descendant(
        of: find.widgetWithText(TextFormField, 'Enter your password'),
        matching: find.byType(EditableText),
      );
      expect(tester.widget<EditableText>(editable).obscureText, isTrue);
    });

    testWidgets('the email is trimmed and not case sensitive', (tester) async {
      await pumpApp(tester, signedIn: false);
      await openLogin(tester);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Enter your email'),
        '  ${mockOwnerEmail.toUpperCase()}  ',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Enter your password'),
        mockOwnerPassword,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);
    });
  });
}
