import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/manis_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/service.dart';
import '../../providers/data_providers.dart';
import '../../widgets/async_view.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/readable.dart';
import '../../widgets/status_label.dart';

enum _ServiceFilter { all, active, inactive }

/// UI-07A Service management (`4:207`, `41:172`, `266:891`, `267:1337`).
class ServicesScreen extends ConsumerStatefulWidget {
  const ServicesScreen({super.key});

  @override
  ConsumerState<ServicesScreen> createState() => _ServicesScreenState();
}

class _ServicesScreenState extends ConsumerState<ServicesScreen> {
  var _filter = _ServiceFilter.all;
  final _busyIds = <String>{};
  String? _notice;

  void _toggleFilter(_ServiceFilter target) {
    setState(() {
      _filter = _filter == target ? _ServiceFilter.all : target;
    });
  }

  Future<void> _confirmToggleActive(Service s) async {
    final nextActive = !s.isActive;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _ServiceVisibilityDialog(serviceName: s.name, activate: nextActive),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busyIds.add(s.serviceId));
    try {
      await ref
          .read(serviceRepositoryProvider)
          .save(s.copyWith(isActive: nextActive));
      ref.invalidate(servicesProvider);
      await ref.read(servicesProvider.future);
      if (mounted) {
        setState(() {
          _notice = '${s.name} ${nextActive ? 'activated' : 'deactivated'}.';
        });
      }
      showSnack(
        messenger,
        '${s.name} ${nextActive ? 'activated' : 'deactivated'}.',
      );
    } catch (e) {
      showSnack(
        messenger,
        formatErrorMessage(e, "Couldn't update service. Try again."),
      );
    } finally {
      if (mounted) setState(() => _busyIds.remove(s.serviceId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    final online = ref.watch(onlineProvider);
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 18;

    return Scaffold(
      appBar: AppBar(title: const Text('Service management')),
      body: AsyncView(
        subject: 'services',
        value: ref.watch(servicesProvider),
        onRetry: () => ref.invalidate(servicesProvider),
        builder: (all) {
          final activeCount = all.where((s) => s.isActive).length;
          final inactiveCount = all.length - activeCount;
          final filtered = [
            for (final s in all)
              if (_filter == _ServiceFilter.all ||
                  (_filter == _ServiceFilter.active && s.isActive) ||
                  (_filter == _ServiceFilter.inactive && !s.isActive))
                s,
          ];
          final types = {for (final s in filtered) s.serviceType};

          final activePill = _ServiceFilterPill(
            label: 'Active ($activeCount)',
            selected: _filter == _ServiceFilter.active,
            onTap: () => _toggleFilter(_ServiceFilter.active),
          );
          final inactivePill = _ServiceFilterPill(
            label: 'Inactive ($inactiveCount)',
            selected: _filter == _ServiceFilter.inactive,
            onTap: () => _toggleFilter(_ServiceFilter.inactive),
          );

          return Readable(
            builder: (_, insets) => PullToRefresh(
              onRefresh: () => ref.refresh(servicesProvider.future),
              child: ListView(
                padding: insets,
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('SALON CATALOG', style: text.labelSmall),
                      const SizedBox(height: ManisSpace.s1),
                      Text('Services', style: text.displayMedium),
                      const SizedBox(height: ManisSpace.s1),
                      Text(
                        'Manage what customers can see and book in WhatsApp.',
                        style: text.bodySmall?.copyWith(fontSize: 13),
                      ),
                      const SizedBox(height: ManisSpace.s3),
                      if (largeText) ...[
                        activePill,
                        const SizedBox(height: ManisSpace.s2),
                        inactivePill,
                      ] else
                        Row(
                          children: [
                            Expanded(child: activePill),
                            const SizedBox(width: ManisSpace.s2),
                            Expanded(child: inactivePill),
                          ],
                        ),
                      if (_notice case final msg?) ...[
                        const SizedBox(height: ManisSpace.s3),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: c.successSoft,
                            borderRadius: BorderRadius.circular(ManisRadius.sm),
                          ),
                          child: Text(
                            msg,
                            style: text.labelLarge?.copyWith(
                              color: c.success,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                      if (all.isEmpty) ...[
                        const SizedBox(height: ManisSpace.s4),
                        EmptyState(
                          'No services yet',
                          hint: ref.watch(usingMockDataProvider)
                              ? 'Tap + Add service to add one.'
                              : 'Tap + Add service to add one. If services '
                                    'exist in Supabase, this account needs '
                                    'the admin role to see them. Pull down '
                                    'to refresh.',
                        ),
                      ] else if (filtered.isEmpty) ...[
                        const SizedBox(height: ManisSpace.s4),
                        EmptyState(
                          _filter == _ServiceFilter.active
                              ? 'No active services'
                              : 'No inactive services',
                        ),
                      ] else
                        for (final type in types) ...[
                          Padding(
                            padding: const EdgeInsets.only(
                              top: ManisSpace.s4,
                              bottom: ManisSpace.s2,
                            ),
                            child: Semantics(
                              header: true,
                              child: Text(
                                type.isEmpty ? 'Other' : type,
                                style: text.titleSmall,
                              ),
                            ),
                          ),
                          for (final s in filtered.where(
                            (s) => s.serviceType == type,
                          )) ...[
                            _ServiceCard(
                              service: s,
                              online: online,
                              busy: _busyIds.contains(s.serviceId),
                              largeText: largeText,
                              onEdit: () =>
                                  context.go('/more/services/${s.serviceId}'),
                              onToggleActive: () => _confirmToggleActive(s),
                            ),
                            const SizedBox(height: ManisSpace.s3),
                          ],
                        ],
                      const SizedBox(height: ManisSpace.s2),
                      SizedBox(
                        width: double.infinity,
                        child: Tooltip(
                          message: 'Add service',
                          child: FilledButton(
                            onPressed: online
                                ? () => context.go('/more/services/new')
                                : null,
                            child: const Text('+ Add service'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ServiceFilterPill extends StatelessWidget {
  const _ServiceFilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? c.blush : c.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ManisRadius.pill),
          side: selected ? BorderSide.none : BorderSide(color: c.lineStrong),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: ManisSpace.s3,
                vertical: ManisSpace.s2,
              ),
              child: Center(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: text.labelLarge?.copyWith(
                    color: selected ? c.inkOnBlush : c.action,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ServiceCard extends StatelessWidget {
  const _ServiceCard({
    required this.service,
    required this.online,
    required this.busy,
    required this.largeText,
    required this.onEdit,
    required this.onToggleActive,
  });

  final Service service;
  final bool online;
  final bool busy;
  final bool largeText;
  final VoidCallback onEdit;
  final VoidCallback onToggleActive;

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;

    final editBtn = FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: c.blush,
        foregroundColor: c.inkOnBlush,
      ),
      onPressed: onEdit,
      child: const Text('Edit'),
    );
    final toggleBtn = OutlinedButton(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.action,
        side: BorderSide(color: c.lineStrong),
      ),
      onPressed: online && !busy ? onToggleActive : null,
      child: Text(service.isActive ? 'Deactivate' : 'Activate'),
    );

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(ManisSpace.s3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              button: true,
              hint: 'Opens service editor',
              child: InkWell(
                onTap: onEdit,
                borderRadius: BorderRadius.circular(ManisRadius.sm),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: ManisSpace.s2,
                        runSpacing: ManisSpace.s1,
                        children: [
                          Text(service.name, style: text.titleSmall),
                          StatusLabel(
                            service.isActive ? 'Active' : 'Inactive',
                            tone: service.isActive
                                ? Tone.success
                                : Tone.neutral,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${formatRm(service.priceRm)} · '
                        '${service.durationMax} min',
                        style: text.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: ManisSpace.s2),
            if (largeText) ...[
              editBtn,
              const SizedBox(height: ManisSpace.s2),
              toggleBtn,
            ] else
              Row(
                children: [
                  Expanded(child: editBtn),
                  const SizedBox(width: ManisSpace.s2),
                  Expanded(child: toggleBtn),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _ServiceVisibilityDialog extends StatelessWidget {
  const _ServiceVisibilityDialog({
    required this.serviceName,
    required this.activate,
  });

  final String serviceName;
  final bool activate;

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 18;

    final cancelBtn = OutlinedButton(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.action,
        side: BorderSide(color: c.lineStrong),
      ),
      onPressed: () => Navigator.pop(context, false),
      child: const Text('Cancel'),
    );
    final confirmBtn = FilledButton(
      onPressed: () => Navigator.pop(context, true),
      child: Text(activate ? 'Activate' : 'Deactivate'),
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
              Text('SERVICE MANAGEMENT', style: text.labelSmall),
              const SizedBox(height: ManisSpace.s2),
              Text(
                activate
                    ? 'Activate this service?'
                    : 'Deactivate this service?',
                style: text.headlineSmall?.copyWith(fontSize: 21),
              ),
              const SizedBox(height: ManisSpace.s2),
              Text(serviceName, style: text.titleSmall),
              const SizedBox(height: ManisSpace.s2),
              Text(
                activate
                    ? 'Customers will be able to see and book this service '
                          'in WhatsApp.'
                    : 'Customers will not be able to book this service. '
                          'You can activate it again in the future.',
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
  }
}
