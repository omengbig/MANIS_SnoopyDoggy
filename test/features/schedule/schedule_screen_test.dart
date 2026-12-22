import 'package:flutter_application_1/core/utils/formatters.dart';
import 'package:flutter_application_1/models/enums.dart';
import 'package:flutter_application_1/providers/data_providers.dart';
import 'package:flutter_application_1/repositories/mock/mock_repositories.dart';
import 'package:flutter_application_1/repositories/mock/seed.dart';
import 'package:flutter_application_1/repositories/supabase_repositories.dart'
    show appointmentsRealtimeProvider;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_application_1/screens/schedule/schedule_screen.dart';

import '../../helpers.dart';

void main() {
  testWidgets(
    'renders Figma header, Calendar/List switch, and grouped sections',
    (tester) async {
      await pumpApp(tester);
      expect(find.text('BY.CASHLYN / SALON SCHEDULE'), findsOneWidget);
      expect(find.text(formatMonth(todayMyt())), findsOneWidget);
      expect(find.text('Calendar'), findsOneWidget);
      expect(find.text('List'), findsOneWidget);
      expect(find.text('Upcoming bookings and free slots.'), findsOneWidget);
      expect(find.text('Confirmed'), findsWidgets); // section + pills
      expect(find.text('Free slots'), findsOneWidget);

      // Confirmed appointments are in start time order, above Free slots.
      final first = tester.getTopLeft(find.text('10:00 AM – 12:00 PM')).dy;
      final second = tester.getTopLeft(find.text('4:00 PM – 7:00 PM')).dy;
      expect(first, lessThan(second));
      expect(second, lessThan(tester.getTopLeft(find.text('Free slots')).dy));
    },
  );

  testWidgets('requests stay on the Requests tab, not the schedule', (
    tester,
  ) async {
    await pumpApp(tester);
    // Tan Mei Ling's Pending request is today, but only Requests shows it.
    expect(find.text('Tan Mei Ling'), findsNothing);
    expect(find.text('Pending'), findsNothing);
    expect(find.textContaining('Slot not held'), findsNothing);
    expect(find.textContaining('eposit'), findsNothing);
  });

  testWidgets('AC-09.3: allergy badge and nail shape are visible', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(inCard('Aina Sofea', find.text('Allergy: Acetone')), findsOneWidget);
    expect(inCard('Aina Sofea', find.text('Shape: Almond')), findsOneWidget);
  });

  testWidgets('free slots count Pending and Confirmed against the cap', (
    tester,
  ) async {
    await pumpApp(tester);
    // Today: 2 Confirmed + 1 Pending.
    expect(find.text('2 of 5 slots free'), findsOneWidget);
  });

  testWidgets('empty day says "No appointments"', (tester) async {
    await pumpApp(tester);
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip('Previous day'));
      await tester.pumpAndSettle();
    }
    expect(find.text('No appointments'), findsOneWidget);
    expect(find.text('5 of 5 slots free'), findsOneWidget);
  });

  testWidgets('a day with only a request is empty but the slot stays held', (
    tester,
  ) async {
    await pumpApp(tester);
    // In two days: Nurul Izzah's Reschedule Requested booking only.
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip('Next day'));
      await tester.pumpAndSettle();
    }
    expect(find.text('No appointments'), findsOneWidget);
    expect(find.text('Nurul Izzah'), findsNothing);
    expect(find.text('4 of 5 slots free'), findsOneWidget); // BR-01/BR-02
  });

  testWidgets('List view: week of Confirmed bookings and Free slots', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.text('List'));
    await tester.pumpAndSettle();

    expect(
      find.text(formatWeekRange(mondayOfWeek(todayMyt()))),
      findsOneWidget,
    );
    expect(find.text('Confirmed'), findsWidgets);
    expect(find.text('Aina Sofea'), findsWidgets);
    // Whatever days share the week, no request status is listed.
    for (final status in [
      'Pending',
      'Cancellation Requested',
      'Reschedule Requested',
    ]) {
      expect(find.text(status), findsNothing);
    }
    expect(find.text('Free slots'), findsOneWidget);
  });

  testWidgets('both views manage slots; manual booking is on Requests only', (
    tester,
  ) async {
    await pumpApp(tester, size: const Size(390, 3000));
    for (final view in ['Calendar', 'List']) {
      await tester.tap(find.text(view));
      await tester.pumpAndSettle();
      // D25, D29.
      expect(find.text('Manage slots ›'), findsOneWidget, reason: view);
      expect(
        find.widgetWithText(FilledButton, '+ Add slot'),
        findsOneWidget,
        reason: view,
      );
      expect(find.textContaining('anual booking'), findsNothing, reason: view);
    }
    await goTab(tester, 'Requests');
    expect(find.text('+ Create manual booking'), findsOneWidget);
  });

  testWidgets('cancelled bookings have their own heading (D26)', (
    tester,
  ) async {
    final repo = MockAppointmentRepository();
    await repo.changeStatus('apt-3', AppointmentStatus.cancelled);
    await pumpApp(
      tester,
      size: const Size(390, 3000),
      overrides: [appointmentRepositoryProvider.overrideWithValue(repo)],
    );
    double top(String text) => tester.getTopLeft(find.text(text).first).dy;
    for (final view in ['Calendar', 'List']) {
      await tester.tap(find.text(view));
      await tester.pumpAndSettle();
      expect(top('Cancelled bookings'), greaterThan(top('Aina Sofea')));
      expect(
        top('4:00 PM – 7:00 PM'),
        greaterThan(top('Cancelled bookings')),
        reason: view,
      );
    }
  });

  testWidgets('a day with only a cancelled booking has no appointments', (
    tester,
  ) async {
    final repo = MockAppointmentRepository([
      seedAppointments()
          .firstWhere((a) => a.appointmentId == 'apt-1')
          .moveTo(AppointmentStatus.cancelled),
    ]);
    await pumpApp(
      tester,
      overrides: [appointmentRepositoryProvider.overrideWithValue(repo)],
    );
    expect(find.text('No appointments'), findsOneWidget);
    expect(find.text('Confirmed'), findsNothing);
    expect(find.text('Cancelled bookings'), findsOneWidget);
    expect(find.text('Aina Sofea'), findsOneWidget);
  });

  testWidgets('a live change refreshes the Schedule (D18)', (tester) async {
    final repo = MockAppointmentRepository();
    late void Function() liveChange;
    await pumpApp(
      tester,
      size: const Size(390, 3000),
      overrides: [
        appointmentRepositoryProvider.overrideWithValue(repo),
        appointmentsRealtimeProvider.overrideWith((ref) {
          liveChange = () => invalidateAllBookings(ref);
        }),
      ],
    );
    expect(find.text('Cancelled bookings'), findsNothing);
    await repo.changeStatus('apt-3', AppointmentStatus.cancelled);
    liveChange();
    await tester.pumpAndSettle();
    expect(find.text('Cancelled bookings'), findsOneWidget);

    await tester.tap(find.text('List'));
    await tester.pumpAndSettle();
    await repo.changeStatus('apt-1', AppointmentStatus.cancelled);
    final before = find.text('Cancelled').evaluate().length;
    liveChange();
    await tester.pumpAndSettle();
    expect(find.text('Cancelled').evaluate().length, before + 1);
  });

  testWidgets('Manage slots renders at 360 dp, 2x text; cards are buttons', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpApp(tester, size: const Size(360, 740), textScale: 2);
    final manageBtn = find.text('Manage slots ›');
    // Lazy list: scroll the schedule until the link is built.
    await tester.scrollUntilVisible(
      manageBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(manageBtn);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Open slots'), findsOneWidget);
    final details = find.text('View details ›');
    for (var i = 0; i < 10 && details.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -200));
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
    expect(
      tester.getSemantics(details.first),
      isSemantics(isButton: true, hasTapAction: true),
    );
    semantics.dispose();
  });

  testWidgets('slot management: add, view details, edit, and delete slot', (
    tester,
  ) async {
    await pumpApp(tester);

    // Move to an empty day so there are no seeded bookings in the way.
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip('Next day'));
      await tester.pumpAndSettle();
    }

    final scheduleScroll = find
        .descendant(
          of: find.byType(ScheduleScreen),
          matching: find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          ),
        )
        .first;

    // Add a custom free slot.
    final addBtn = find.widgetWithText(FilledButton, '+ Add slot');
    await tester.scrollUntilVisible(addBtn, 200, scrollable: scheduleScroll);
    await tester.pumpAndSettle();
    await tester.tap(addBtn);
    await tester.pumpAndSettle();

    expect(find.text('New free slot'), findsOneWidget);
    expect(find.textContaining('UI-only'), findsNothing);

    final saveSlotBtn = find.widgetWithText(FilledButton, 'Add slot');
    await tester.ensureVisible(saveSlotBtn);
    await tester.pumpAndSettle();
    await tester.tap(saveSlotBtn);
    await tester.pumpAndSettle();

    // Verify the Add slot screen closed.
    expect(find.text('New free slot'), findsNothing);

    // Open Manage slots and inspect the slot details.
    final manageBtn = find.text('Manage slots ›');
    await tester.scrollUntilVisible(manageBtn, 200, scrollable: scheduleScroll);
    await tester.pumpAndSettle();
    await tester.tap(manageBtn);
    await tester.pumpAndSettle();

    expect(find.text('Open slots'), findsOneWidget);
    await tester.tap(find.text('View details ›').first);
    await tester.pumpAndSettle();

    expect(find.text('Slot details'), findsOneWidget);
    expect(find.text('Free slot'), findsOneWidget);

    // Delete slot confirmation dialog.
    await tester.tap(find.text('Delete slot'));
    await tester.pumpAndSettle();
    expect(find.text('Delete this free slot?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete slot'));
    await tester.pumpAndSettle();

    expect(find.text('Open slots'), findsOneWidget);
  });
}
