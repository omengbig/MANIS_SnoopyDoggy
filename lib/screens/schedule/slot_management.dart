import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/manis_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/appointment.dart';
import '../../models/customer.dart';
import '../../models/service.dart';
import '../../providers/data_providers.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/readable.dart';
import '../../widgets/sheet_bar.dart';
import '../../widgets/async_view.dart';

/// A displayable free-slot window on one MYT day.
class FreeSlotWindow {
  const FreeSlotWindow({
    required this.id,
    required this.mytDay,
    required this.startMinutes,
    required this.endMinutes,
    this.isCustom = false,
  });

  final String id;
  final DateTime mytDay;
  final int startMinutes;
  final int endMinutes;
  final bool isCustom;

  String get timeLabel =>
      '${formatClock(startMinutes ~/ 60, startMinutes % 60)} – '
      '${formatClock(endMinutes ~/ 60, endMinutes % 60)}';

  FreeSlotWindow copyWith({
    DateTime? mytDay,
    int? startMinutes,
    int? endMinutes,
    bool? isCustom,
  }) => FreeSlotWindow(
    id: id,
    mytDay: mytDay ?? this.mytDay,
    startMinutes: startMinutes ?? this.startMinutes,
    endMinutes: endMinutes ?? this.endMinutes,
    isCustom: isCustom ?? this.isCustom,
  );
}

class UiOnlySlotState {
  const UiOnlySlotState({
    this.custom = const [],
    this.overrides = const {},
    this.hiddenIds = const {},
  });

  final List<FreeSlotWindow> custom;
  final Map<String, FreeSlotWindow> overrides;
  final Set<String> hiddenIds;
}

/// Slot changes last for the app session only; there is no Supabase table yet.
class UiOnlySlotsNotifier extends Notifier<UiOnlySlotState> {
  var _seq = 0;

  @override
  UiOnlySlotState build() => const UiOnlySlotState();

  void addSlot({
    required DateTime mytDay,
    required int startMinutes,
    required int endMinutes,
  }) {
    final slot = FreeSlotWindow(
      id: 'custom-${++_seq}',
      mytDay: DateTime.utc(mytDay.year, mytDay.month, mytDay.day),
      startMinutes: startMinutes,
      endMinutes: endMinutes,
      isCustom: true,
    );
    state = UiOnlySlotState(
      custom: [...state.custom, slot],
      overrides: state.overrides,
      hiddenIds: state.hiddenIds,
    );
  }

  void updateSlot(
    FreeSlotWindow original, {
    required DateTime mytDay,
    required int startMinutes,
    required int endMinutes,
  }) {
    final normalizedDay = DateTime.utc(mytDay.year, mytDay.month, mytDay.day);
    final updated = original.copyWith(
      mytDay: normalizedDay,
      startMinutes: startMinutes,
      endMinutes: endMinutes,
      isCustom: true,
    );
    if (state.custom.any((s) => s.id == original.id)) {
      state = UiOnlySlotState(
        custom: [
          for (final s in state.custom)
            if (s.id == original.id) updated else s,
        ],
        overrides: state.overrides,
        hiddenIds: state.hiddenIds,
      );
    } else {
      state = UiOnlySlotState(
        custom: state.custom,
        overrides: {...state.overrides, original.id: updated},
        hiddenIds: state.hiddenIds,
      );
    }
  }

  void deleteSlot(String id) {
    state = UiOnlySlotState(
      custom: [
        for (final s in state.custom)
          if (s.id != id) s,
      ],
      overrides: {...state.overrides}..remove(id),
      hiddenIds: {...state.hiddenIds, id},
    );
  }
}

final uiOnlySlotsProvider =
    NotifierProvider<UiOnlySlotsNotifier, UiOnlySlotState>(
      UiOnlySlotsNotifier.new,
    );

/// Computes visible free-slot windows for [mytDay] from real [appointments]
/// layered with [uiState] session-only additions, edits, and deletions.
List<FreeSlotWindow> computeVisibleSlots(
  DateTime mytDay,
  Iterable<Appointment> appointments,
  UiOnlySlotState uiState,
) {
  final dayKey = DateTime.utc(mytDay.year, mytDay.month, mytDay.day);
  final remainingCap = freeSlots(appointments);
  final busy = <({int start, int end})>[
    for (final a in appointments)
      if (a.status.usesSlot)
        (
          start: toMyt(a.startAt).hour * 60 + toMyt(a.startAt).minute,
          end: toMyt(a.endAt).hour * 60 + toMyt(a.endAt).minute,
        ),
  ];

  final generated = <FreeSlotWindow>[];
  const openMin = 8 * 60;
  const closeMin = 21 * 60;
  const slotLength = 120;
  var cursor = openMin;
  while (cursor + slotLength <= closeMin && generated.length < remainingCap) {
    final end = cursor + slotLength;
    final overlaps = busy.any((b) => cursor < b.end && end > b.start);
    if (!overlaps) {
      final id = 'auto-${dayKey.toIso8601String()}-$cursor';
      if (!uiState.hiddenIds.contains(id)) {
        final overridden = uiState.overrides[id];
        if (overridden == null) {
          generated.add(
            FreeSlotWindow(
              id: id,
              mytDay: dayKey,
              startMinutes: cursor,
              endMinutes: end,
            ),
          );
        } else if (overridden.mytDay == dayKey) {
          generated.add(overridden);
        }
      }
      cursor = end + 30;
    } else {
      cursor += 30;
    }
  }

  final movedHere = [
    for (final entry in uiState.overrides.entries)
      if (!uiState.hiddenIds.contains(entry.key) &&
          entry.value.mytDay == dayKey &&
          !generated.any((g) => g.id == entry.key))
        entry.value,
  ];
  final customToday = [
    for (final c in uiState.custom)
      if (!uiState.hiddenIds.contains(c.id) && c.mytDay == dayKey) c,
  ];

  final all = [...generated, ...movedHere, ...customToday]
    ..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
  return all;
}

/// UI-02H · Delete slot confirmation modal matching Figma frame `165:241`.
Future<bool> confirmDeleteSlotDialog(
  BuildContext context,
  FreeSlotWindow slot,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final c = ManisColors.of(dialogContext);
        final text = Theme.of(dialogContext).textTheme;
        return Dialog(
          backgroundColor: c.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'SCHEDULE',
                    style: text.labelSmall?.copyWith(color: c.danger),
                  ),
                  const SizedBox(height: ManisSpace.s2),
                  Text('Delete this free slot?', style: text.headlineSmall),
                  const SizedBox(height: ManisSpace.s3),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: ManisSpace.s3,
                      vertical: ManisSpace.s3,
                    ),
                    decoration: BoxDecoration(
                      color: c.blushSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: ManisSpace.s2,
                      runSpacing: ManisSpace.s1,
                      children: [
                        Text(slot.timeLabel, style: text.titleSmall),
                        Text(
                          formatDate(slot.mytDay),
                          style: text.labelMedium?.copyWith(color: c.ink),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: ManisSpace.s3),
                  Text(
                    'Customers will no longer be able to request this time. '
                    'This can’t be undone.',
                    style: text.bodyMedium?.copyWith(color: c.inkMuted),
                  ),
                  const SizedBox(height: ManisSpace.s4),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(dialogContext, false),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: c.action,
                            side: BorderSide(color: c.lineStrong),
                          ),
                          child: const Text('Cancel'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          onPressed: () => Navigator.pop(dialogContext, true),
                          style: FilledButton.styleFrom(
                            backgroundColor: c.danger,
                            foregroundColor: c.onAction,
                          ),
                          child: const Text('Delete slot'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ) ??
    false;

/// UI-02D · Manage slots screen (`165:30`).
class ManageSlotsScreen extends ConsumerWidget {
  const ManageSlotsScreen({
    super.key,
    required this.mytDay,
    required this.dayAppointments,
  });

  final DateTime mytDay;
  final List<Appointment> dayAppointments;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    final uiSlots = ref.watch(uiOnlySlotsProvider);
    // Follow live bookings so a booking that lands while this is open hides
    // its slot; the list passed in covers loading/error.
    final appointments =
        ref
            .watch(dayBookingsProvider(mytDay))
            .asData
            ?.value
            .map((b) => b.appointment)
            .toList() ??
        dayAppointments;
    final slots = computeVisibleSlots(mytDay, appointments, uiSlots);

    return Scaffold(
      appBar: AppBar(title: const Text('Manage slots')),
      body: Readable(
        builder: (context, insets) => ListView(
          padding: insets,
          children: [
            Text('SCHEDULE / AVAILABILITY', style: text.labelSmall),
            const SizedBox(height: ManisSpace.s1),
            Text('Open slots', style: text.displayMedium),
            const SizedBox(height: ManisSpace.s1),
            Text(
              'Times customers can request when booking.',
              style: text.bodySmall?.copyWith(fontSize: 13),
            ),
            const SizedBox(height: ManisSpace.s3),
            if (slots.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(ManisSpace.s4),
                  child: Text(
                    'No open slots remaining on ${formatDate(mytDay)}.',
                    style: text.bodyMedium,
                  ),
                ),
              )
            else
              for (final slot in slots) ...[
                Card(
                  clipBehavior: Clip.antiAlias,
                  // VoiceOver: one button per slot, like the schedule cards.
                  child: MergeSemantics(
                    child: Semantics(
                      button: true,
                      hint: 'Opens slot details',
                      child: InkWell(
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => SlotDetailsScreen(
                              slotId: slot.id,
                              initialSlot: slot,
                              dayAppointments: appointments,
                            ),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: ManisSpace.s3,
                            vertical: ManisSpace.s3,
                          ),
                          // Wrap: at large text the pill and link drop below
                          // the time instead of overflowing.
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: ManisSpace.s2,
                            runSpacing: ManisSpace.s2,
                            children: [
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(slot.timeLabel, style: text.titleSmall),
                                  const SizedBox(height: 3),
                                  Text(
                                    formatDate(slot.mytDay),
                                    style: text.bodySmall,
                                  ),
                                ],
                              ),
                              Text(
                                'View details ›',
                                style: text.labelMedium?.copyWith(
                                  color: c.action,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
            const SizedBox(height: ManisSpace.s2),
            FilledButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => SlotFormScreen(initialDay: mytDay),
                ),
              ),
              child: const Text('+ Add slot'),
            ),
          ],
        ),
      ),
    );
  }
}

/// UI-02F · Slot details screen (`165:144`).
class SlotDetailsScreen extends ConsumerWidget {
  const SlotDetailsScreen({
    super.key,
    required this.slotId,
    required this.initialSlot,
    required this.dayAppointments,
  });

  final String slotId;
  final FreeSlotWindow initialSlot;
  final List<Appointment> dayAppointments;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    final uiSlots = ref.watch(uiOnlySlotsProvider);
    final current =
        computeVisibleSlots(
          initialSlot.mytDay,
          dayAppointments,
          uiSlots,
        ).where((s) => s.id == slotId).firstOrNull ??
        uiSlots.overrides[slotId] ??
        uiSlots.custom.where((s) => s.id == slotId).firstOrNull ??
        initialSlot;

    return Scaffold(
      appBar: AppBar(title: const Text('Slot details')),
      body: Readable(
        builder: (context, insets) => ListView(
          padding: insets,
          children: [
            Text('SCHEDULE / AVAILABILITY', style: text.labelSmall),
            const SizedBox(height: ManisSpace.s1),
            Text('Free slot', style: text.displayMedium),
            const SizedBox(height: ManisSpace.s1),
            Text(
              'This time is open for customer requests.',
              style: text.bodySmall?.copyWith(fontSize: 13),
            ),
            const SizedBox(height: ManisSpace.s3),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(ManisSpace.s3),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: ManisSpace.s2,
                      runSpacing: 2,
                      children: [
                        Text(
                          'Date',
                          style: text.labelMedium?.copyWith(
                            color: c.inkMuted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          formatDate(current.mytDay),
                          style: text.labelLarge,
                        ),
                      ],
                    ),
                    const SizedBox(height: ManisSpace.s3),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: ManisSpace.s2,
                      runSpacing: 2,
                      children: [
                        Text(
                          'Time period',
                          style: text.labelMedium?.copyWith(
                            color: c.inkMuted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(current.timeLabel, style: text.labelLarge),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: ManisSpace.s3),
            FilledButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => SlotFormScreen(
                    initialDay: current.mytDay,
                    editing: current,
                  ),
                ),
              ),
              child: const Text('Edit slot'),
            ),
            const SizedBox(height: ManisSpace.s3),
            OutlinedButton(
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                final ok = await confirmDeleteSlotDialog(context, current);
                if (!ok || !context.mounted) return;
                ref.read(uiOnlySlotsProvider.notifier).deleteSlot(current.id);
                showSnack(messenger, 'Free slot removed.');
                Navigator.of(context).pop();
              },
              style: OutlinedButton.styleFrom(
                foregroundColor: c.danger,
                side: BorderSide(color: c.lineStrong),
              ),
              child: const Text('Delete slot'),
            ),
          ],
        ),
      ),
    );
  }
}

/// UI-02E · Add slot (`165:101`) and UI-02G · Edit slot (`165:197`) with
/// BR-03 overlap double-check validation across dates and times.
class SlotFormScreen extends ConsumerStatefulWidget {
  const SlotFormScreen({super.key, required this.initialDay, this.editing});

  final DateTime initialDay;
  final FreeSlotWindow? editing;

  @override
  ConsumerState<SlotFormScreen> createState() => _SlotFormScreenState();
}

class _SlotFormScreenState extends ConsumerState<SlotFormScreen> {
  late DateTime _day;
  late int _startMinutes;
  late int _endMinutes;
  String? _error;

  /// The day's bookings are loading for the overlap check.
  var _checking = false;

  bool get _isEditing => widget.editing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    _day = e?.mytDay ?? widget.initialDay;
    _startMinutes = e?.startMinutes ?? 20 * 60 + 15;
    _endMinutes = e?.endMinutes ?? 21 * 60;
  }

  Future<void> _pickDate() async {
    var picked = DateTime(_day.year, _day.month, _day.day);
    final ok = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      builder: (c) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SheetBar(
              title: 'Pick slot date',
              onDone: () => Navigator.pop(c, true),
            ),
            SizedBox(
              height: 216,
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.date,
                initialDateTime: picked,
                minimumDate: DateTime(_day.year - 1),
                maximumDate: DateTime(_day.year + 1, 12, 31),
                onDateTimeChanged: (d) => picked = d,
              ),
            ),
          ],
        ),
      ),
    );
    if (ok ?? false) {
      setState(() {
        _day = DateTime.utc(picked.year, picked.month, picked.day);
        _error = null;
      });
    }
  }

  Future<void> _pickTime({required bool isStart}) async {
    final current = isStart ? _startMinutes : _endMinutes;
    var picked = DateTime(2026, 1, 1, current ~/ 60, current % 60);
    final ok = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      builder: (c) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SheetBar(
              title: isStart ? 'Start time' : 'End time',
              onDone: () => Navigator.pop(c, true),
            ),
            SizedBox(
              height: 216,
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.time,
                minuteInterval: 15,
                initialDateTime: picked,
                onDateTimeChanged: (d) => picked = d,
              ),
            ),
          ],
        ),
      ),
    );
    if (ok ?? false) {
      setState(() {
        final mins = picked.hour * 60 + picked.minute;
        if (isStart) {
          _startMinutes = mins;
        } else {
          _endMinutes = mins;
        }
        _error = null;
      });
    }
  }

  Future<void> _submit() async {
    if (_endMinutes <= _startMinutes) {
      setState(() => _error = 'The end time must be after the start time.');
      return;
    }

    // BR-03 double-check: prevent overlapping slots or bookings on the same date.
    final List<Booking> bookings;
    setState(() {
      _checking = true;
      _error = null;
    });
    // Listened to, not just read: Riverpod pauses the silent retries of a
    // provider no visible screen listens to, so a failure would never arrive.
    final day = dayBookingsProvider(_day);
    // Otherwise trying again would only return the last failure.
    if (ref.read(day).hasError) ref.invalidate(day);
    final load = ref.listenManual(day.future, (_, _) {});
    try {
      bookings = await load.read();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = _isEditing
              ? 'Couldn’t save the slot. Please try again.'
              : 'Couldn’t add the slot. Please try again.',
        );
      }
      return;
    } finally {
      load.close();
      if (mounted) setState(() => _checking = false);
    }
    if (!mounted) return;
    final dayAppointments = [
      for (final b in bookings)
        if (mytDayOf(b.appointment.startAt) == _day) b.appointment,
    ];
    for (final a in dayAppointments) {
      if (!a.status.usesSlot) continue;
      final aStart = toMyt(a.startAt).hour * 60 + toMyt(a.startAt).minute;
      final aEnd = toMyt(a.endAt).hour * 60 + toMyt(a.endAt).minute;
      if (_startMinutes < aEnd && _endMinutes > aStart) {
        if (mounted) {
          setState(
            () => _error =
                'Overlaps with an existing booking (${formatTimeRange(a.startAt, a.endAt)}) on ${formatDate(_day)}.',
          );
        }
        return;
      }
    }

    final existingSlots = computeVisibleSlots(
      _day,
      dayAppointments,
      ref.read(uiOnlySlotsProvider),
    );
    for (final other in existingSlots) {
      if (widget.editing?.id == other.id) continue;
      if (_startMinutes < other.endMinutes &&
          _endMinutes > other.startMinutes) {
        if (mounted) {
          setState(
            () => _error =
                'Overlaps with an existing slot (${other.timeLabel}) on ${formatDate(_day)}.',
          );
        }
        return;
      }
    }

    final notifier = ref.read(uiOnlySlotsProvider.notifier);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (widget.editing case final existing?) {
      notifier.updateSlot(
        existing,
        mytDay: _day,
        startMinutes: _startMinutes,
        endMinutes: _endMinutes,
      );
      showSnack(messenger, 'Free slot updated.');
    } else {
      notifier.addSlot(
        mytDay: _day,
        startMinutes: _startMinutes,
        endMinutes: _endMinutes,
      );
      showSnack(messenger, 'Free slot added.');
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;

    Widget pickerField({
      required String label,
      required String value,
      required VoidCallback onTap,
    }) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: text.labelMedium?.copyWith(
            color: c.inkMuted,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Semantics(
          button: true,
          label: '$label: $value',
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 49),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: c.surfaceRaised,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: c.lineStrong),
              ),
              child: Row(
                children: [
                  Expanded(child: Text(value, style: text.labelLarge)),
                  Icon(
                    CupertinoIcons.chevron_down,
                    size: 16,
                    color: c.inkMuted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );

    return Scaffold(
      appBar: AppBar(title: Text(_isEditing ? 'Edit slot' : 'Add slot')),
      body: Readable(
        builder: (context, insets) => ListView(
          padding: insets,
          children: [
            Text('SCHEDULE / AVAILABILITY', style: text.labelSmall),
            const SizedBox(height: ManisSpace.s1),
            Text(
              _isEditing ? 'Edit availability' : 'New free slot',
              style: text.displayMedium,
            ),
            const SizedBox(height: ManisSpace.s1),
            Text(
              _isEditing
                  ? 'Update the date or time for this slot.'
                  : 'Open a time for customers to request.',
              style: text.bodySmall?.copyWith(fontSize: 13),
            ),
            const SizedBox(height: ManisSpace.s3),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(ManisSpace.s3),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    pickerField(
                      label: 'Date',
                      value: formatDate(_day),
                      onTap: _pickDate,
                    ),
                    const SizedBox(height: ManisSpace.s3),
                    pickerField(
                      label: 'Start time',
                      value: formatClock(
                        _startMinutes ~/ 60,
                        _startMinutes % 60,
                      ),
                      onTap: () => _pickTime(isStart: true),
                    ),
                    const SizedBox(height: ManisSpace.s3),
                    pickerField(
                      label: 'End time',
                      value: formatClock(_endMinutes ~/ 60, _endMinutes % 60),
                      onTap: () => _pickTime(isStart: false),
                    ),
                    const SizedBox(height: ManisSpace.s3),
                    Text(
                      _error ?? 'The end time must be after the start time.',
                      style: text.bodySmall?.copyWith(
                        color: _error != null ? c.danger : c.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: ManisSpace.s3),
            FilledButton(
              onPressed: _checking ? null : _submit,
              child: Text(
                _checking
                    ? 'Saving…'
                    : _isEditing
                    ? 'Save changes'
                    : 'Add slot',
              ),
            ),
            const SizedBox(height: ManisSpace.s3),
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop(),
              style: OutlinedButton.styleFrom(foregroundColor: c.action),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
  }
}

/// UI-02C · Manual Booking screen (tags created bookings with
/// `booking_source = 'Manual Booking'`).
class ManualBookingScreen extends ConsumerStatefulWidget {
  const ManualBookingScreen({super.key, required this.initialDay});

  final DateTime initialDay;

  @override
  ConsumerState<ManualBookingScreen> createState() =>
      _ManualBookingScreenState();
}

class _ManualBookingScreenState extends ConsumerState<ManualBookingScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();

  Customer? _selectedCustomer;
  Service? _selectedService;
  late DateTime _day;
  int _startMinutes = 10 * 60;
  var _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _day = widget.initialDay;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  int get _durationMinutes => _selectedService?.durationMax ?? 60;
  int get _endMinutes => _startMinutes + _durationMinutes;

  Future<void> _pickDate() async {
    var picked = DateTime(_day.year, _day.month, _day.day);
    final ok = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      builder: (c) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SheetBar(
              title: 'Booking date',
              onDone: () => Navigator.pop(c, true),
            ),
            SizedBox(
              height: 216,
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.date,
                initialDateTime: picked,
                minimumDate: DateTime(_day.year - 1),
                maximumDate: DateTime(_day.year + 1, 12, 31),
                onDateTimeChanged: (d) => picked = d,
              ),
            ),
          ],
        ),
      ),
    );
    if (ok ?? false) {
      setState(() {
        _day = DateTime.utc(picked.year, picked.month, picked.day);
        _error = null;
      });
    }
  }

  Future<void> _pickStartTime() async {
    var picked = DateTime(2026, 1, 1, _startMinutes ~/ 60, _startMinutes % 60);
    final ok = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      builder: (c) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SheetBar(title: 'Start time', onDone: () => Navigator.pop(c, true)),
            SizedBox(
              height: 216,
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.time,
                minuteInterval: 15,
                initialDateTime: picked,
                onDateTimeChanged: (d) => picked = d,
              ),
            ),
          ],
        ),
      ),
    );
    if (ok ?? false) {
      setState(() {
        _startMinutes = picked.hour * 60 + picked.minute;
        _error = null;
      });
    }
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final service = _selectedService;
    if (service == null) {
      setState(() => _error = 'Please select a service.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    final messenger = ScaffoldMessenger.of(context);
    try {
      final customer =
          _selectedCustomer ??
          await ref
              .read(customerRepositoryProvider)
              .findOrCreate(
                name: _nameCtrl.text.trim(),
                whatsappPhone: _phoneCtrl.text.trim(),
              );

      // Convert MYT date + minutes to UTC.
      final startUtc = DateTime.utc(
        _day.year,
        _day.month,
        _day.day,
        _startMinutes ~/ 60,
        _startMinutes % 60,
      ).subtract(const Duration(hours: 8));
      final endUtc = startUtc.add(Duration(minutes: _durationMinutes));

      final created = await ref
          .read(appointmentRepositoryProvider)
          .createManualBooking(
            customerId: customer.customerId,
            serviceId: service.serviceId,
            startAt: startUtc,
            endAt: endUtc,
          );

      invalidateBookings(ref, created);
      invalidateCustomer(ref, customer.customerId);

      if (mounted) {
        showSnack(messenger, 'Manual booking added for ${customer.name}.');
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = formatErrorMessage(
            e,
            "Couldn't save booking. Check your connection.",
          );
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    final customersValue = ref.watch(customersProvider);
    final servicesValue = ref.watch(servicesProvider);
    final customers = customersValue.value ?? const <Customer>[];
    final services = [
      for (final s in servicesValue.value ?? const <Service>[])
        if (s.isActive) s,
    ];
    final online = ref.watch(onlineProvider);

    Widget label(String s) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        s,
        style: text.labelMedium?.copyWith(
          color: c.inkMuted,
          fontWeight: FontWeight.w600,
        ),
      ),
    );

    Widget pickerBox({required String value, required VoidCallback onTap}) =>
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 49),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: c.surfaceRaised,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: c.lineStrong),
            ),
            child: Row(
              children: [
                Expanded(child: Text(value, style: text.labelLarge)),
                Icon(CupertinoIcons.chevron_down, size: 16, color: c.inkMuted),
              ],
            ),
          ),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Manual booking')),
      body: Readable(
        builder: (context, insets) => Form(
          key: _formKey,
          child: ListView(
            padding: insets,
            children: [
              Text('SCHEDULE / WALK-IN OR DIRECT', style: text.labelSmall),
              const SizedBox(height: ManisSpace.s1),
              Text('New manual booking', style: text.displayMedium),
              const SizedBox(height: ManisSpace.s1),
              Text(
                'Record a confirmed booking directly onto the schedule.',
                style: text.bodySmall?.copyWith(fontSize: 13),
              ),
              const SizedBox(height: ManisSpace.s3),
              // A new customer can still be typed in below.
              if (!customersValue.hasValue) ...[
                AsyncView(
                  subject: 'customers',
                  value: customersValue,
                  onRetry: () => ref.invalidate(customersProvider),
                  builder: (_) => const SizedBox.shrink(),
                ),
                const SizedBox(height: ManisSpace.s3),
              ],
              if (!servicesValue.hasValue) ...[
                AsyncView(
                  subject: 'services',
                  value: servicesValue,
                  onRetry: () => ref.invalidate(servicesProvider),
                  builder: (_) => const SizedBox.shrink(),
                ),
                const SizedBox(height: ManisSpace.s3),
              ],
              OutOfDateNotice(
                show: isOutOfDate(customersValue) || isOutOfDate(servicesValue),
                onRetry: customersValue.isLoading || servicesValue.isLoading
                    ? null
                    : () => ref
                        ..invalidate(customersProvider)
                        ..invalidate(servicesProvider),
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(ManisSpace.s3),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (customers.isNotEmpty) ...[
                        label('Existing customer (optional)'),
                        DropdownButtonFormField<Customer?>(
                          initialValue: _selectedCustomer,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            hintText: 'New walk-in customer',
                          ),
                          items: [
                            const DropdownMenuItem<Customer?>(
                              value: null,
                              child: Text('New customer'),
                            ),
                            for (final cust in customers)
                              DropdownMenuItem<Customer?>(
                                value: cust,
                                child: Text(
                                  cust.whatsappPhone.isEmpty
                                      ? cust.name
                                      : '${cust.name} (${cust.whatsappPhone})',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (cust) {
                            setState(() {
                              _selectedCustomer = cust;
                              if (cust != null) {
                                _nameCtrl.text = cust.name;
                                _phoneCtrl.text = cust.whatsappPhone;
                              } else {
                                _nameCtrl.clear();
                                _phoneCtrl.clear();
                              }
                            });
                          },
                        ),
                        const SizedBox(height: ManisSpace.s3),
                      ],
                      label('Customer name'),
                      TextFormField(
                        controller: _nameCtrl,
                        enabled: _selectedCustomer == null,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          hintText: 'e.g. Aina Sofea',
                        ),
                        validator: (v) => (v?.trim().isEmpty ?? true)
                            ? 'Enter customer name.'
                            : null,
                      ),
                      const SizedBox(height: ManisSpace.s3),
                      label('WhatsApp number'),
                      TextFormField(
                        controller: _phoneCtrl,
                        enabled: _selectedCustomer == null,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          hintText: '+60 1X-XXX XXXX',
                        ),
                        validator: (v) =>
                            RegExp(r'\d').allMatches(v ?? '').length < 7
                            ? 'Enter a valid phone number.'
                            : null,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: ManisSpace.s3),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(ManisSpace.s3),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      label('Service'),
                      DropdownButtonFormField<Service>(
                        initialValue: _selectedService,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          hintText: 'Select service',
                        ),
                        items: [
                          for (final s in services)
                            DropdownMenuItem<Service>(
                              value: s,
                              child: Text(
                                '${s.name} · ${formatRm(s.priceRm)} (${s.durationMax}m)',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (s) => setState(() {
                          _selectedService = s;
                          _error = null;
                        }),
                        validator: (v) =>
                            v == null ? 'Select a service.' : null,
                      ),
                      const SizedBox(height: ManisSpace.s3),
                      label('Date'),
                      pickerBox(value: formatDate(_day), onTap: _pickDate),
                      const SizedBox(height: ManisSpace.s3),
                      label('Start time'),
                      pickerBox(
                        value:
                            '${formatClock(_startMinutes ~/ 60, _startMinutes % 60)} '
                            '(ends ${formatClock(_endMinutes ~/ 60, _endMinutes % 60)})',
                        onTap: _pickStartTime,
                      ),
                    ],
                  ),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: ManisSpace.s3),
                Text(_error!, style: text.bodySmall?.copyWith(color: c.danger)),
              ],
              const SizedBox(height: ManisSpace.s3),
              FilledButton(
                onPressed: online && !_saving ? _submit : null,
                child: Text(_saving ? 'Saving…' : 'Confirm manual booking'),
              ),
              const SizedBox(height: ManisSpace.s2),
              OutlinedButton(
                onPressed: _saving ? null : () => Navigator.of(context).pop(),
                style: OutlinedButton.styleFrom(foregroundColor: c.action),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
