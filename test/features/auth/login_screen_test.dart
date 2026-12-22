import 'package:flutter_application_1/repositories/mock/mock_repositories.dart';
import 'package:flutter_application_1/repositories/mock/seed.dart';
import 'package:flutter_application_1/repositories/repositories.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers.dart';

Finder field(String label) => find.widgetWithText(
  TextFormField,
  label == 'Email' ? 'Enter your email' : 'Enter your password',
);

Future<void> logIn(WidgetTester tester, String email, String password) async {
  await tester.enterText(field('Email'), email);
  await tester.enterText(field('Password'), password);
  await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
  await tester.pumpAndSettle();
}

class _OfflineAuth extends MockAuthRepository {
  @override
  Future<void> signIn(String email, String password) async =>
      throw const AuthFailure(AuthFailureKind.connection);
}

void main() {
  testWidgets('no connection shows the card and stays on Login', (
    tester,
  ) async {
    await pumpApp(tester, auth: _OfflineAuth());
    await openLogin(tester);
    await tester.enterText(field('Email'), mockOwnerEmail);
    await tester.enterText(field('Password'), mockOwnerPassword);
    await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
    // The button's spinner runs until the card is closed, so don't settle.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('No connection'), findsOneWidget);
    await tapAlert(tester, 'OK');
    expect(find.byType(Dialog), findsNothing);
    expect(field('Email'), findsOneWidget);
  });

  testWidgets('validates empty fields and email format', (tester) async {
    await pumpApp(tester, signedIn: false);
    await openLogin(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
    await tester.pump();
    expect(find.text('Enter your email.'), findsOneWidget);
    expect(find.text('Enter your password.'), findsOneWidget);

    await logIn(tester, 'owner-at-salon', 'x');
    expect(find.text('Enter a valid email address.'), findsOneWidget);
  });

  testWidgets('wrong password shows the error and stays on Login', (
    tester,
  ) async {
    await pumpApp(tester, signedIn: false);
    await openLogin(tester);
    await logIn(tester, mockOwnerEmail, 'wrong-password');
    expect(find.text('Incorrect email or password.'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('valid login lands on Schedule; log out returns to Login', (
    tester,
  ) async {
    await pumpApp(tester, signedIn: false);
    await openLogin(tester);
    await logIn(tester, mockOwnerEmail, mockOwnerPassword);
    expect(find.text('2 of 5 slots free'), findsOneWidget); // on Schedule
    expect(find.byType(NavigationBar), findsOneWidget);

    await goTab(tester, 'More');
    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();
    await tapAlert(tester, 'Log out');
    expect(find.widgetWithText(FilledButton, 'Log in'), findsOneWidget);
  });

  testWidgets('NavigationRail at 800 dp, NavigationBar on phones', (
    tester,
  ) async {
    await pumpApp(tester, size: const Size(800, 1280));
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('Requests tab counts booking, cancellation and reschedule '
      'requests', (tester) async {
    await pumpApp(tester);
    expect(
      find.descendant(of: find.byType(Badge), matching: find.text('5')),
      findsOneWidget,
    );
  });
}
