import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/manis_theme.dart';
import '../../models/enums.dart';
import '../../models/inventory_item.dart';
import '../../providers/data_providers.dart';
import '../../widgets/async_view.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/readable.dart';
import '../../widgets/status_label.dart';

String _qty(InventoryItem i) =>
    '${i.quantity} ${i.unit}${i.quantity == 1 ? '' : 's'}';

enum _InventoryNoticeKind { updated, deleted }

class _InventoryNotice {
  const _InventoryNotice({required this.kind, required this.message});
  final _InventoryNoticeKind kind;
  final String message;
}

enum _ItemMenuAction { edit, delete }

enum _StockFilter { all, lowStock, outOfStock }

/// Upper bound for a typed quantity; catches slips like 1000.
const maxStock = 999;

/// UI-05 Inventory (FR-07, FR-08 label + filter, BR-13), redesigned to match
/// Figma frames `4:119`, `41:56`, `266:172`, `4:319`, `273:320`, `53:4`,
/// `266:309`, and `150:267`.
class InventoryScreen extends ConsumerStatefulWidget {
  const InventoryScreen({super.key});

  @override
  ConsumerState<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends ConsumerState<InventoryScreen> {
  final _search = TextEditingController();
  var _filter = _StockFilter.all;
  _InventoryNotice? _notice;

  /// Items with a save or delete in flight. Their controls stay disabled until
  /// the list is re-read, so a quick second tap can't save from a stale count.
  final _saving = <String>{};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Saves [item] and says how it went. False when it wasn't saved.
  Future<bool> _store(InventoryItem item) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (!ref.read(onlineProvider)) {
        // Queued on the device; sent when the connection returns.
        ref.read(pendingStockProvider.notifier).add(item);
        showSnack(
          messenger,
          'Saved on this phone: ${item.name}, ${_qty(item)}. '
          'It syncs when you are back online.',
        );
        return true;
      }
      await ref.read(inventoryRepositoryProvider).save(item);
      showSnack(messenger, 'Saved ${item.name}: ${_qty(item)}.');
      ref.invalidate(inventoryProvider);
      return true;
    } on ArgumentError catch (e) {
      showSnack(messenger, '${e.message}');
      return false;
    } catch (e) {
      showSnack(
        messenger,
        formatErrorMessage(
          e,
          "Couldn't save. Check your connection and try again.",
        ),
      );
      return false;
    }
  }

  /// The form stays open until the save succeeds (D13).
  Future<void> _edit(InventoryItem item) async {
    final saved = await Navigator.of(context, rootNavigator: true)
        .push<InventoryItem>(
          MaterialPageRoute(
            builder: (_) => InventoryItemFormScreen(item: item, onSave: _store),
          ),
        );
    if (saved == null || !mounted) return;
    setState(() {
      _saving.add(saved.itemId);
      _notice = _InventoryNotice(
        kind: _InventoryNoticeKind.updated,
        message: '${saved.name} updated',
      );
    });
    try {
      await ref.read(inventoryProvider.future);
    } catch (_) {
      // The list shows its own error; the save itself is done.
    } finally {
      if (mounted) setState(() => _saving.remove(saved.itemId));
    }
  }

  /// Blank itemId tells the repository to add a new item.
  Future<void> _add() => _edit(
    const InventoryItem(
      itemId: '',
      name: '',
      unit: '',
      quantity: 0,
      reorderLevel: 0,
    ),
  );

  Future<void> _confirmAndDelete(InventoryItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _DeleteInventoryDialog(itemName: item.name),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving.add(item.itemId));
    try {
      await ref.read(inventoryRepositoryProvider).delete(item.itemId);
      ref.read(pendingStockProvider.notifier).remove(item.itemId);
      ref.invalidate(inventoryProvider);
      await ref.read(inventoryProvider.future);
      if (mounted) {
        setState(() {
          _notice = _InventoryNotice(
            kind: _InventoryNoticeKind.deleted,
            message: '${item.name} deleted',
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
      if (mounted) setState(() => _saving.remove(item.itemId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    final online = ref.watch(onlineProvider);
    final value = ref.watch(inventoryProvider);
    final all = value.value ?? const <InventoryItem>[];
    final lowCount = all.where((i) => i.level == StockLevel.low).length;
    final outCount = all.where((i) => i.level == StockLevel.out).length;
    final query = _search.text.trim().toLowerCase();
    final items = [
      for (final i in all)
        if ((_filter == _StockFilter.all ||
                (_filter == _StockFilter.lowStock &&
                    i.level == StockLevel.low) ||
                (_filter == _StockFilter.outOfStock &&
                    i.level == StockLevel.out)) &&
            (query.isEmpty ||
                i.name.toLowerCase().contains(query) ||
                i.unit.toLowerCase().contains(query)))
          i,
    ];
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 18;

    return Scaffold(
      // Figma: background: #FFF9FA;
      appBar: AppBar(title: const Text('Inventory')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            // Figma: width: 390px; min-height: 844px;
            constraints: const BoxConstraints(maxWidth: 390, minHeight: 844),
            child: Readable(
              builder: (context, insets) => PullToRefresh(
                onRefresh: () => ref.refresh(inventoryProvider.future),
                child: ListView(
                  padding: insets,
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('SALON SUPPLIES', style: text.labelSmall),
                        const SizedBox(height: ManisSpace.s1),
                        Text('Stock levels', style: text.displayMedium),
                        const SizedBox(height: ManisSpace.s1),
                        Text(
                          'Review quantities and keep track of reorder points.',
                          style: text.bodySmall?.copyWith(fontSize: 13),
                        ),
                        if (_notice case final notice?) ...[
                          const SizedBox(height: ManisSpace.s3),
                          _InventoryNoticeBanner(notice: notice),
                        ],
                        const SizedBox(height: ManisSpace.s3),
                        Text(
                          'Search inventory',
                          style: text.labelMedium?.copyWith(
                            color: c.inkMuted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: ManisSpace.s1),
                        TextField(
                          controller: _search,
                          onChanged: (_) => setState(() {}),
                          textInputAction: TextInputAction.search,
                          decoration: InputDecoration(
                            hintText: 'Search items',
                            hintStyle: text.bodyMedium?.copyWith(
                              color: c.inkMuted,
                            ),
                          ),
                        ),
                        const SizedBox(height: ManisSpace.s3),
                        if (largeText)
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _FilterPill(
                                label: 'All items (${all.length})',
                                selected: _filter == _StockFilter.all,
                                onTap: () =>
                                    setState(() => _filter = _StockFilter.all),
                              ),
                              const SizedBox(height: ManisSpace.s2),
                              _FilterPill(
                                label: 'Low stock ($lowCount)',
                                selected: _filter == _StockFilter.lowStock,
                                onTap: () => setState(
                                  () => _filter = _StockFilter.lowStock,
                                ),
                              ),
                              const SizedBox(height: ManisSpace.s2),
                              _FilterPill(
                                label: 'Out of stock ($outCount)',
                                selected: _filter == _StockFilter.outOfStock,
                                onTap: () => setState(
                                  () => _filter = _StockFilter.outOfStock,
                                ),
                              ),
                            ],
                          )
                        else
                          Row(
                            children: [
                              Expanded(
                                child: _FilterPill(
                                  label: 'All items (${all.length})',
                                  selected: _filter == _StockFilter.all,
                                  onTap: () => setState(
                                    () => _filter = _StockFilter.all,
                                  ),
                                ),
                              ),
                              const SizedBox(width: ManisSpace.s2),
                              Expanded(
                                child: _FilterPill(
                                  label: 'Low stock ($lowCount)',
                                  selected: _filter == _StockFilter.lowStock,
                                  onTap: () => setState(
                                    () => _filter = _StockFilter.lowStock,
                                  ),
                                ),
                              ),
                              const SizedBox(width: ManisSpace.s2),
                              Expanded(
                                child: _FilterPill(
                                  label: 'Out of stock ($outCount)',
                                  selected: _filter == _StockFilter.outOfStock,
                                  onTap: () => setState(
                                    () => _filter = _StockFilter.outOfStock,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        const SizedBox(height: ManisSpace.s3),
                        if (!value.hasValue || items.isEmpty) ...[
                          AsyncView(
                            subject: 'inventory',
                            value: value,
                            onRetry: () => ref.invalidate(inventoryProvider),
                            builder: (_) => EmptyState(
                              query.isNotEmpty
                                  ? 'No matching items'
                                  : switch (_filter) {
                                      _StockFilter.all => 'No items yet',
                                      _StockFilter.lowStock =>
                                        'Nothing is low on stock',
                                      _StockFilter.outOfStock =>
                                        'Nothing is out of stock',
                                    },
                            ),
                          ),
                          const SizedBox(height: ManisSpace.s3),
                        ] else ...[
                          OutOfDateNotice(
                            show: isOutOfDate(value),
                            onRetry: value.isLoading
                                ? null
                                : () => ref.invalidate(inventoryProvider),
                          ),
                          for (final i in items) ...[
                            _InventoryCard(
                              item: i,
                              canEdit: !_saving.contains(i.itemId),
                              online: online,
                              largeText: largeText,
                              onEdit: () => _edit(i),
                              onDelete: () => _confirmAndDelete(i),
                            ),
                            const SizedBox(height: ManisSpace.s3),
                          ],
                        ],
                        const SizedBox(height: ManisSpace.s1),
                        SizedBox(
                          width: double.infinity,
                          child: Tooltip(
                            message: 'Add item',
                            child: FilledButton(
                              onPressed: online && !_saving.contains('')
                                  ? _add
                                  : null,
                              child: const Text('+ Add item'),
                            ),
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
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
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
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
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
      ),
    );
  }
}

class _InventoryNoticeBanner extends StatelessWidget {
  const _InventoryNoticeBanner({required this.notice});
  final _InventoryNotice notice;

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    final isUpdated = notice.kind == _InventoryNoticeKind.updated;
    final bg = isUpdated ? c.successSoft : c.dangerSoft;
    final fg = isUpdated ? c.success : c.danger;
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(ManisRadius.sm),
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          notice.message,
          style: text.labelLarge?.copyWith(
            color: fg,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _InventoryCard extends StatelessWidget {
  const _InventoryCard({
    required this.item,
    required this.canEdit,
    required this.online,
    required this.largeText,
    required this.onEdit,
    required this.onDelete,
  });

  final InventoryItem item;
  final bool canEdit;
  final bool online;
  final bool largeText;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;

    final menuButton = PopupMenuButton<_ItemMenuAction>(
      tooltip: 'More actions for ${item.name}',
      enabled: canEdit,
      icon: Icon(CupertinoIcons.ellipsis, color: c.inkMuted),
      onSelected: (action) {
        switch (action) {
          case _ItemMenuAction.edit:
            onEdit();
          case _ItemMenuAction.delete:
            onDelete();
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(
          value: _ItemMenuAction.edit,
          child: Text('Edit item'),
        ),
        PopupMenuItem(
          value: _ItemMenuAction.delete,
          enabled: online,
          child: Text('Delete item', style: TextStyle(color: c.danger)),
        ),
      ],
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          ManisSpace.s3,
          ManisSpace.s2,
          ManisSpace.s2,
          ManisSpace.s2,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (largeText) ...[
              Text(item.name, style: text.titleSmall),
              const SizedBox(height: ManisSpace.s1),
              StatusLabel.stock(item.level),
              const SizedBox(height: ManisSpace.s1),
              Text(
                '${_qty(item)} · Reorder at ${item.reorderLevel}',
                style: text.bodySmall,
              ),
              menuButton,
            ] else
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.name, style: text.titleSmall),
                        const SizedBox(height: 2),
                        Text(
                          '${_qty(item)} · Reorder at ${item.reorderLevel}',
                          style: text.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: ManisSpace.s2),
                  StatusLabel.stock(item.level),
                  menuButton,
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _DeleteInventoryDialog extends StatelessWidget {
  const _DeleteInventoryDialog({required this.itemName});
  final String itemName;

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 18;

    final cancelBtn = OutlinedButton(
      onPressed: () => Navigator.pop(context, false),
      child: const Text('Cancel'),
    );
    final deleteBtn = FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: c.danger,
        foregroundColor: c.onAction,
      ),
      onPressed: () => Navigator.pop(context, true),
      child: const Text('Delete item'),
    );

    return Dialog(
      backgroundColor: c.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'INVENTORY',
                style: text.labelSmall?.copyWith(color: c.danger),
              ),
              const SizedBox(height: ManisSpace.s2),
              Text(
                'Delete inventory item?',
                style: text.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: ManisSpace.s3),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: ManisSpace.s3,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: c.blushSoft,
                  borderRadius: BorderRadius.circular(ManisRadius.sm),
                ),
                child: Text(
                  itemName,
                  style: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: ManisSpace.s3),
              Text(
                'This will remove the item from your inventory. '
                'This can’t be undone.',
                style: text.bodyMedium?.copyWith(color: c.inkMuted),
              ),
              const SizedBox(height: ManisSpace.s4),
              if (largeText) ...[
                deleteBtn,
                const SizedBox(height: ManisSpace.s2),
                cancelBtn,
              ] else
                Row(
                  children: [
                    Expanded(child: cancelBtn),
                    const SizedBox(width: ManisSpace.s2),
                    Expanded(child: deleteBtn),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-page add/edit form matching Figma `4:319` (`Update stock`) and
/// `53:4` (`Add item`).
class InventoryItemFormScreen extends StatefulWidget {
  const InventoryItemFormScreen({
    super.key,
    required this.item,
    required this.onSave,
  });
  final InventoryItem item;

  /// Saves and returns true, or says what went wrong and returns false.
  final Future<bool> Function(InventoryItem edited) onSave;

  @override
  State<InventoryItemFormScreen> createState() =>
      _InventoryItemFormScreenState();
}

class _InventoryItemFormScreenState extends State<InventoryItemFormScreen> {
  final _form = GlobalKey<FormState>();
  late final _isNew = widget.item.itemId.isEmpty;
  late final _name = TextEditingController(text: widget.item.name);
  late final _unit = TextEditingController(text: widget.item.unit);
  late final _quantity = TextEditingController(text: '${widget.item.quantity}');
  late final _reorder = TextEditingController(
    text: '${widget.item.reorderLevel}',
  );

  @override
  void dispose() {
    _name.dispose();
    _unit.dispose();
    _quantity.dispose();
    _reorder.dispose();
    super.dispose();
  }

  static String? _wholeNumber(String? v) {
    final n = int.tryParse(v?.trim() ?? '');
    if (n == null) return 'Enter a whole number.';
    if (n < 0) return 'Cannot be below 0.';
    if (n > maxStock) return 'Enter $maxStock or less.';
    return null;
  }

  static String? _required(String? v) =>
      (v?.trim() ?? '').isEmpty ? 'Required.' : null;

  var _saving = false;

  Future<void> _submit() async {
    // The keyboard's Done key can submit again while a save is running.
    if (_saving || !_form.currentState!.validate()) return;
    final edited = InventoryItem(
      itemId: widget.item.itemId,
      name: _name.text.trim(),
      unit: _unit.text.trim(),
      quantity: int.parse(_quantity.text.trim()),
      reorderLevel: int.parse(_reorder.text.trim()),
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
    final reorderUnit =
        '${widget.item.reorderLevel} ${widget.item.unit}'
        '${widget.item.reorderLevel == 1 ? '' : 's'}';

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
      appBar: AppBar(title: Text(_isNew ? 'Add item' : 'Update stock')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            // Figma: width: 390px; min-height: 844px;
            constraints: const BoxConstraints(maxWidth: 390, minHeight: 844),
            child: Readable(
              builder: (_, insets) => Form(
                key: _form,
                child: ListView(
                  padding: insets,
                  children: [
                    Text(
                      _isNew ? 'INVENTORY / NEW ITEM' : 'INVENTORY / EDIT ITEM',
                      style: text.labelSmall,
                    ),
                    const SizedBox(height: ManisSpace.s1),
                    Text(
                      _isNew ? 'New inventory item' : widget.item.name,
                      style: text.displayMedium,
                    ),
                    const SizedBox(height: ManisSpace.s1),
                    Text(
                      _isNew
                          ? 'Enter the starting stock and set a reorder level.'
                          : 'Adjust the on-hand quantity and reorder level.',
                      style: text.bodySmall?.copyWith(fontSize: 13),
                    ),
                    const SizedBox(height: ManisSpace.s3),
                    if (!_isNew) ...[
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
                                runSpacing: ManisSpace.s1,
                                children: [
                                  Text('Current stock', style: text.titleSmall),
                                  StatusLabel.stock(widget.item.level),
                                ],
                              ),
                              const SizedBox(height: ManisSpace.s2),
                              Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                spacing: ManisSpace.s2,
                                children: [
                                  Text('On hand', style: text.bodySmall),
                                  Text(
                                    _qty(widget.item),
                                    style: text.labelLarge,
                                  ),
                                ],
                              ),
                              const SizedBox(height: ManisSpace.s1),
                              Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                spacing: ManisSpace.s2,
                                children: [
                                  Text('Reorder level', style: text.bodySmall),
                                  Text(reorderUnit, style: text.labelLarge),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: ManisSpace.s3),
                    ],
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(ManisSpace.s3),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            label('Item name'),
                            TextFormField(
                              key: const ValueKey('inventory_name_field'),
                              controller: _name,
                              autofocus: _isNew,
                              decoration: InputDecoration(
                                hintText: 'e.g. Nail files',
                                hintStyle: text.bodyMedium?.copyWith(
                                  color: c.inkMuted,
                                ),
                              ),
                              textCapitalization: TextCapitalization.sentences,
                              textInputAction: TextInputAction.next,
                              validator: _required,
                            ),
                            const SizedBox(height: ManisSpace.s3),
                            label('Quantity on hand'),
                            TextFormField(
                              key: const ValueKey('inventory_quantity_field'),
                              controller: _quantity,
                              autofocus: !_isNew,
                              decoration: InputDecoration(
                                hintText: '0',
                                hintStyle: text.bodyMedium?.copyWith(
                                  color: c.inkMuted,
                                ),
                              ),
                              keyboardType: TextInputType.number,
                              textInputAction: TextInputAction.next,
                              validator: _wholeNumber,
                            ),
                            const SizedBox(height: ManisSpace.s3),
                            label('Unit (bottles, pieces, etc.)'),
                            TextFormField(
                              key: const ValueKey('inventory_unit_field'),
                              controller: _unit,
                              decoration: InputDecoration(
                                hintText: 'e.g. bottle, pack',
                                hintStyle: text.bodyMedium?.copyWith(
                                  color: c.inkMuted,
                                ),
                              ),
                              textInputAction: TextInputAction.next,
                              validator: _required,
                            ),
                            const SizedBox(height: ManisSpace.s3),
                            label('Reorder level'),
                            TextFormField(
                              key: const ValueKey('inventory_reorder_field'),
                              controller: _reorder,
                              decoration: InputDecoration(
                                hintText: '0',
                                hintStyle: text.bodyMedium?.copyWith(
                                  color: c.inkMuted,
                                ),
                              ),
                              keyboardType: TextInputType.number,
                              validator: _wholeNumber,
                              onFieldSubmitted: (_) => _submit(),
                            ),
                            const SizedBox(height: ManisSpace.s2),
                            Text(
                              _isNew
                                  ? 'Use zero or more for the quantity and reorder level.'
                                  : 'Enter a quantity of zero or more.',
                              style: text.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: ManisSpace.s3),
                    FilledButton(
                      onPressed: _saving ? null : _submit,
                      child: Text(
                        _saving
                            ? 'Saving…'
                            : _isNew
                            ? 'Save item'
                            : 'Save stock update',
                      ),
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
          ),
        ),
      ),
    );
  }
}
