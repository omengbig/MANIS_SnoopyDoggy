import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../../core/theme/manis_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/customer.dart';
import '../../models/enums.dart';
import '../../providers/data_providers.dart';
import '../../widgets/async_view.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/readable.dart';
import '../../widgets/status_label.dart';
import 'customers_screen.dart' show present;

/// UI-06B Customer profile (`24:5`), `Edit profile and notes` (`27:5`),
/// `Delete this Customer Profile?` (`273:289`), and `Booking Receipt`
/// (`264:146`, `268:1846`).
class CustomerDetailScreen extends ConsumerStatefulWidget {
  const CustomerDetailScreen({super.key, required this.customerId});
  final String customerId;

  @override
  ConsumerState<CustomerDetailScreen> createState() =>
      _CustomerDetailScreenState();
}

class _CustomerDetailScreenState extends ConsumerState<CustomerDetailScreen> {
  @override
  Widget build(BuildContext context) {
    final value = ref.watch(customerProvider(widget.customerId));
    return Scaffold(
      appBar: AppBar(title: const Text('Customer profile')),
      body: AsyncView(
        subject: 'customer',
        value: value,
        onRetry: () => ref.invalidate(customerProvider(widget.customerId)),
        builder: (c) => c == null
            ? const EmptyState('Customer not found')
            : _body(context, c),
      ),
    );
  }

  Widget _body(BuildContext context, Customer c) {
    final text = Theme.of(context).textTheme;
    final colors = ManisColors.of(context);
    final history = ref.watch(customerHistoryProvider(c.customerId));
    final bookings = history.value ?? const <Booking>[];
    final visits = history.value
        ?.where((b) => b.appointment.status == AppointmentStatus.completed)
        .length;
    final allergy = present(c.profile.allergyAlert);
    final shape = present(c.profile.preferredNailShape);
    final notes = present(c.profile.treatmentNotes);
    final loadFailed = c.profile.loadFailed;
    final retrying = ref.watch(customerProvider(c.customerId)).isLoading;
    final online = ref.watch(onlineProvider);

    return Readable(
      builder: (context, insets) => PullToRefresh(
        onRefresh: () async {
          ref
            ..invalidate(customerHistoryProvider(c.customerId))
            ..invalidate(customerSalesProvider(c.customerId));
          return ref.refresh(customerProvider(c.customerId).future);
        },
        child: ListView(
          padding: insets,
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            Text('CUSTOMER PROFILE', style: text.labelSmall),
            const SizedBox(height: ManisSpace.s1),
            Text(c.name, style: text.displayMedium),
            const SizedBox(height: ManisSpace.s1),
            Text(
              'WhatsApp: '
              '${c.whatsappPhone.isEmpty ? 'Not given' : c.whatsappPhone}',
              style: text.bodySmall?.copyWith(fontSize: 13),
            ),
            const SizedBox(height: 2),
            Text(
              'Completed visits: ${visits == null ? '…' : '$visits'}',
              style: text.bodySmall,
            ),
            const SizedBox(height: ManisSpace.s3),
            if (allergy != null)
              Container(
                padding: const EdgeInsets.all(ManisSpace.s3),
                decoration: BoxDecoration(
                  color: colors.dangerSoft,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Allergy alert',
                      style: text.labelLarge?.copyWith(
                        color: colors.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: ManisSpace.s1),
                    Text(allergy, style: text.bodyMedium),
                  ],
                ),
              )
            else if (loadFailed)
              AllergyUnavailableCard(
                onRetry: retrying ? null : () => reloadProfiles(ref),
              )
            else
              // Blank means nobody recorded it, not that there are none.
              const Align(
                alignment: Alignment.centerLeft,
                child: StatusLabel('Allergy information not provided.'),
              ),
            const SizedBox(height: ManisSpace.s3),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(ManisSpace.s3),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Treatment notes',
                      style: text.titleSmall?.copyWith(fontSize: 16),
                    ),
                    const SizedBox(height: ManisSpace.s1),
                    Text(
                      'Preferred nail shape: '
                      '${shape ?? (loadFailed ? 'Unavailable' : 'Not set')}',
                      style: text.labelMedium?.copyWith(
                        color: colors.action,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: ManisSpace.s1),
                    Text(
                      notes ??
                          (loadFailed ? 'Notes unavailable.' : 'No notes yet.'),
                      style: text.bodyMedium?.copyWith(color: colors.inkMuted),
                    ),
                    const SizedBox(height: ManisSpace.s3),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colors.action,
                        side: BorderSide(color: colors.lineStrong),
                      ),
                      // Editing blanks that only failed to load would
                      // overwrite the real allergy and notes.
                      onPressed: online && !loadFailed
                          ? () => editCustomer(context, ref, c)
                          : null,
                      child: const Text('Edit profile and notes'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: ManisSpace.s3),
            _ReceiptNailArtGalleryCard(
              customerId: c.customerId,
              bookings: bookings,
            ),
            const SizedBox(height: ManisSpace.s4),
            Semantics(
              header: true,
              child: Text(
                'Booking history',
                style: text.titleSmall?.copyWith(fontSize: 17),
              ),
            ),
            const SizedBox(height: ManisSpace.s2),
            AsyncView(
              subject: 'booking history',
              value: history,
              onRetry: () =>
                  ref.invalidate(customerHistoryProvider(c.customerId)),
              builder: (list) => list.isEmpty
                  ? const EmptyState('No visits yet')
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final b in list) ...[
                          _BookingHistoryCard(booking: b),
                          const SizedBox(height: ManisSpace.s2),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReceiptPhotoItem {
  const _ReceiptPhotoItem({
    required this.imageUrl,
    required this.serviceName,
    required this.paidAt,
    required this.saleId,
  });

  final String imageUrl;
  final String serviceName;
  final DateTime paidAt;
  final String saleId;
}

class _ReceiptNailArtGalleryCard extends ConsumerWidget {
  const _ReceiptNailArtGalleryCard({
    required this.customerId,
    required this.bookings,
  });

  final String customerId;
  final List<Booking> bookings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    final salesAsync = ref.watch(customerSalesProvider(customerId));
    if (!salesAsync.hasValue) {
      return AsyncView(
        subject: 'nail-art gallery',
        value: salesAsync,
        onRetry: () => ref.invalidate(customerSalesProvider(customerId)),
        builder: (_) => const SizedBox.shrink(),
      );
    }
    final bookingById = {
      for (final b in bookings) b.appointment.appointmentId: b,
    };

    final photos = <_ReceiptPhotoItem>[
      for (final s in salesAsync.requireValue)
        if (s.imageUrl != null && s.imageUrl!.trim().isNotEmpty)
          _ReceiptPhotoItem(
            imageUrl: s.imageUrl!.trim(),
            serviceName:
                bookingById[s.appointmentId]?.service.name ?? 'Nail Service',
            paidAt: s.paidAt,
            saleId: s.saleId,
          ),
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(ManisSpace.s3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Nail-art gallery',
                  style: text.titleSmall?.copyWith(fontSize: 16),
                ),
                if (photos.isNotEmpty)
                  Text(
                    '${photos.length} ${photos.length == 1 ? 'photo' : 'photos'}',
                    style: text.bodySmall,
                  ),
              ],
            ),
            const SizedBox(height: ManisSpace.s1),
            OutOfDateNotice(
              show: isOutOfDate(salesAsync),
              onRetry: salesAsync.isLoading
                  ? null
                  : () => ref.invalidate(customerSalesProvider(customerId)),
            ),
            if (photos.isEmpty)
              Text(
                'No nail-art photos yet. Photos attached to completed '
                'receipts will appear here.',
                style: text.bodySmall,
              )
            else
              SizedBox(
                height: 150,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: photos.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(width: ManisSpace.s2),
                  itemBuilder: (context, index) {
                    final item = photos[index];
                    final dateMyt = toMyt(item.paidAt);
                    return Semantics(
                      button: true,
                      label: 'View ${item.serviceName} nail art photo',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(ManisRadius.sm),
                        onTap: () => showDialog<void>(
                          context: context,
                          builder: (_) => _NailArtDetailDialog(item: item),
                        ),
                        child: SizedBox(
                          width: 132,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(
                                    ManisRadius.sm,
                                  ),
                                  child: Image.network(
                                    item.imageUrl,
                                    width: 132,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => Container(
                                      color: colors.blushSoft,
                                      alignment: Alignment.center,
                                      child: Icon(
                                        CupertinoIcons.photo,
                                        color: colors.inkMuted,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                item.serviceName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(formatDate(dateMyt), style: text.bodySmall),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _NailArtDetailDialog extends StatefulWidget {
  const _NailArtDetailDialog({required this.item});
  final _ReceiptPhotoItem item;

  @override
  State<_NailArtDetailDialog> createState() => _NailArtDetailDialogState();
}

class _NailArtDetailDialogState extends State<_NailArtDetailDialog> {
  var _saving = false;

  Future<void> _saveImage() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      final response = await http.get(Uri.parse(widget.item.imageUrl));
      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode}');
      }
      final fileName =
          'MANIS_${widget.item.saleId}_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final dir = Directory.systemTemp;
      final file = File('${dir.path}/$fileName');
      await file.writeAsBytes(response.bodyBytes);
      if (mounted) {
        showSnack(messenger, 'Image saved (${file.path})');
      }
    } catch (_) {
      if (mounted) {
        showSnack(messenger, "Couldn't save image. Check your connection.");
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    final dateMyt = toMyt(widget.item.paidAt);

    return Dialog(
      backgroundColor: c.surfaceRaised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(15),
        side: BorderSide(color: c.line),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(ManisSpace.s3),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.item.serviceName, style: text.titleSmall),
                        Text(formatDate(dateMyt), style: text.bodySmall),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(CupertinoIcons.xmark),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: ManisSpace.s2),
              ClipRRect(
                borderRadius: BorderRadius.circular(ManisRadius.md),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 360),
                  child: InteractiveViewer(
                    minScale: 1.0,
                    maxScale: 4.0,
                    child: Image.network(
                      widget.item.imageUrl,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: ManisSpace.s3),
              FilledButton.icon(
                onPressed: _saving ? null : _saveImage,
                icon: const Icon(CupertinoIcons.arrow_down_to_line),
                label: Text(_saving ? 'Saving…' : 'Save image'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BookingHistoryCard extends StatelessWidget {
  const _BookingHistoryCard({required this.booking});
  final Booking booking;

  @override
  Widget build(BuildContext context) {
    final colors = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    final startMyt = toMyt(booking.appointment.startAt);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          ManisSpace.s3,
          ManisSpace.s3,
          ManisSpace.s3,
          ManisSpace.s1,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: ManisSpace.s2,
              runSpacing: ManisSpace.s1,
              children: [
                Text(booking.service.name, style: text.titleSmall),
                StatusLabel.appointment(booking.appointment.status),
              ],
            ),
            const SizedBox(height: ManisSpace.s1),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: ManisSpace.s2,
              runSpacing: ManisSpace.s1,
              children: [
                Text(
                  '${formatDate(startMyt)} · '
                  '${formatTime(booking.appointment.startAt)}',
                  style: text.bodySmall,
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(64, 48),
                    foregroundColor: colors.action,
                    padding: const EdgeInsets.symmetric(
                      horizontal: ManisSpace.s2,
                    ),
                  ),
                  onPressed: () =>
                      Navigator.of(context, rootNavigator: true).push<void>(
                        MaterialPageRoute(
                          builder: (_) =>
                              CustomerReceiptScreen(booking: booking),
                        ),
                      ),
                  child: const Text('View receipt ›'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Shows the Figma `273:289` `Delete this Customer Profile?` modal dialog.
Future<bool> showDeleteCustomerDialog(
  BuildContext context, {
  required String customerName,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final c = ManisColors.of(ctx);
      final text = Theme.of(ctx).textTheme;
      final largeText = MediaQuery.textScalerOf(ctx).scale(14) > 18;

      final cancelBtn = OutlinedButton(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.action,
          side: BorderSide(color: c.lineStrong),
        ),
        onPressed: () => Navigator.pop(ctx, false),
        child: const Text('Cancel'),
      );
      final confirmBtn = FilledButton(
        onPressed: () => Navigator.pop(ctx, true),
        child: const Text('Confirm'),
      );

      return Dialog(
        backgroundColor: c.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(15),
          side: BorderSide(color: c.line),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('CUSTOMER PROFILE', style: text.labelSmall),
                const SizedBox(height: ManisSpace.s2),
                Text(
                  'Delete this Customer Profile?',
                  style: text.headlineSmall?.copyWith(fontSize: 21),
                ),
                const SizedBox(height: ManisSpace.s2),
                Text(customerName, style: text.titleSmall),
                const SizedBox(height: ManisSpace.s2),
                Text(
                  'Deleting this customer’s profile will remove the customer’s '
                  'name, phone number, and profile notes.',
                  style: text.bodySmall?.copyWith(fontSize: 13),
                ),
                const SizedBox(height: ManisSpace.s4),
                if (largeText) ...[
                  confirmBtn,
                  const SizedBox(height: ManisSpace.s2),
                  cancelBtn,
                ] else
                  Row(
                    children: [
                      Expanded(child: cancelBtn),
                      const SizedBox(width: ManisSpace.s2),
                      Expanded(child: confirmBtn),
                    ],
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
  return ok ?? false;
}

/// Opens the edit form, which stays open until the save succeeds (D13).
/// Returns the saved customer, or null if the owner left without saving.
Future<Customer?> editCustomer(
  BuildContext context,
  WidgetRef ref,
  Customer customer,
) {
  final messenger = ScaffoldMessenger.of(context);
  Future<bool> save(Customer edited) async {
    try {
      await ref.read(customerRepositoryProvider).save(edited);
      invalidateCustomer(ref, edited.customerId);
      showSnack(messenger, 'Saved notes for ${edited.name}.');
      return true;
    } on ArgumentError catch (e) {
      showSnack(messenger, '${e.message}');
    } catch (e) {
      showSnack(
        messenger,
        formatErrorMessage(
          e,
          "Couldn't save. Check your connection and try again.",
        ),
      );
    }
    return false;
  }

  return Navigator.of(context, rootNavigator: true).push<Customer>(
    MaterialPageRoute(
      builder: (_) => CustomerEditScreen(customer: customer, onSave: save),
    ),
  );
}

/// UI-06C Full-page `Edit profile and notes` screen (`27:5`).
class CustomerEditScreen extends StatefulWidget {
  const CustomerEditScreen({
    super.key,
    required this.customer,
    required this.onSave,
  });
  final Customer customer;

  /// Saves and returns true, or says what went wrong and returns false.
  final Future<bool> Function(Customer edited) onSave;

  @override
  State<CustomerEditScreen> createState() => _CustomerEditScreenState();
}

class _CustomerEditScreenState extends State<CustomerEditScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.customer.name);
  late final _phone = TextEditingController(
    text: widget.customer.whatsappPhone,
  );
  late final _shape = TextEditingController(
    text: widget.customer.profile.preferredNailShape ?? '',
  );
  late final _allergy = TextEditingController(
    text: widget.customer.profile.allergyAlert ?? '',
  );
  late final _notes = TextEditingController(
    text: widget.customer.profile.treatmentNotes ?? '',
  );

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _shape.dispose();
    _allergy.dispose();
    _notes.dispose();
    super.dispose();
  }

  var _saving = false;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final edited = Customer(
      customerId: widget.customer.customerId,
      name: _name.text.trim(),
      whatsappPhone: _phone.text.trim(),
      profile: CustomerProfile(
        preferredNailShape: present(_shape.text),
        allergyAlert: present(_allergy.text),
        treatmentNotes: present(_notes.text),
      ),
    );
    setState(() => _saving = true);
    final saved = await widget.onSave(edited);
    if (!mounted) return;
    setState(() => _saving = false);
    // Not if the owner already went back while it was saving.
    if (saved && (ModalRoute.isCurrentOf(context) ?? false)) {
      Navigator.pop(context, edited);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;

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

    return Scaffold(
      appBar: AppBar(title: const Text('Edit profile and notes')),
      body: Readable(
        builder: (_, insets) => Form(
          key: _form,
          child: ListView(
            padding: insets,
            children: [
              Text('CUSTOMER PROFILE', style: text.labelSmall),
              const SizedBox(height: ManisSpace.s1),
              Text(widget.customer.name, style: text.displayMedium),
              const SizedBox(height: ManisSpace.s3),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(ManisSpace.s3),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      label('Full name'),
                      TextFormField(
                        key: const ValueKey('customer_name_field'),
                        controller: _name,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          hintText: 'Customer full name',
                          hintStyle: text.bodyMedium?.copyWith(
                            color: c.inkMuted,
                          ),
                        ),
                        validator: (v) => (v?.trim().isEmpty ?? true)
                            ? 'Enter a customer name.'
                            : null,
                      ),
                      const SizedBox(height: ManisSpace.s3),
                      label('WhatsApp number'),
                      TextFormField(
                        key: const ValueKey('customer_phone_field'),
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          hintText: '+60 1X-XXX XXXX',
                          hintStyle: text.bodyMedium?.copyWith(
                            color: c.inkMuted,
                          ),
                        ),
                        validator: (v) =>
                            RegExp(r'\d').allMatches(v ?? '').length < 7
                            ? 'Enter a valid WhatsApp number.'
                            : null,
                      ),
                      const SizedBox(height: ManisSpace.s3),
                      label('Preferred nail shape'),
                      TextFormField(
                        key: const ValueKey('customer_shape_field'),
                        controller: _shape,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          hintText: 'e.g. Almond, Square',
                          hintStyle: text.bodyMedium?.copyWith(
                            color: c.inkMuted,
                          ),
                        ),
                      ),
                      const SizedBox(height: ManisSpace.s3),
                      label('Allergies'),
                      TextFormField(
                        key: const ValueKey('customer_allergy_field'),
                        controller: _allergy,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.next,
                        minLines: 2,
                        maxLines: 4,
                        decoration: InputDecoration(
                          hintText: 'e.g. Acetone, Latex',
                          hintStyle: text.bodyMedium?.copyWith(
                            color: c.inkMuted,
                          ),
                        ),
                      ),
                      const SizedBox(height: ManisSpace.s3),
                      label('Treatment notes'),
                      TextFormField(
                        key: const ValueKey('customer_notes_field'),
                        controller: _notes,
                        textCapitalization: TextCapitalization.sentences,
                        minLines: 2,
                        maxLines: 5,
                        decoration: InputDecoration(
                          hintText: 'Product preferences or notes',
                          hintStyle: text.bodyMedium?.copyWith(
                            color: c.inkMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: ManisSpace.s3),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving ? 'Saving…' : 'Save changes'),
              ),
              const SizedBox(height: ManisSpace.s2),
              OutlinedButton(
                onPressed: _saving ? null : () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// UI-06D `Booking Receipt` screen (`264:146`, `268:1846`).
class CustomerReceiptScreen extends ConsumerWidget {
  const CustomerReceiptScreen({super.key, required this.booking});
  final Booking booking;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    final startMyt = toMyt(booking.appointment.startAt);
    final monthSales = ref.watch(
      monthSalesProvider(mytMonthOf(booking.appointment.startAt)),
    );
    final matchedSale = monthSales.value
        ?.where((s) => s.appointmentId == booking.appointment.appointmentId)
        .firstOrNull;
    final totalPaid =
        matchedSale?.amountRm ??
        (booking.appointment.status == AppointmentStatus.completed
            ? booking.service.priceRm
            : 0.0);
    final paymentText = matchedSale?.paymentMethod != null
        ? 'Paid via ${matchedSale!.paymentMethod!.label}'
        : 'Booking status: ${booking.appointment.status.label}';
    // Photo and products are only read with the customer's own sales.
    final customerId = booking.appointment.customerId;
    final visits = customerId == null
        ? null
        : ref.watch(customerSalesProvider(customerId));
    final visit = visits?.value
        ?.where((s) => s.appointmentId == booking.appointment.appointmentId)
        .firstOrNull;
    final photoUrl = present(visit?.imageUrl);
    final products = [
      if (present(visit?.gelPolishUsed) case final v?) ('Gel Polish Used', v),
      if (present(visit?.colourCode) case final v?) ('Colour Code', v),
      if (present(visit?.addOn) case final v?) ('Add On', v),
    ];

    Widget detailRow(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: ManisSpace.s2,
        runSpacing: 2,
        children: [
          Text(label, style: text.bodySmall?.copyWith(fontSize: 13)),
          Text(
            value,
            style: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Booking Receipt')),
      body: Readable(
        builder: (_, insets) => ListView(
          padding: insets,
          children: [
            Text(
              'Receipt #${booking.appointment.appointmentId.toUpperCase()}',
              textAlign: TextAlign.center,
              style: text.titleSmall?.copyWith(
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: ManisSpace.s1),
            Text(
              '${booking.appointment.status.label} on '
              '${formatDate(startMyt)}, '
              '${formatTime(booking.appointment.startAt)}',
              textAlign: TextAlign.center,
              style: text.bodySmall?.copyWith(fontSize: 13),
            ),
            const SizedBox(height: ManisSpace.s3),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(ManisSpace.s3),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'BOOKING DETAILS',
                      style: text.labelSmall?.copyWith(color: c.inkMuted),
                    ),
                    const SizedBox(height: ManisSpace.s2),
                    detailRow('Customer', booking.customer.name),
                    detailRow('Service', booking.service.name),
                    detailRow(
                      'Date & Time',
                      '${formatDate(startMyt)} | '
                          '${formatTime(booking.appointment.startAt)}',
                    ),
                    detailRow(
                      'Duration',
                      '${booking.service.durationMax} mins',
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
                    Text(
                      'PAYMENT SUMMARY',
                      style: text.labelSmall?.copyWith(color: c.inkMuted),
                    ),
                    const SizedBox(height: ManisSpace.s2),
                    detailRow(
                      booking.service.name,
                      formatRm(booking.service.priceRm),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: ManisSpace.s2),
                      child: Divider(height: 1),
                    ),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: ManisSpace.s2,
                      children: [
                        Text(
                          'Total Paid',
                          style: text.titleSmall?.copyWith(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          formatRm(totalPaid),
                          style: text.titleSmall?.copyWith(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: ManisSpace.s2),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: ManisSpace.s3,
                        vertical: ManisSpace.s2,
                      ),
                      decoration: BoxDecoration(
                        color: c.surface,
                        borderRadius: BorderRadius.circular(ManisRadius.sm),
                        border: Border.all(color: c.line),
                      ),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: ManisSpace.s2,
                        runSpacing: 2,
                        children: [
                          Text(paymentText, style: text.bodySmall),
                          if (matchedSale != null)
                            Text(
                              'Ref: ${matchedSale.saleId.toUpperCase()}',
                              style: text.bodySmall,
                            ),
                        ],
                      ),
                    ),
                    if (monthSales.isLoading && !monthSales.hasValue) ...[
                      const SizedBox(height: ManisSpace.s2),
                      const Center(child: CircularProgressIndicator()),
                    ] else if (monthSales.hasError && !monthSales.hasValue) ...[
                      const SizedBox(height: ManisSpace.s2),
                      Text(
                        'Recorded sale unavailable offline — showing catalog estimate.',
                        style: text.bodySmall?.copyWith(color: c.inkMuted),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: ManisSpace.s3),
            if (visits != null && !visits.hasValue)
              AsyncView(
                subject: 'products and photo',
                value: visits,
                onRetry: () =>
                    ref.invalidate(customerSalesProvider(customerId!)),
                builder: (_) => const SizedBox.shrink(),
              )
            else ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(ManisSpace.s3),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'PRODUCT USED',
                        style: text.labelSmall?.copyWith(color: c.inkMuted),
                      ),
                      const SizedBox(height: ManisSpace.s2),
                      if (products.isEmpty)
                        Text(
                          'No products recorded for this visit.',
                          style: text.bodySmall,
                        )
                      else
                        for (final (label, value) in products)
                          detailRow(label, value),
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
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: ManisSpace.s2,
                        children: [
                          Text(
                            'Nail-art picture',
                            style: text.titleSmall?.copyWith(fontSize: 16),
                          ),
                          if (photoUrl != null)
                            Text(
                              '1 photo',
                              style: text.labelMedium?.copyWith(
                                color: c.action,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: ManisSpace.s2),
                      if (photoUrl != null) ...[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(ManisRadius.sm),
                          child: Image.network(
                            photoUrl,
                            height: 200,
                            width: double.infinity,
                            fit: BoxFit.cover,
                            semanticLabel: 'Nail result photo',
                            errorBuilder: (_, _, _) => Text(
                              'Unable to load photo.',
                              style: text.bodySmall,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          booking.service.name,
                          style: text.labelMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(formatDate(startMyt), style: text.bodySmall),
                      ] else
                        Text(
                          'No nail-art photo attached to this receipt.',
                          style: text.bodySmall,
                        ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: ManisSpace.s4),
            FilledButton(
              onPressed: () => showSnack(
                ScaffoldMessenger.of(context),
                "Receipt download isn't available yet.",
              ),
              child: const Text('Download Receipt'),
            ),
            const SizedBox(height: ManisSpace.s3),
            OutlinedButton(
              onPressed: () => showSnack(
                ScaffoldMessenger.of(context),
                "Receipt sharing isn't available yet.",
              ),
              style: OutlinedButton.styleFrom(foregroundColor: c.action),
              child: const Text('Share Receipt as PNG'),
            ),
          ],
        ),
      ),
    );
  }
}
