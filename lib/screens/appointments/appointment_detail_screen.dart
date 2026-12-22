import 'dart:async';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/manis_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/customer_message.dart';
import '../../models/enums.dart';
import '../../models/sale.dart';
import '../../providers/data_providers.dart';
import '../../services/cloudinary.dart';
import '../../services/customer_notice.dart';
import '../../widgets/async_view.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/readable.dart';
import '../../widgets/status_label.dart';
import '../customers/customers_screen.dart';

/// UI-04 Appointment detail & POS completion flow (`279:983`, `4:102`,
/// `275:260`, `275:323`, `277:90`, `275:383`).
class AppointmentDetailScreen extends ConsumerStatefulWidget {
  const AppointmentDetailScreen({super.key, required this.appointmentId});
  final String appointmentId;

  @override
  ConsumerState<AppointmentDetailScreen> createState() =>
      _AppointmentDetailScreenState();
}

class _AppointmentDetailScreenState
    extends ConsumerState<AppointmentDetailScreen> {
  var _saving = false;
  var _paymentOpen = false;
  String? _proofPhotoPath;
  PaymentMethod? _selectedMethod;
  String? _paymentError;
  String? _amountError;
  String? _productError;
  TextEditingController? _amountController;
  // With a photo, these are saved in `designs` with it (FR-11).
  static const _gelBrands = ['Milan Pink Jelly', 'Vendeemi Cat Eye', 'Sephora'];
  String? _brand;
  var _brandOpen = false;
  final _colourController = TextEditingController();
  final _addOnController = TextEditingController();
  Sale? _recordedSale;
  Booking? _recordedBooking;

  @override
  void dispose() {
    _amountController?.dispose();
    _colourController.dispose();
    _addOnController.dispose();
    super.dispose();
  }

  TextEditingController _amountFor(Booking b) => _amountController ??=
      TextEditingController(text: b.service.priceRm.toStringAsFixed(2));

  String _displayPaymentLabel(PaymentMethod m) => switch (m) {
    PaymentMethod.touchNGo => 'Touch ’n Go eWallet',
    PaymentMethod.cash => 'Cash',
  };

  /// Tap-to-open list in the form's style (Figma: brand, payment method).
  Widget _dropdown<T>({
    Key? key,
    required String label,
    required String placeholder,
    required List<T> options,
    required String Function(T) display,
    required T? value,
    required bool open,
    required bool enabled,
    required bool hasError,
    required VoidCallback onToggle,
    required ValueChanged<T> onPick,
  }) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    Widget row(String s, double minHeight, [Widget? trailing]) =>
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(child: Text(s, style: text.labelLarge)),
                ?trailing,
              ],
            ),
          ),
        );
    return Container(
      key: key,
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: BorderRadius.circular(ManisRadius.sm),
        border: Border.all(color: hasError ? c.danger : c.lineStrong),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            label: label,
            child: InkWell(
              onTap: enabled ? onToggle : null,
              child: row(
                value == null ? placeholder : display(value),
                49,
                Icon(
                  open
                      ? CupertinoIcons.chevron_up
                      : CupertinoIcons.chevron_down,
                  size: 16,
                  color: c.action,
                ),
              ),
            ),
          ),
          if (open)
            for (final o in options) ...[
              const Divider(height: 1),
              Semantics(
                button: true,
                selected: o == value,
                label: display(o),
                child: InkWell(
                  onTap: () => onPick(o),
                  child: row(display(o), 48),
                ),
              ),
            ],
        ],
      ),
    );
  }

  Future<void> _pickProofPhoto() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 80,
      );
      if (file != null && mounted) {
        setState(() => _proofPhotoPath = file.path);
      }
    } catch (_) {
      showSnack(
        messenger,
        "Couldn't open your photos. Allow photo access for MANIS in Settings.",
      );
    }
  }

  void _onPhotoTap() {
    if (_proofPhotoPath != null) {
      setState(() => _proofPhotoPath = null);
    } else if (ref.read(photoUploaderProvider).isConfigured) {
      _pickProofPhoto();
    } else {
      showSnack(
        ScaffoldMessenger.of(context),
        "Photo upload isn't set up yet. You can still complete the booking.",
      );
    }
  }

  /// The attached photo with what was used, or null without a photo.
  Future<NailPhoto?> _nailPhoto(Booking b) async {
    final path = _proofPhotoPath;
    if (path == null) return null;
    final ext = path.split('.').last.toLowerCase();
    return NailPhoto(
      bytes: await ref.read(readPhotoBytesProvider)(path),
      fileName: '${b.appointment.appointmentId}.$ext',
      gelPolishUsed: _brand!,
      colourCode: _colourController.text.trim(),
      addOn: present(_addOnController.text),
    );
  }

  Future<void> _save(Booking b, Future<String?> Function() action) async {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      final message = await action();
      if (message != null) showSnack(messenger, message);
    } on StateError {
      // BR-07 refused: changed elsewhere (bot, another device).
      invalidateBookings(ref, b.appointment);
      showSnack(messenger, 'This booking was already updated. Refreshed.');
    } catch (e) {
      showSnack(
        messenger,
        formatErrorMessage(e, "Couldn't save. Check your connection."),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _submitComplete(Booking b) async {
    final rawAmount = (_amountController?.text ?? '')
        .replaceAll(RegExp(r'[^0-9.]'), '')
        .trim();
    final parsedAmount = double.tryParse(rawAmount);
    if (parsedAmount == null || parsedAmount <= 0) {
      setState(
        () => _amountError = 'Enter a valid final amount greater than 0.',
      );
      return;
    }
    final method = _selectedMethod;
    if (method == null) {
      setState(() {
        _amountError = null;
        _paymentOpen = true;
        _paymentError = 'Select a payment method to record the sale.';
      });
      return;
    }
    // `designs` needs both for a photo.
    final missingProducts =
        _proofPhotoPath != null &&
        (_brand == null || _colourController.text.trim().isEmpty);
    setState(() {
      _amountError = null;
      _paymentError = null;
      _productError = missingProducts
          ? 'Needed to save the photo. Or remove the photo.'
          : null;
    });
    if (missingProducts) return;
    await _save(b, () async {
      final visit = await completeBooking(
        ref,
        b,
        method,
        amountRm: parsedAmount,
        photo: await _nailPhoto(b),
      );
      if (mounted) {
        setState(() {
          _recordedSale = visit.sale;
          _recordedBooking = b;
        });
      }
      return visit.photoProblem;
    });
  }

  Future<void> _cancel(Booking b) async {
    final ok = await confirmAction(
      context,
      eyebrow: 'APPOINTMENT',
      title: 'Cancel ${b.customer.name}’s appointment?',
      subject: b.service.name,
      detail:
          '${formatDate(toMyt(b.appointment.startAt))} · '
          '${formatTimeRange(b.appointment.startAt, b.appointment.endAt)}',
      message:
          'This will free the slot and notify ${b.customer.name} on WhatsApp.',
      confirmLabel: 'Cancel booking',
      cancelLabel: 'Keep booking',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final messages = ref.read(customerMessageRepositoryProvider);
    await _save(b, () async {
      final updated = await ref
          .read(appointmentRepositoryProvider)
          .changeStatus(
            b.appointment.appointmentId,
            AppointmentStatus.cancelled,
          );
      invalidateBookings(ref, updated);
      unawaited(
        notifyCustomer(
          messenger: messenger,
          repo: messages,
          appointmentId: updated.appointmentId,
          event: CustomerMessageEvent.cancelled,
          done: 'Booking cancelled',
        ),
      );
      return null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_recordedSale != null && _recordedBooking != null) {
      return _SaleRecordedView(
        sale: _recordedSale!,
        booking: _recordedBooking!,
        localPhotoPath: _proofPhotoPath,
        gelBrand: _brand,
        colourCode: present(_colourController.text),
        addOns: present(_addOnController.text),
        displayPaymentLabel: _displayPaymentLabel,
      );
    }

    final id = widget.appointmentId;
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    final enabled = !_saving && ref.watch(onlineProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Appointment detail')),
      body: AsyncView(
        subject: 'appointment',
        value: ref.watch(bookingProvider(id)),
        onRetry: () => ref.invalidate(bookingProvider(id)),
        builder: (b) {
          final a = b.appointment;
          final profile = b.customer.profile;
          final notes = present(profile.treatmentNotes);
          final allergy = present(profile.allergyAlert);
          final shape = present(profile.preferredNailShape);
          final amountCtrl = _amountFor(b);

          Widget metaRow(String label, String value) => Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: ManisSpace.s2,
            runSpacing: 2,
            children: [
              Text(label, style: text.labelMedium?.copyWith(color: c.inkMuted)),
              Text(
                value,
                style: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          );

          Widget fieldLabel(String label) => Padding(
            padding: const EdgeInsets.only(top: ManisSpace.s3, bottom: 4),
            child: Text(
              label,
              style: text.labelMedium?.copyWith(
                color: c.inkMuted,
                fontWeight: FontWeight.w600,
              ),
            ),
          );

          return Readable(
            builder: (context, insets) => ListView(
              padding: insets,
              children: [
                Text(
                  formatEyebrowDate(mytDayOf(a.startAt)),
                  style: text.labelSmall,
                ),
                const SizedBox(height: ManisSpace.s1),
                Text(b.service.name, style: text.displayMedium),
                const SizedBox(height: ManisSpace.s1),
                Text(
                  '${b.customer.name} · ${formatTimeRange(a.startAt, a.endAt)}',
                  style: text.bodySmall?.copyWith(fontSize: 13),
                ),
                const SizedBox(height: ManisSpace.s3),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(ManisSpace.s3),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: ManisSpace.s2,
                          runSpacing: ManisSpace.s2,
                          children: [
                            StatusLabel.appointment(a.status),
                            if (shape != null) StatusLabel('Shape: $shape'),
                          ],
                        ),
                        const SizedBox(height: ManisSpace.s3),
                        Semantics(
                          button: a.customerId != null,
                          label: 'Customer ${b.customer.name}',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: a.customerId == null
                                ? null
                                : () =>
                                      context.go('/customers/${a.customerId}'),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 48),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          b.customer.name,
                                          style: text.titleSmall,
                                        ),
                                        if (b.customer.whatsappPhone.isNotEmpty)
                                          Text(
                                            b.customer.whatsappPhone,
                                            style: text.bodySmall,
                                          ),
                                      ],
                                    ),
                                  ),
                                  if (a.customerId != null)
                                    Icon(
                                      CupertinoIcons.chevron_forward,
                                      size: 18,
                                      color: c.inkMuted,
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const Divider(height: ManisSpace.s4),
                        metaRow('Booked through', a.bookingSource),
                        const SizedBox(height: 10),
                        metaRow(
                          'Service details',
                          '${b.service.serviceType} · up to '
                              '${b.service.durationMax} min · '
                              '${formatRm(b.service.priceRm)}',
                        ),
                        if (notes != null) ...[
                          const SizedBox(height: 10),
                          metaRow('Remarks', notes),
                        ],
                      ],
                    ),
                  ),
                ),
                if (profile.loadFailed) ...[
                  const SizedBox(height: ManisSpace.s3),
                  AllergyUnavailableCard(
                    onRetry: ref.watch(bookingProvider(id)).isLoading
                        ? null
                        : () => reloadProfiles(ref),
                  ),
                ],
                if (allergy != null) ...[
                  const SizedBox(height: ManisSpace.s3),
                  Container(
                    padding: const EdgeInsets.all(ManisSpace.s3),
                    decoration: BoxDecoration(
                      color: c.dangerSoft,
                      borderRadius: BorderRadius.circular(15),
                    ),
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
                              'Allergy notes',
                              style: text.labelMedium?.copyWith(
                                color: c.danger,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Allergy: $allergy',
                              style: text.labelMedium?.copyWith(
                                color: c.danger,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '$allergy sensitivity recorded. '
                          'Review treatment notes before starting.',
                          style: text.bodySmall?.copyWith(color: c.ink),
                        ),
                      ],
                    ),
                  ),
                ],
                if (a.status == AppointmentStatus.confirmed) ...[
                  const SizedBox(height: ManisSpace.s3),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(ManisSpace.s3),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Complete appointment',
                            style: text.headlineSmall?.copyWith(fontSize: 18),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Records one sale, deducts linked supplies, and '
                            'adds the visit to ${b.customer.name}’s history.',
                            style: text.bodySmall?.copyWith(fontSize: 13),
                          ),
                          fieldLabel('Final amount'),
                          TextFormField(
                            controller: amountCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              prefixText: 'RM ',
                              hintText: b.service.priceRm.toStringAsFixed(2),
                              errorText: _amountError,
                            ),
                          ),
                          fieldLabel('Gel polish used (brand)'),
                          _dropdown<String>(
                            key: const ValueKey('pos_gel_brand_field'),
                            label: 'Gel polish used (brand)',
                            placeholder: 'Select Brand',
                            options: _gelBrands,
                            display: (s) => s,
                            value: _brand,
                            open: _brandOpen,
                            enabled: enabled,
                            hasError: _productError != null && _brand == null,
                            onToggle: () =>
                                setState(() => _brandOpen = !_brandOpen),
                            onPick: (s) => setState(() {
                              _brand = s;
                              _brandOpen = false;
                            }),
                          ),
                          if (_productError != null && _brand == null) ...[
                            const SizedBox(height: 6),
                            Text(
                              _productError!,
                              style: text.bodySmall?.copyWith(color: c.danger),
                            ),
                          ],
                          fieldLabel('Colour code'),
                          TextFormField(
                            key: const ValueKey('pos_colour_code_field'),
                            controller: _colourController,
                            decoration: InputDecoration(
                              hintText: 'e.g. #FFFFFF',
                              errorText:
                                  _productError != null &&
                                      _colourController.text.trim().isEmpty
                                  ? _productError
                                  : null,
                            ),
                          ),
                          fieldLabel('Add-on (optional)'),
                          TextFormField(
                            key: const ValueKey('pos_add_on_field'),
                            controller: _addOnController,
                            decoration: const InputDecoration(
                              hintText: 'e.g. Glitter, Cuticle cut',
                            ),
                          ),
                          fieldLabel('Payment method'),
                          _dropdown<PaymentMethod>(
                            label: 'Payment method',
                            placeholder: 'Select Payment',
                            options: PaymentMethod.values,
                            display: _displayPaymentLabel,
                            value: _selectedMethod,
                            open: _paymentOpen,
                            enabled: enabled,
                            hasError: _paymentError != null,
                            onToggle: () =>
                                setState(() => _paymentOpen = !_paymentOpen),
                            onPick: (m) => setState(() {
                              _selectedMethod = m;
                              _paymentOpen = false;
                              _paymentError = null;
                            }),
                          ),
                          if (_paymentError != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              _paymentError!,
                              style: text.bodySmall?.copyWith(color: c.danger),
                            ),
                          ],
                          const SizedBox(height: ManisSpace.s3),
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: ManisSpace.s2,
                            runSpacing: 2,
                            children: [
                              Text(
                                'Proof of service',
                                style: text.labelMedium?.copyWith(
                                  color: c.inkMuted,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '${_proofPhotoPath != null ? 1 : 0} / 1 photo',
                                style: text.labelMedium?.copyWith(
                                  color: c.inkMuted,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          if (_proofPhotoPath case final path?) ...[
                            _NailPhoto(path: path, height: 140),
                            const SizedBox(height: 6),
                          ],
                          Semantics(
                            button: true,
                            label: _proofPhotoPath != null
                                ? 'Remove proof of service photo'
                                : 'Add proof of service photo',
                            child: Material(
                              color: c.blushSoft,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                                side: BorderSide(color: c.lineStrong),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: enabled ? _onPhotoTap : null,
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minHeight: 48,
                                  ),
                                  child: Center(
                                    child: Text(
                                      _proofPhotoPath != null
                                          ? 'Remove photo'
                                          : '+ Add photo',
                                      style: text.labelLarge?.copyWith(
                                        color: c.action,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: ManisSpace.s3),
                          FilledButton(
                            onPressed: enabled
                                ? () => _submitComplete(b)
                                : null,
                            child: Text(
                              _saving
                                  ? 'Saving…'
                                  : 'Mark completed & record sale',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                if (a.status.holdsSlot) ...[
                  const SizedBox(height: ManisSpace.s3),
                  OutlinedButton(
                    onPressed: enabled ? () => _cancel(b) : null,
                    style: OutlinedButton.styleFrom(foregroundColor: c.action),
                    child: const Text('Cancel appointment'),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

/// On-device nail result photo; shows a placeholder if the file is unreadable.
class _NailPhoto extends StatelessWidget {
  const _NailPhoto({required this.path, required this.height});
  final String path;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: LayoutBuilder(
        builder: (context, box) => Image.file(
          File(path),
          width: double.infinity,
          height: height,
          fit: BoxFit.cover,
          cacheWidth: (box.maxWidth * MediaQuery.devicePixelRatioOf(context))
              .round(),
          semanticLabel: 'Nail result photo',
          errorBuilder: (_, _, _) => Container(
            height: height,
            color: c.blushSoft,
            alignment: Alignment.center,
            child: Icon(CupertinoIcons.photo, color: c.action, size: 28),
          ),
        ),
      ),
    );
  }
}

class _SaleRecordedView extends StatelessWidget {
  const _SaleRecordedView({
    required this.sale,
    required this.booking,
    required this.localPhotoPath,
    required this.gelBrand,
    required this.colourCode,
    required this.addOns,
    required this.displayPaymentLabel,
  });

  final Sale sale;
  final Booking booking;
  final String? localPhotoPath;
  final String? gelBrand;
  final String? colourCode;
  final String? addOns;
  final String Function(PaymentMethod) displayPaymentLabel;

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    final isCash = sale.paymentMethod == PaymentMethod.cash;
    final remoteImage = present(sale.imageUrl);
    final hasImage = remoteImage != null || localPhotoPath != null;
    final products = [
      if (gelBrand != null) ('Gel Polish Used', gelBrand!),
      if (colourCode != null) ('Colour Code', colourCode!),
      if (addOns != null) ('Add-ons', addOns!),
    ];

    Widget ledgerRow(String left, String right, {bool bold = false}) => Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: ManisSpace.s2,
      runSpacing: 2,
      children: [
        Text(
          left,
          style: bold
              ? text.titleSmall
              : text.bodyMedium?.copyWith(color: c.inkMuted),
        ),
        Text(
          right,
          style: bold
              ? text.titleSmall
              : text.labelLarge?.copyWith(color: c.ink),
        ),
      ],
    );

    Widget sectionCard(String title, List<Widget> rows) => Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: text.labelSmall?.copyWith(color: c.inkMuted)),
            const SizedBox(height: ManisSpace.s2),
            ...rows,
          ],
        ),
      ),
    );

    const divider = Padding(
      padding: EdgeInsets.symmetric(vertical: ManisSpace.s3),
      child: Divider(height: 1),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Sale Recorded')),
      body: Readable(
        builder: (context, insets) => ListView(
          padding: insets,
          children: [
            sectionCard('SALE & BOOKING LEDGER', [
              ledgerRow('Customer', booking.customer.name),
              const SizedBox(height: 8),
              ledgerRow(
                'Payment Method',
                sale.paymentMethod == null
                    ? '—'
                    : displayPaymentLabel(sale.paymentMethod!),
              ),
              divider,
              ledgerRow(
                booking.service.name,
                formatRm(booking.service.priceRm),
              ),
              if (addOns != null) ...[
                const SizedBox(height: 8),
                ledgerRow('Add-ons', addOns!),
              ],
              divider,
              ledgerRow(
                isCash ? 'Total' : 'Total Due',
                formatRm(sale.amountRm),
                bold: true,
              ),
            ]),
            if (products.isNotEmpty) ...[
              const SizedBox(height: ManisSpace.s3),
              sectionCard('PRODUCT USED', [
                for (final (label, value) in products) ...[
                  ledgerRow(label, value),
                  const SizedBox(height: 4),
                ],
              ]),
            ],
            if (hasImage) ...[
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
                          Text('Nail-art picture', style: text.titleSmall),
                          Text(
                            '1 photo',
                            style: text.labelMedium?.copyWith(color: c.action),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      // The copy on this phone: no download needed.
                      if (localPhotoPath case final path?)
                        _NailPhoto(path: path, height: 146)
                      else
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.network(
                            remoteImage!,
                            height: 146,
                            width: double.infinity,
                            fit: BoxFit.cover,
                            semanticLabel: 'Nail result photo',
                          ),
                        ),
                      const SizedBox(height: 6),
                      Text(booking.service.name, style: text.labelMedium),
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
