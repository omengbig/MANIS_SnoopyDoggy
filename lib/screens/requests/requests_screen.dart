import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/manis_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/appointment.dart';
import '../../models/customer_message.dart';
import '../../models/enums.dart';
import '../../providers/data_providers.dart';
import '../../repositories/repositories.dart';
import '../../repositories/supabase_repositories.dart';
import '../../services/customer_notice.dart';
import '../../widgets/async_view.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/readable.dart';
import '../../widgets/status_label.dart';
import '../schedule/slot_management.dart';

enum _NoticeKind { confirmed, rejected }

class _RequestNotice {
  const _RequestNotice({
    required this.kind,
    required this.title,
    required this.subtitle,
  });

  final _NoticeKind kind;
  final String title;
  final String subtitle;
}

String? _present(String? s) =>
    (s == null || s.trim().isEmpty) ? null : s.trim();

String _slot(DateTime start, DateTime end) =>
    '${formatDate(toMyt(start))} · ${formatTimeRange(start, end)}';

/// UI-03 Appointment requests (FR-10, BR-05–BR-07), laid out after Figma
/// frames `155:9` (list), `155:205` (accepted), `269:2581` (rejected) and
/// `367:422` (reschedule). One inbox for new bookings, cancellations and
/// reschedules, each card tagged with its request type.
class RequestsScreen extends ConsumerStatefulWidget {
  const RequestsScreen({super.key});

  @override
  ConsumerState<RequestsScreen> createState() => _RequestsScreenState();
}

class _RequestsScreenState extends ConsumerState<RequestsScreen> {
  _RequestNotice? _notice;

  void _setNotice(_RequestNotice notice) {
    if (mounted) setState(() => _notice = notice);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(appointmentsRealtimeProvider);
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    final value = ref.watch(pendingBookingsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Appointment requests')),
      body: AsyncView(
        subject: 'requests',
        value: value,
        onRetry: () => ref.invalidate(pendingBookingsProvider),
        builder: (requests) {
          final countLabel =
              '${requests.length} new '
              '${requests.length == 1 ? 'booking' : 'bookings'}';

          return Readable(
            builder: (_, insets) => PullToRefresh(
              onRefresh: () => ref.refresh(pendingBookingsProvider.future),
              child: ListView(
                padding: insets,
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  Text('BOOKING INBOX', style: text.labelSmall),
                  const SizedBox(height: ManisSpace.s1),
                  Text(countLabel, style: text.displayMedium),
                  const SizedBox(height: ManisSpace.s1),
                  Text(
                    'Review requests.',
                    style: text.bodySmall?.copyWith(fontSize: 13),
                  ),
                  if (_notice case final n?
                      when n.kind == _NoticeKind.confirmed) ...[
                    const SizedBox(height: ManisSpace.s3),
                    _ConfirmedNoticeBanner(notice: n),
                  ],
                  const SizedBox(height: ManisSpace.s3),
                  if (requests.isEmpty)
                    const EmptyState(
                      'No new requests',
                      hint: 'Pull down to check for new requests.',
                    )
                  else ...[
                    if (requests.any((b) => b.customer.profile.loadFailed)) ...[
                      AllergyUnavailableCard(
                        onRetry: value.isLoading
                            ? null
                            : () => reloadProfiles(ref),
                      ),
                      const SizedBox(height: ManisSpace.s3),
                    ],
                    Padding(
                      padding: const EdgeInsets.only(bottom: ManisSpace.s2),
                      child: Semantics(
                        header: true,
                        child: Text(
                          'New Booking',
                          style: text.titleSmall?.copyWith(fontSize: 17),
                        ),
                      ),
                    ),
                    for (final b in requests)
                      Padding(
                        padding: const EdgeInsets.only(bottom: ManisSpace.s3),
                        child: _RequestCard(
                          b,
                          key: ValueKey(b.appointment.appointmentId),
                          onNotice: _setNotice,
                        ),
                      ),
                  ],
                  const SizedBox(height: ManisSpace.s2),
                  Semantics(
                    button: true,
                    label: 'Create manual booking',
                    child: Material(
                      color: c.blush,
                      borderRadius: BorderRadius.circular(15),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                ManualBookingScreen(initialDay: todayMyt()),
                          ),
                        ),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: Center(
                            child: Text(
                              '+ Create manual booking',
                              style: text.labelLarge?.copyWith(
                                color: c.inkOnBlush,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_notice case final n?
                      when n.kind == _NoticeKind.rejected) ...[
                    const SizedBox(height: ManisSpace.s3),
                    _RejectedNoticeBanner(notice: n),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ConfirmedNoticeBanner extends StatelessWidget {
  const _ConfirmedNoticeBanner({required this.notice});
  final _RequestNotice notice;

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: c.successSoft,
        borderRadius: BorderRadius.circular(15),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            notice.title,
            style: text.labelMedium?.copyWith(
              color: c.success,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            notice.subtitle,
            style: text.bodySmall?.copyWith(color: c.success),
          ),
        ],
      ),
    );
  }
}

class _RejectedNoticeBanner extends StatelessWidget {
  const _RejectedNoticeBanner({required this.notice});
  final _RequestNotice notice;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF44263A),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            notice.title,
            style: text.labelLarge?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            notice.subtitle,
            style: text.bodySmall?.copyWith(color: const Color(0xFFF8E5EE)),
          ),
        ],
      ),
    );
  }
}

/// What the owner is asked to approve; drives the pill, buttons and dialogs.
enum _Kind {
  booking('New Booking', Tone.warning),
  cancellation('Cancellation', Tone.blush),
  reschedule('Reschedule', Tone.warning);

  const _Kind(this.label, this.tone);
  final String label;
  final Tone tone;

  static _Kind of(AppointmentStatus s) => switch (s) {
    AppointmentStatus.cancellationRequested => cancellation,
    AppointmentStatus.rescheduleRequested => reschedule,
    _ => booking,
  };
}

class _RequestCard extends ConsumerStatefulWidget {
  const _RequestCard(this.booking, {super.key, required this.onNotice});
  final Booking booking;
  final ValueChanged<_RequestNotice> onNotice;

  @override
  ConsumerState<_RequestCard> createState() => _RequestCardState();
}

class _RequestCardState extends ConsumerState<_RequestCard> {
  var _saving = false;

  _Kind get _kind => _Kind.of(widget.booking.appointment.status);

  Future<void> _decide({required bool accept}) async {
    final b = widget.booking;
    final a = b.appointment;
    final repo = ref.read(appointmentRepositoryProvider);
    Future<Appointment> moveTo(AppointmentStatus s) =>
        repo.changeStatus(a.appointmentId, s);
    final slot = _slot(a.startAt, a.endAt);
    final newSlot = switch ((a.requestedStartAt, a.requestedEndAt)) {
      (final s?, final e?) => _slot(s, e),
      _ => 'the requested time',
    };
    final name = b.customer.name;
    final (
      title,
      message,
      label,
      destructive,
      run,
      done,
      event,
      notice,
    ) = switch ((_kind, accept)) {
      (_Kind.booking, true) => (
        'Accept $name’s booking?',
        null,
        'Accept booking',
        false,
        () => moveTo(AppointmentStatus.confirmed),
        "Accepted $name's booking",
        CustomerMessageEvent.confirmed,
        _RequestNotice(
          kind: _NoticeKind.confirmed,
          title: '$name’s booking is confirmed',
          subtitle: '${b.service.name} · $slot',
        ),
      ),
      (_Kind.booking, false) => (
        'Reject $name’s booking request?',
        'This will cancel the request, free the slot and notify $name on '
            'WhatsApp.',
        'Reject request',
        true,
        () => moveTo(AppointmentStatus.cancelled),
        "Rejected $name's request. Slot freed",
        CustomerMessageEvent.rejected,
        _RequestNotice(
          kind: _NoticeKind.rejected,
          title: 'Request rejected',
          subtitle: '$name’s request was cancelled.',
        ),
      ),
      // A cancellation card has only Confirm Cancellation (Figma).
      (_Kind.cancellation, _) => (
        'Cancel $name’s booking?',
        'This will cancel the booking, free the slot and notify $name on '
            'WhatsApp.',
        'Cancel booking',
        true,
        () => moveTo(AppointmentStatus.cancelled),
        "Cancelled $name's booking. Slot freed",
        CustomerMessageEvent.cancellationApproved,
        _RequestNotice(
          kind: _NoticeKind.rejected,
          title: 'Cancellation confirmed',
          subtitle: '$name’s booking was cancelled.',
        ),
      ),
      (_Kind.reschedule, true) => (
        'Reschedule $name’s booking?',
        'This will move the booking and notify $name on WhatsApp.',
        'Reschedule',
        false,
        () => repo.approveReschedule(a.appointmentId),
        "Rescheduled $name's booking",
        CustomerMessageEvent.rescheduleApproved,
        _RequestNotice(
          kind: _NoticeKind.confirmed,
          title: '$name’s booking is rescheduled',
          subtitle: '${b.service.name} · $newSlot',
        ),
      ),
      (_Kind.reschedule, false) => (
        'Reject $name’s reschedule request?',
        'The booking keeps its current time and $name is notified on '
            'WhatsApp.',
        'Reject request',
        false,
        () => moveTo(AppointmentStatus.confirmed),
        "Rejected $name's reschedule. Booking unchanged",
        CustomerMessageEvent.rescheduleDeclined,
        _RequestNotice(
          kind: _NoticeKind.rejected,
          title: 'Reschedule rejected',
          subtitle: '$name’s booking stays at $slot.',
        ),
      ),
    };

    final ok = await confirmAction(
      context,
      eyebrow: _kind == _Kind.cancellation
          ? 'CONFIRM CANCELLATION'
          : 'CONFIRM BOOKING',
      title: title,
      subject: b.service.name,
      detail: slot,
      requested: _kind == _Kind.reschedule ? newSlot : null,
      message: message,
      confirmLabel: label,
      cancelLabel: _kind == _Kind.booking && accept ? 'Cancel' : 'Keep request',
      destructive: destructive,
    );
    if (!ok || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final messages = ref.read(customerMessageRepositoryProvider);
    setState(() => _saving = true);
    try {
      final updated = await run();
      widget.onNotice(notice);
      invalidateBookings(ref, a);
      // A reschedule also lands on a new day.
      invalidateBookings(ref, updated);
      // Not awaited: the owner can carry on while the bot sends it.
      unawaited(
        notifyCustomer(
          messenger: messenger,
          repo: messages,
          appointmentId: a.appointmentId,
          event: event,
          done: done,
        ),
      );
    } on SlotTakenException {
      invalidateBookings(ref, a);
      showSnack(
        messenger,
        'That time is no longer free. Reject the request, or ask '
        '${b.customer.name} for another time.',
      );
    } on StateError {
      invalidateBookings(ref, a);
      showSnack(
        messenger,
        "${b.customer.name}'s request was already updated. The list is refreshed.",
      );
    } catch (e) {
      showSnack(
        messenger,
        formatErrorMessage(
          e,
          "Couldn't save. Check your connection and try again.",
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.booking;
    final a = b.appointment;
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    final enabled = !_saving && ref.watch(onlineProvider);
    final allergy = _present(b.customer.profile.allergyAlert);
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 18;
    final kind = _kind;

    final rejectButton = OutlinedButton(
      onPressed: enabled ? () => _decide(accept: false) : null,
      style: OutlinedButton.styleFrom(foregroundColor: c.action),
      child: const Text('Reject'),
    );
    final acceptButton = FilledButton(
      onPressed: enabled ? () => _decide(accept: true) : null,
      child: Text(switch (kind) {
        _Kind.booking => 'Accept',
        _Kind.cancellation => 'Confirm Cancellation',
        _Kind.reschedule => 'Confirm Reschedule',
      }, textAlign: TextAlign.center),
    );

    Widget box(Color bg, List<Widget> children) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(15),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(ManisSpace.s3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _slot(a.startAt, a.endAt),
              style: text.labelMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: ManisSpace.s2,
              runSpacing: 4,
              children: [
                Text(
                  b.customer.name,
                  style: text.titleSmall?.copyWith(fontSize: 17),
                ),
                StatusLabel(kind.label, tone: kind.tone),
              ],
            ),
            const SizedBox(height: 2),
            Text(b.service.name, style: text.bodySmall),
            if (kind == _Kind.reschedule &&
                a.requestedStartAt != null &&
                a.requestedEndAt != null) ...[
              const SizedBox(height: 8),
              box(c.warningSoft, [
                Text(
                  'Requested Schedule:',
                  style: text.labelMedium?.copyWith(
                    color: c.warning,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  formatDate(toMyt(a.requestedStartAt!)),
                  style: text.bodySmall?.copyWith(color: c.ink),
                ),
                Text(
                  formatTimeRange(a.requestedStartAt!, a.requestedEndAt!),
                  style: text.labelLarge?.copyWith(
                    color: c.ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ]),
            ],
            const SizedBox(height: 8),
            box(c.dangerSoft, [
              Text(
                'Allergy alert',
                style: text.labelMedium?.copyWith(
                  color: c.danger,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                allergy != null
                    ? '$allergy sensitivity recorded.'
                    : b.customer.profile.loadFailed
                    ? 'Allergy information unavailable.'
                    : 'Allergy information not provided.',
                style: text.bodySmall?.copyWith(color: c.ink),
              ),
            ]),
            const SizedBox(height: 10),
            if (kind == _Kind.cancellation)
              acceptButton
            else if (largeText)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  acceptButton,
                  const SizedBox(height: ManisSpace.s2),
                  rejectButton,
                ],
              )
            else
              Row(
                children: [
                  Expanded(child: rejectButton),
                  const SizedBox(width: ManisSpace.s2),
                  Expanded(child: acceptButton),
                ],
              ),
            if (_saving) ...[
              const SizedBox(height: ManisSpace.s2),
              Center(
                child: Semantics(
                  label: 'Saving',
                  child: const CupertinoActivityIndicator(),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
