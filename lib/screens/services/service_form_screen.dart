import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/manis_theme.dart';
import '../../models/service.dart';
import '../../providers/data_providers.dart';
import '../../widgets/async_view.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/readable.dart';

const maxNameLength = 60;
const int kMinServiceDuration = 45;
const List<String> kAllowedServiceTypes = ['Manicure', 'Pedicure'];

/// Up to RM 9999.99, at most two decimals.
final _pricePattern = RegExp(r'^\d{1,4}(\.\d{1,2})?$');

/// Trims and collapses inner whitespace, so "Gel  Manicure " matches
/// "Gel Manicure" in the duplicate check.
String _clean(String s) => s.trim().replaceAll(RegExp(r'\s+'), ' ');

/// UI-07B Add service (`28:73`) & UI-07E Edit service (`28:177`).
class ServiceFormScreen extends ConsumerStatefulWidget {
  const ServiceFormScreen({super.key, this.serviceId});
  final String? serviceId;

  @override
  ConsumerState<ServiceFormScreen> createState() => _ServiceFormScreenState();
}

class _ServiceFormScreenState extends ConsumerState<ServiceFormScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _price = TextEditingController();
  final _duration = TextEditingController(text: '$kMinServiceDuration');
  var _type = kAllowedServiceTypes.first;
  var _active = true;
  var _saving = false;
  Service? _original;
  var _loaded = false;

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _duration.dispose();
    super.dispose();
  }

  void _load(List<Service> all) {
    if (_loaded) return;
    _loaded = true;
    final s = all.where((s) => s.serviceId == widget.serviceId).firstOrNull;
    if (s == null) return;
    _original = s;
    _name.text = s.name;
    _price.text = s.priceRm.toStringAsFixed(2);
    _duration.text = '${s.durationMax}';
    _type = kAllowedServiceTypes.contains(s.serviceType)
        ? s.serviceType
        : kAllowedServiceTypes.first;
    _active = s.isActive;
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final messenger = ScaffoldMessenger.of(context);
    final service = Service(
      serviceId: _original?.serviceId ?? '',
      name: _clean(_name.text),
      serviceType: _type,
      priceRm: double.parse(_price.text.trim()),
      durationMax: int.parse(_duration.text.trim()),
      isActive: _active,
    );
    setState(() => _saving = true);
    try {
      await ref.read(serviceRepositoryProvider).save(service);
      ref.invalidate(servicesProvider);
      showSnack(messenger, 'Saved ${service.name}.');
      if (mounted) context.go('/more/services');
    } catch (_) {
      showSnack(messenger, "Couldn't save. Your changes are still here.");
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final s = _original!;
    final ok = await confirmAction(
      context,
      eyebrow: 'SERVICE MANAGEMENT',
      title: 'Delete this service?',
      subject: s.name,
      message:
          'If this service has bookings it will be deactivated instead, so '
          'past appointments keep their details.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      final deleted = await ref
          .read(serviceRepositoryProvider)
          .delete(s.serviceId);
      ref.invalidate(servicesProvider);
      showSnack(
        messenger,
        deleted
            ? 'Deleted ${s.name}.'
            : '${s.name} has bookings, so it was deactivated instead of deleted.',
      );
      if (mounted) context.go('/more/services');
    } catch (_) {
      showSnack(messenger, "Couldn't delete. Try again.");
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = ref.watch(servicesProvider);
    if (services.value case final all?) _load(all);
    final enabled = !_saving && ref.watch(onlineProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.serviceId == null ? 'Add service' : 'Edit service'),
        actions: [
          if (widget.serviceId != null)
            IconButton(
              tooltip: 'Delete service',
              icon: const Icon(CupertinoIcons.delete),
              onPressed: enabled && _original != null ? _delete : null,
            ),
        ],
      ),
      body: AsyncView(
        subject: 'service',
        value: services,
        onRetry: () => ref.invalidate(servicesProvider),
        builder: (all) {
          if (widget.serviceId != null && _original == null) {
            return const EmptyState('Service not found');
          }
          return Readable(
            builder: (_, insets) => _buildForm(all, enabled, insets),
          );
        },
      ),
    );
  }

  Future<void> _pickType() async {
    final type = await showCupertinoModalPopup<String>(
      context: context,
      builder: (c) => CupertinoActionSheet(
        title: const Text('Service type'),
        actions: [
          for (final t in kAllowedServiceTypes)
            CupertinoActionSheetAction(
              isDefaultAction: t == _type,
              onPressed: () => Navigator.pop(c, t),
              child: Text(t),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(c),
          child: const Text('Cancel'),
        ),
      ),
    );
    if (type != null) setState(() => _type = type);
  }

  Widget _buildForm(List<Service> all, bool enabled, EdgeInsets insets) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    final isNew = widget.serviceId == null;
    final effectiveMax = maxDuration < kMinServiceDuration
        ? kMinServiceDuration
        : maxDuration;

    return Form(
      key: _form,
      child: ListView(
        padding: insets,
        children: [
          Text('SALON CATALOG', style: text.labelSmall),
          const SizedBox(height: ManisSpace.s1),
          Text(
            isNew ? 'New service' : (_original?.name ?? 'Edit service'),
            style: text.displayMedium,
          ),
          const SizedBox(height: ManisSpace.s1),
          Text(
            isNew
                ? 'Set the price, duration, and booking availability.'
                : 'Update this service’s details and booking availability.',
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
                    'Service details',
                    style: text.titleSmall?.copyWith(fontSize: 17),
                  ),
                  const SizedBox(height: ManisSpace.s3),
                  TextFormField(
                    controller: _name,
                    decoration: const InputDecoration(
                      labelText: 'Service name',
                    ),
                    textCapitalization: TextCapitalization.words,
                    validator: (v) {
                      final name = _clean(v ?? '');
                      if (name.isEmpty) return 'Enter a name.';
                      if (name.length > maxNameLength) {
                        return 'Keep the name to $maxNameLength characters or fewer.';
                      }
                      final duplicate = all.any(
                        (s) =>
                            s.serviceId != _original?.serviceId &&
                            _clean(s.name).toLowerCase() == name.toLowerCase(),
                      );
                      return duplicate
                          ? 'A service called "$name" already exists.'
                          : null;
                    },
                  ),
                  const SizedBox(height: ManisSpace.s3),
                  Semantics(
                    button: true,
                    child: InkWell(
                      onTap: _pickType,
                      borderRadius: BorderRadius.circular(ManisRadius.sm),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 48),
                        padding: const EdgeInsets.symmetric(
                          horizontal: ManisSpace.s3,
                          vertical: ManisSpace.s2,
                        ),
                        decoration: BoxDecoration(
                          color: c.surfaceRaised,
                          border: Border.all(color: c.lineStrong),
                          borderRadius: BorderRadius.circular(ManisRadius.sm),
                        ),
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: ManisSpace.s2,
                          runSpacing: 2,
                          children: [
                            Text('Service type', style: text.bodyMedium),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    _type,
                                    style: text.labelLarge?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  CupertinoIcons.chevron_down,
                                  size: 16,
                                  color: c.action,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: ManisSpace.s3),
                  TextFormField(
                    controller: _price,
                    decoration: const InputDecoration(
                      labelText: 'Price (RM)',
                      prefixText: 'RM ',
                      helperText:
                          'Price must be above RM 0.00. Changes apply to '
                          'new bookings only.',
                      helperMaxLines: 3,
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    validator: (v) {
                      final s = v?.trim() ?? '';
                      if (s.isEmpty) return 'Enter a price.';
                      if (!_pricePattern.hasMatch(s)) {
                        return 'Enter a price like 60 or 60.50.';
                      }
                      if (double.parse(s) <= 0) {
                        return 'Price must be more than RM 0.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: ManisSpace.s3),
                  TextFormField(
                    controller: _duration,
                    decoration: InputDecoration(
                      labelText: 'Duration (minutes)',
                      helperText: '$kMinServiceDuration–$effectiveMax minutes',
                    ),
                    keyboardType: TextInputType.number,
                    validator: (v) {
                      final d = int.tryParse(v?.trim() ?? '');
                      if (d == null ||
                          d < kMinServiceDuration ||
                          d > effectiveMax) {
                        return 'Duration must be $kMinServiceDuration–$effectiveMax minutes.';
                      }
                      return null;
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: ManisSpace.s3),
          Material(
            color: c.blushSoft,
            borderRadius: BorderRadius.circular(15),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: ManisSpace.s3,
                vertical: ManisSpace.s1,
              ),
              child: SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Active'),
                subtitle: Text(
                  _active
                      ? 'Customers can see and book this service in WhatsApp.'
                      : 'Hidden from booking in WhatsApp.',
                ),
                value: _active,
                onChanged: (v) => setState(() => _active = v),
              ),
            ),
          ),
          const SizedBox(height: ManisSpace.s4),
          if (!isNew && _original != null) ...[
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: c.action,
                side: BorderSide(color: c.action),
              ),
              onPressed: enabled ? _delete : null,
              child: const Text('Delete'),
            ),
            const SizedBox(height: ManisSpace.s2),
          ],
          FilledButton(
            onPressed: enabled ? _save : null,
            child: Text(isNew ? 'Save service' : 'Save changes'),
          ),
        ],
      ),
    );
  }
}
