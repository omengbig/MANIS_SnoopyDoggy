import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/manis_theme.dart';
import '../../models/customer.dart';
import '../../providers/data_providers.dart';
import '../../widgets/async_view.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/readable.dart';
import '../../widgets/status_label.dart';
import 'customer_detail_screen.dart'
    show CustomerEditScreen, showDeleteCustomerDialog;

/// A profile field worth showing: null for missing or blank text.
String? present(String? v) => (v == null || v.trim().isEmpty) ? null : v.trim();

enum _CustomerAction { edit, delete }

enum _CustomerNoticeKind { updated, deleted }

class _CustomerNotice {
  const _CustomerNotice({required this.kind, required this.message});
  final _CustomerNoticeKind kind;
  final String message;
}

/// UI-06 Customers directory (`4:163`, `148:29`): every customer, searchable
/// by name or WhatsApp number, with `Edit profile` and `Delete profile` menu.
class CustomersScreen extends ConsumerStatefulWidget {
  const CustomersScreen({super.key});

  @override
  ConsumerState<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends ConsumerState<CustomersScreen> {
  var _query = '';
  _CustomerNotice? _notice;
  final _busyIds = <String>{};

  bool _matches(Customer c) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    final digits = q.replaceAll(RegExp(r'\D'), '');
    return c.name.toLowerCase().contains(q) ||
        (digits.isNotEmpty &&
            c.whatsappPhone.replaceAll(RegExp(r'\D'), '').contains(digits));
  }

  Future<void> _editFromDirectory(Customer customer) async {
    final edited = await Navigator.of(context, rootNavigator: true)
        .push<Customer>(
          MaterialPageRoute(
            builder: (_) => CustomerEditScreen(customer: customer),
          ),
        );
    if (edited == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busyIds.add(customer.customerId));
    try {
      final saved = await ref.read(customerRepositoryProvider).save(edited);
      invalidateCustomer(ref, customer.customerId);
      await ref.read(customersProvider.future);
      if (mounted) {
        setState(() {
          _notice = _CustomerNotice(
            kind: _CustomerNoticeKind.updated,
            message: '${saved.name} updated',
          );
        });
      }
      showSnack(messenger, 'Saved notes for ${saved.name}.');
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
    } finally {
      if (mounted) setState(() => _busyIds.remove(customer.customerId));
    }
  }

  Future<void> _deleteFromDirectory(Customer customer) async {
    final ok = await showDeleteCustomerDialog(
      context,
      customerName: customer.name,
    );
    if (!ok || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busyIds.add(customer.customerId));
    try {
      await ref.read(customerRepositoryProvider).delete(customer.customerId);
      invalidateCustomer(ref, customer.customerId);
      await ref.read(customersProvider.future);
      if (mounted) {
        setState(() {
          _notice = _CustomerNotice(
            kind: _CustomerNoticeKind.deleted,
            message: '${customer.name} deleted',
          );
        });
      }
    } catch (e) {
      showSnack(
        messenger,
        formatErrorMessage(
          e,
          "Couldn't delete. Check your connection and try again.",
        ),
      );
    } finally {
      if (mounted) setState(() => _busyIds.remove(customer.customerId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    final online = ref.watch(onlineProvider);
    final value = ref.watch(customersProvider);
    final all = value.value;
    final shown = [
      for (final item in all ?? const <Customer>[])
        if (_matches(item)) item,
    ];
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 18;

    return Scaffold(
      appBar: AppBar(title: const Text('Customers')),
      body: Readable(
        builder: (context, insets) => PullToRefresh(
          onRefresh: () => ref.refresh(customersProvider.future),
          child: ListView(
            padding: insets,
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(ManisSpace.s4),
                    decoration: BoxDecoration(
                      color: c.blushSoft,
                      borderRadius: BorderRadius.circular(ManisRadius.md),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('CUSTOMER DIRECTORY', style: text.labelSmall),
                        const SizedBox(height: ManisSpace.s1),
                        Text(
                          'Salon customers',
                          style: text.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: ManisSpace.s1),
                        Text(
                          'Customer profiles, allergy alerts, and booking history.',

                          style: text.bodySmall?.copyWith(fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  if (_notice case final notice?) ...[
                    const SizedBox(height: ManisSpace.s3),
                    _CustomerNoticeBanner(notice: notice),
                  ],
                  const SizedBox(height: ManisSpace.s3),
                  TextField(
                    decoration: InputDecoration(
                      hintText: 'Search name or WhatsApp number',
                      hintStyle: text.bodyMedium?.copyWith(color: c.inkMuted),
                      prefixIcon: const Icon(CupertinoIcons.search),
                    ),
                    textInputAction: TextInputAction.search,
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  const SizedBox(height: ManisSpace.s3),
                  if (all == null)
                    AsyncView(
                      subject: 'customers',
                      value: value,
                      onRetry: () => ref.invalidate(customersProvider),
                      builder: (_) => const SizedBox.shrink(),
                    )
                  else if (all.isEmpty)
                    const EmptyState(
                      'No customers yet',
                      hint: 'Customers appear here after they message the bot.',
                    )
                  else ...[
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: ManisSpace.s2,
                      runSpacing: ManisSpace.s1,
                      children: [
                        Text(
                          'All customers',
                          style: text.titleSmall?.copyWith(fontSize: 17),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: c.blush,
                            borderRadius: BorderRadius.circular(ManisRadius.sm),
                          ),
                          child: Text(
                            _query.trim().isEmpty
                                ? '${all.length} '
                                      '${all.length == 1 ? 'customer' : 'customers'}'
                                : '${shown.length} of ${all.length} customers',
                            style: text.labelMedium?.copyWith(
                              color: c.inkOnBlush,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: ManisSpace.s3),
                    if (shown.isEmpty)
                      EmptyState('No customers match "${_query.trim()}"')
                    else
                      for (final item in shown) ...[
                        _CustomerCard(
                          key: ValueKey(item.customerId),
                          customer: item,
                          online: online,
                          busy: _busyIds.contains(item.customerId),
                          largeText: largeText,
                          onEdit: () => _editFromDirectory(item),
                          onDelete: () => _deleteFromDirectory(item),
                        ),
                        const SizedBox(height: ManisSpace.s3),
                      ],
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CustomerNoticeBanner extends StatelessWidget {
  const _CustomerNoticeBanner({required this.notice});
  final _CustomerNotice notice;

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    final isUpdated = notice.kind == _CustomerNoticeKind.updated;
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: isUpdated ? c.successSoft : c.dangerSoft,
        borderRadius: BorderRadius.circular(ManisRadius.sm),
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          notice.message,
          style: text.labelLarge?.copyWith(
            color: isUpdated ? c.success : c.danger,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _CustomerCard extends StatelessWidget {
  const _CustomerCard({
    super.key,
    required this.customer,
    required this.online,
    required this.busy,
    required this.largeText,
    required this.onEdit,
    required this.onDelete,
  });

  final Customer customer;
  final bool online;
  final bool busy;
  final bool largeText;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    final allergy = present(customer.profile.allergyAlert);
    final shape = present(customer.profile.preferredNailShape);

    final menuButton = PopupMenuButton<_CustomerAction>(
      tooltip: 'Profile actions for ${customer.name}',
      enabled: online && !busy,
      icon: Icon(CupertinoIcons.ellipsis, color: c.inkMuted),
      onSelected: (action) {
        switch (action) {
          case _CustomerAction.edit:
            onEdit();
          case _CustomerAction.delete:
            onDelete();
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: _CustomerAction.edit,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Edit profile', style: text.titleSmall),
              Text('Profile details and allergy notes', style: text.bodySmall),
            ],
          ),
        ),
        PopupMenuItem(
          value: _CustomerAction.delete,
          child: Text(
            'Delete profile',
            style: text.titleSmall?.copyWith(color: c.danger),
          ),
        ),
      ],
    );

    final openTap = Semantics(
      button: true,
      hint: 'Opens customer profile',
      child: InkWell(
        onTap: () => context.go('/customers/${customer.customerId}'),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              ManisSpace.s4,
              ManisSpace.s3,
              ManisSpace.s2,
              ManisSpace.s3,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  customer.name,
                  style: text.titleSmall?.copyWith(fontSize: 16),
                ),
                if (customer.whatsappPhone.isNotEmpty &&
                    customer.whatsappPhone != customer.name)
                  Text(customer.whatsappPhone, style: text.bodySmall),
                if (allergy != null || shape != null) ...[
                  const SizedBox(height: ManisSpace.s2),
                  Wrap(
                    spacing: ManisSpace.s2,
                    runSpacing: ManisSpace.s2,
                    children: [
                      if (allergy != null)
                        StatusLabel(
                          'Allergy: $allergy',
                          tone: Tone.danger,
                          icon: CupertinoIcons.exclamationmark_triangle,
                        ),
                      if (shape != null) StatusLabel('Shape: $shape'),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    return Card(
      clipBehavior: Clip.antiAlias,
      child: largeText
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                openTap,
                Align(alignment: Alignment.centerRight, child: menuButton),
              ],
            )
          : Row(
              children: [
                Expanded(child: openTap),
                Padding(
                  padding: const EdgeInsets.only(right: ManisSpace.s1),
                  child: menuButton,
                ),
              ],
            ),
    );
  }
}
