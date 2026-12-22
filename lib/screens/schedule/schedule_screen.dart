import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/manis_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/appointment.dart';
import '../../models/enums.dart';
import '../../providers/data_providers.dart';
import '../../widgets/async_view.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/readable.dart';
import '../../widgets/sheet_bar.dart';
import '../../widgets/status_label.dart';
import 'slot_management.dart';

/// The day shown on UI-02. Follows "today" across midnight (the app can sit
/// in memory overnight) until the owner picks another day.
class ScheduleDay extends Notifier<DateTime> {
  var _followsToday = true;

  @override
  DateTime build() {
    final listener = AppLifecycleListener(
      onResume: () {
        if (_followsToday) state = todayMyt();
      },
    );
    ref.onDispose(listener.dispose);
    return todayMyt();
  }

  void set(DateTime mytDay) {
    final normalized = DateTime.utc(mytDay.year, mytDay.month, mytDay.day);
    _followsToday = normalized == todayMyt();
    state = normalized;
  }
}

/// Empty or whitespace-only text from the API counts as missing.
String? _present(String? s) =>
    (s == null || s.trim().isEmpty) ? null : s.trim();

final scheduleDayProvider = NotifierProvider<ScheduleDay, DateTime>(
  ScheduleDay.new,
);

enum _ScheduleViewMode { calendar, list }

enum _SlotMenuAction { edit, delete }

DateTime _shiftMonth(DateTime mytDay, int deltaMonths) {
  final targetMonthStart = DateTime.utc(
    mytDay.year,
    mytDay.month + deltaMonths,
  );
  final daysInTargetMonth = DateTime.utc(
    targetMonthStart.year,
    targetMonthStart.month + 1,
    0,
  ).day;
  final clampedDay = mytDay.day.clamp(1, daysInTargetMonth);
  return DateTime.utc(
    targetMonthStart.year,
    targetMonthStart.month,
    clampedDay,
  );
}

/// UI-02 Daily & Weekly schedule (FR-09, FR-11 badges, BR-01–BR-03),
/// redesigned to match Figma frames `4:14`, `160:24`, `160:329`, `279:802`.
class ScheduleScreen extends ConsumerStatefulWidget {
  const ScheduleScreen({super.key});

  @override
  ConsumerState<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends ConsumerState<ScheduleScreen> {
  var _mode = _ScheduleViewMode.calendar;

  @override
  Widget build(BuildContext context) {
    final day = ref.watch(scheduleDayProvider);
    final setDay = ref.read(scheduleDayProvider.notifier).set;
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    final monday = mondayOfWeek(day);
    final isCalendar = _mode == _ScheduleViewMode.calendar;
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 18;
    final modeSwitch = _ViewModeSwitch(
      mode: _mode,
      onChanged: (next) => setState(() => _mode = next),
    );

    Future<void> pickDate() async {
      var picked = DateTime(day.year, day.month, day.day);
      final done = await showModalBottomSheet<bool>(
        context: context,
        useRootNavigator: true, // sheets cover the tab bar on iOS
        useSafeArea: true,
        builder: (c) => SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SheetBar(
                title: 'Pick a date',
                onDone: () => Navigator.pop(c, true),
              ),
              SizedBox(
                height: 216,
                child: CupertinoDatePicker(
                  mode: CupertinoDatePickerMode.date,
                  initialDateTime: picked,
                  minimumDate: DateTime(day.year - 1),
                  maximumDate: DateTime(day.year + 1, 12, 31),
                  onDateTimeChanged: (d) => picked = d,
                ),
              ),
            ],
          ),
        ),
      );
      if (done ?? false) {
        setDay(DateTime.utc(picked.year, picked.month, picked.day));
      }
    }

    final bookingsValue = isCalendar
        ? ref.watch(dayBookingsProvider(day))
        : ref.watch(weekBookingsProvider(monday));

    void invalidateActive() {
      if (isCalendar) {
        ref.invalidate(dayBookingsProvider(day));
      } else {
        ref.invalidate(weekBookingsProvider(monday));
      }
    }

    Future<Object?> refreshActive() => isCalendar
        ? ref.refresh(dayBookingsProvider(day).future)
        : ref.refresh(weekBookingsProvider(monday).future);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Schedule'),
        actions: [
          if (!largeText)
            Padding(
              padding: const EdgeInsets.only(right: ManisSpace.s4),
              child: modeSwitch,
            ),
        ],
      ),
      body: Readable(
        builder: (context, insets) => PullToRefresh(
          onRefresh: refreshActive,
          child: ListView(
            padding: insets,
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (largeText) ...[
                    Align(alignment: Alignment.centerLeft, child: modeSwitch),
                    const SizedBox(height: ManisSpace.s2),
                  ],
                  Text('BY.CASHLYN / SALON SCHEDULE', style: text.labelSmall),
                  const SizedBox(height: ManisSpace.s1),
                  Row(
                    children: [
                      Expanded(
                        child: Tooltip(
                          message: 'Pick a date',
                          child: Semantics(
                            button: true,
                            label: '${formatMonth(day)}. Pick a date',
                            child: InkWell(
                              borderRadius: BorderRadius.circular(
                                ManisRadius.sm,
                              ),
                              onTap: pickDate,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: 48,
                                ),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    formatMonth(day),
                                    style: text.displayMedium,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      _CircleNavButton(
                        tooltip: 'Previous month',
                        icon: CupertinoIcons.chevron_left,
                        onPressed: () => setDay(_shiftMonth(day, -1)),
                      ),
                      const SizedBox(width: ManisSpace.s2),
                      _CircleNavButton(
                        tooltip: 'Next month',
                        icon: CupertinoIcons.chevron_right,
                        onPressed: () => setDay(_shiftMonth(day, 1)),
                      ),
                    ],
                  ),
                  const SizedBox(height: ManisSpace.s1),
                  Text(
                    isCalendar
                        ? 'Upcoming bookings and free slots.'
                        : formatWeekRange(monday),
                    style: text.bodySmall?.copyWith(fontSize: 13),
                  ),
                  if (isCalendar) ...[
                    const SizedBox(height: ManisSpace.s3),
                    _FiveDayStrip(selectedDay: day, onSelectDay: setDay),
                    const SizedBox(height: ManisSpace.s3),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: ManisSpace.s2,
                      runSpacing: ManisSpace.s1,
                      children: [
                        Text(
                          day == todayMyt()
                              ? 'Today · ${formatDate(day)}'
                              : formatDate(day),
                          style: text.titleSmall,
                        ),
                        if (bookingsValue.asData case final data?)
                          Text(
                            '${freeSlots([for (final b in data.value)
                              if (mytDayOf(b.appointment.startAt) == day) b.appointment])} of $dailyCap slots free',
                            style: text.labelLarge?.copyWith(
                              color: c.action,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
              const SizedBox(height: ManisSpace.s3),
              AsyncView(
                subject: 'schedule',
                value: bookingsValue,
                onRetry: invalidateActive,
                builder: (list) {
                  final dayAppointments = [
                    for (final b in list)
                      if (mytDayOf(b.appointment.startAt) == day) b.appointment,
                  ];
                  // Requests (new/cancel/reschedule) live on the Requests
                  // tab; they still hold a slot, so the free count uses `list`.
                  final bookings = [
                    for (final b in list)
                      if (!b.appointment.status.needsOwner &&
                          b.appointment.status != AppointmentStatus.cancelled)
                        b,
                  ];
                  final cancelled = [
                    for (final b in list)
                      if (b.appointment.status == AppointmentStatus.cancelled)
                        b,
                  ];
                  final uiSlots = ref.watch(uiOnlySlotsProvider);
                  final visibleSlots = computeVisibleSlots(
                    day,
                    dayAppointments,
                    uiSlots,
                  );

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if ([
                        ...bookings,
                        ...cancelled,
                      ].any((b) => b.customer.profile.loadFailed)) ...[
                        AllergyUnavailableCard(
                          onRetry: bookingsValue.isLoading
                              ? null
                              : () => reloadProfiles(ref),
                        ),
                        const SizedBox(height: ManisSpace.s3),
                      ],
                      if (bookings.isEmpty) ...[
                        EmptyState(
                          'No appointments',
                          hint:
                              'Open ${formatClock(8, 0)} – '
                              '${formatClock(21, 0)}. Free slots below '
                              'are open for customer requests.',
                        ),
                        const SizedBox(height: ManisSpace.s4),
                      ] else ...[
                        Text(
                          'Confirmed',
                          style: text.titleSmall?.copyWith(fontSize: 17),
                        ),
                        const SizedBox(height: ManisSpace.s2),
                        for (final b in bookings) ...[
                          _AppointmentCard(b),
                          const SizedBox(height: ManisSpace.s3),
                        ],
                      ],
                      if (cancelled.isNotEmpty) ...[
                        Text(
                          'Cancelled Bookings',
                          style: text.titleSmall?.copyWith(fontSize: 17),
                        ),
                        const SizedBox(height: ManisSpace.s2),
                        for (final b in cancelled) ...[
                          _AppointmentCard(b),
                          const SizedBox(height: ManisSpace.s3),
                        ],
                      ],
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: ManisSpace.s2,
                        runSpacing: ManisSpace.s1,
                        children: [
                          Text(
                            'Free slots',
                            style: text.titleSmall?.copyWith(fontSize: 17),
                          ),
                          TextButton(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => ManageSlotsScreen(
                                  mytDay: day,
                                  dayAppointments: dayAppointments,
                                ),
                              ),
                            ),
                            style: TextButton.styleFrom(
                              foregroundColor: c.action,
                              minimumSize: const Size(48, 48),
                            ),
                            child: const Text('Manage slots ›'),
                          ),
                        ],
                      ),
                      const SizedBox(height: ManisSpace.s2),
                      _FreeSlotsGroupCard(slots: visibleSlots, day: day),
                      const SizedBox(height: ManisSpace.s3),
                      FilledButton(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => SlotFormScreen(initialDay: day),
                          ),
                        ),
                        child: const Text('+ Add slot'),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ViewModeSwitch extends StatelessWidget {
  const _ViewModeSwitch({required this.mode, required this.onChanged});

  final _ScheduleViewMode mode;
  final ValueChanged<_ScheduleViewMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;

    Widget segment(String label, _ScheduleViewMode target, double minWidth) {
      final selected = mode == target;
      return Semantics(
        button: true,
        selected: selected,
        excludeSemantics: true,
        label: '$label view',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onChanged(target),
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: minWidth, minHeight: 48),
            child: Center(
              child: Container(
                constraints: BoxConstraints(minWidth: minWidth, minHeight: 36),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? c.action : Colors.transparent,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  label,
                  style: text.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: selected ? c.onAction : c.ink,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      decoration: BoxDecoration(
        color: c.blushSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            segment('Calendar', _ScheduleViewMode.calendar, 72),
            const SizedBox(width: 2),
            segment('List', _ScheduleViewMode.list, 54),
          ],
        ),
      ),
    );
  }
}

class _CircleNavButton extends StatelessWidget {
  const _CircleNavButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      icon: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: c.surfaceRaised,
          shape: BoxShape.circle,
          border: Border.all(color: c.line),
        ),
        child: Icon(icon, size: 16, color: c.ink),
      ),
    );
  }
}

class _FiveDayStrip extends StatelessWidget {
  const _FiveDayStrip({required this.selectedDay, required this.onSelectDay});

  final DateTime selectedDay;
  final ValueChanged<DateTime> onSelectDay;

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    final days = [
      for (var offset = -2; offset <= 2; offset++)
        DateTime.utc(
          selectedDay.year,
          selectedDay.month,
          selectedDay.day + offset,
        ),
    ];

    Widget stepButton({
      required String tooltip,
      required IconData icon,
      required VoidCallback onTap,
    }) => SizedBox(
      width: 48,
      height: 48,
      child: Tooltip(
        message: tooltip,
        child: Semantics(
          button: true,
          label: tooltip,
          child: Material(
            color: c.surfaceRaised,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: c.line),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Center(child: Icon(icon, size: 18, color: c.ink)),
            ),
          ),
        ),
      ),
    );

    return Row(
      children: [
        stepButton(
          tooltip: 'Previous day',
          icon: CupertinoIcons.chevron_left,
          onTap: () =>
              onSelectDay(selectedDay.subtract(const Duration(days: 1))),
        ),
        for (final d in days) ...[
          const SizedBox(width: 2),
          Expanded(
            child: Semantics(
              button: true,
              selected: d == selectedDay,
              label: formatDate(d),
              child: Material(
                color: d == selectedDay ? c.action : c.blushSoft,
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onSelectDay(d),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          weekdayInitial(d),
                          style: text.labelMedium?.copyWith(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: d == selectedDay ? c.onAction : c.inkMuted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${d.day}',
                          style: text.labelLarge?.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: d == selectedDay ? c.onAction : c.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
        const SizedBox(width: 2),
        stepButton(
          tooltip: 'Next day',
          icon: CupertinoIcons.chevron_right,
          onTap: () => onSelectDay(selectedDay.add(const Duration(days: 1))),
        ),
      ],
    );
  }
}

class _FreeSlotsGroupCard extends ConsumerWidget {
  const _FreeSlotsGroupCard({required this.slots, required this.day});

  final List<FreeSlotWindow> slots;
  final DateTime day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;

    if (slots.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(ManisSpace.s4),
          child: Text(
            'No open slots remaining on ${formatDate(day)}.',
            style: text.bodyMedium?.copyWith(color: c.inkMuted),
          ),
        ),
      );
    }

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < slots.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.only(left: ManisSpace.s3, right: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            formatDate(slots[i].mytDay),
                            style: text.bodySmall,
                          ),
                          const SizedBox(height: 2),
                          Text(slots[i].timeLabel, style: text.titleSmall),
                        ],
                      ),
                    ),
                  ),
                  PopupMenuButton<_SlotMenuAction>(
                    tooltip: 'Slot options for ${slots[i].timeLabel}',
                    icon: Icon(CupertinoIcons.ellipsis, color: c.ink),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                      side: BorderSide(color: c.line),
                    ),
                    onSelected: (action) async {
                      final slot = slots[i];
                      switch (action) {
                        case _SlotMenuAction.edit:
                          await Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => SlotFormScreen(
                                initialDay: slot.mytDay,
                                editing: slot,
                              ),
                            ),
                          );
                        case _SlotMenuAction.delete:
                          final messenger = ScaffoldMessenger.of(context);
                          final ok = await confirmDeleteSlotDialog(
                            context,
                            slot,
                          );
                          if (!ok || !context.mounted) return;
                          ref
                              .read(uiOnlySlotsProvider.notifier)
                              .deleteSlot(slot.id);
                          showSnack(messenger, 'Free slot removed.');
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: _SlotMenuAction.edit,
                        child: Text('Edit Slot'),
                      ),
                      PopupMenuItem(
                        value: _SlotMenuAction.delete,
                        child: Text(
                          'Delete Slot',
                          style: text.bodyMedium?.copyWith(
                            color: c.danger,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AppointmentCard extends StatelessWidget {
  const _AppointmentCard(this.booking);
  final Booking booking;

  @override
  Widget build(BuildContext context) {
    final a = booking.appointment;
    final allergy = _present(booking.customer.profile.allergyAlert);
    final shape = _present(booking.customer.profile.preferredNailShape);
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    final headerStyle = text.labelMedium?.copyWith(
      color: c.action,
      fontWeight: FontWeight.w600,
    );

    return Card(
      clipBehavior: Clip.antiAlias,
      // VoiceOver: one element that reads the whole card, announced as a
      // button that opens the details.
      child: MergeSemantics(
        child: Semantics(
          button: true,
          hint: 'Opens appointment details',
          child: InkWell(
            onTap: () => context.push('/appointments/${a.appointmentId}'),
            child: Padding(
              padding: const EdgeInsets.all(ManisSpace.s3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${formatDate(mytDayOf(a.startAt))} · ',
                        style: headerStyle,
                      ),
                      Text(
                        formatTimeRange(a.startAt, a.endAt),
                        style: headerStyle,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    booking.customer.name,
                    style: text.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(booking.service.name, style: text.bodySmall),
                  const SizedBox(height: ManisSpace.s2),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          StatusLabel.appointment(a.status),
                          if (allergy != null)
                            StatusLabel(
                              'Allergy: $allergy',
                              tone: Tone.danger,
                              icon: CupertinoIcons.exclamationmark_triangle,
                            ),
                          if (booking.customer.profile.loadFailed)
                            const StatusLabel.allergyUnavailable(),
                          if (shape != null) StatusLabel('Shape: $shape'),
                        ],
                      ),
                      Text(
                        'Click to view details ›',
                        style: text.labelMedium?.copyWith(
                          fontSize: 11,
                          color: c.action,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
