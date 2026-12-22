import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/manis_theme.dart';
import '../../services/chatbot_client.dart';
import '../../services/offline.dart' show loadLimit;
import '../../widgets/async_view.dart';
import '../../widgets/readable.dart';
import '../../widgets/status_label.dart';

enum _LogFilter { all, flagged, active, unresolved }

enum _WorkspaceTab { logs, faqs }

/// UI-09 Chatbot and FAQ (`4:241`, `28:377`, `28:231`, `28:281`, `208:164`).
class ChatbotScreen extends ConsumerStatefulWidget {
  const ChatbotScreen({super.key});

  @override
  ConsumerState<ChatbotScreen> createState() => _ChatbotScreenState();
}

class _ChatbotScreenState extends ConsumerState<ChatbotScreen> {
  var _tab = _WorkspaceTab.logs;
  List<ChatMessageLog> _logs = [];
  var _logLimit = logPageSize;
  List<FaqEntry> _faqs = [];
  var _loading = true;
  Object? _logsError, _faqsError;
  _LogFilter _filter = _LogFilter.all;
  var _logQuery = '';
  var _faqQuery = '';
  final _logSearchController = TextEditingController();
  final _faqSearchController = TextEditingController();
  String? _faqNotice;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _logSearchController.dispose();
    _faqSearchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final repo = ref.read(botAdminRepositoryProvider);
    Future<Object?> errorOf(Future<void> Function() load) async {
      try {
        await load().timeout(loadLimit);
        return null;
      } catch (e) {
        return e;
      }
    }

    // Each tab fails on its own: broken FAQs must not hide the chats (D15).
    final [logsError, faqsError] = await Future.wait([
      errorOf(() async => _logs = await repo.fetchLogs(limit: _logLimit)),
      errorOf(() async => _faqs = await repo.fetchFaqs()),
    ]);
    if (!mounted) return;
    setState(() {
      _logsError = logsError;
      _faqsError = faqsError;
      _loading = false;
    });
  }

  /// Fetches one more page; keeps the list on screen while it loads.
  Future<void> _loadOlder() async {
    final next = _logLimit + logPageSize;
    try {
      final logs = await ref
          .read(botAdminRepositoryProvider)
          .fetchLogs(limit: next);
      if (!mounted) return;
      setState(() {
        _logLimit = next;
        _logs = logs;
      });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't load older messages.")),
      );
    }
  }

  Future<void> _markFeedback(ChatMessageLog log, ReplyVerdict next) async {
    final target = log.feedback == next ? ReplyVerdict.unreviewed : next;
    final prev = log.feedback;
    setState(() {
      _logs = [
        for (final item in _logs)
          if (item.messageId == log.messageId)
            item.copyWith(feedback: target)
          else
            item,
      ];
    });
    try {
      await ref
          .read(botAdminRepositoryProvider)
          .setMessageFeedback(log.messageId, target);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _logs = [
          for (final item in _logs)
            if (item.messageId == log.messageId)
              item.copyWith(feedback: prev)
            else
              item,
        ];
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to update reply feedback.')),
      );
    }
  }

  /// The editor stays open until the save succeeds (D13).
  Future<void> _openFaqEditor([FaqEntry? existing]) =>
      Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute(
          builder: (_) => FaqEditorScreen(
            existing: existing,
            onSave: (question, answer) => _saveFaq(existing, question, answer),
          ),
        ),
      );

  Future<bool> _saveFaq(
    FaqEntry? existing,
    String question,
    String answer,
  ) async {
    try {
      final entry = await ref
          .read(botAdminRepositoryProvider)
          .saveFaq(id: existing?.id, question: question, answer: answer);
      if (!mounted) return true;
      setState(() {
        if (existing == null) {
          _faqs = [entry, ..._faqs];
        } else {
          _faqs = [
            for (final f in _faqs)
              if (f.id == entry.id) entry else f,
          ];
        }
        _faqNotice = 'FAQ saved.';
      });
      return true;
    } catch (_) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to save FAQ entry.')),
      );
      return false;
    }
  }

  Future<void> _deleteFaq(FaqEntry faq) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _DeleteFaqDialog(question: faq.question),
    );
    if (ok != true || !mounted) return;
    try {
      await ref.read(botAdminRepositoryProvider).deleteFaq(faq.id);
      if (!mounted) return;
      setState(() {
        _faqs = _faqs.where((f) => f.id != faq.id).toList();
        _faqNotice = 'FAQ deleted.';
      });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to delete FAQ entry.')),
      );
    }
  }

  /// One message list per customer, oldest first. Conversations keep the
  /// repo's order (latest activity first). A filter keeps whole
  /// conversations: Flagged has a wrong AI reply, Active a message in the
  /// last 24 hours, Unresolved an AI reply nobody reviewed. A search keeps
  /// only the matching messages unless it matches the name or phone.
  List<List<ChatMessageLog>> get _conversations {
    final byCustomer = <String, List<ChatMessageLog>>{};
    for (final l in _logs) {
      (byCustomer[l.customerId] ??= []).add(l);
    }
    final q = _logQuery.trim().toLowerCase();
    final dayAgo = DateTime.now().subtract(const Duration(hours: 24));
    bool hasReply(List<ChatMessageLog> msgs, ReplyVerdict v) =>
        msgs.any((l) => l.sender == MessageSender.bot && l.feedback == v);
    bool whoMatches(ChatMessageLog l) =>
        (l.customerName?.toLowerCase().contains(q) ?? false) ||
        (l.whatsappPhone?.toLowerCase().contains(q) ?? false);
    return [
      for (final msgs in byCustomer.values)
        if (switch (_filter) {
          _LogFilter.all => true,
          _LogFilter.flagged => hasReply(msgs, ReplyVerdict.wrong),
          _LogFilter.active => msgs.any((l) => l.createdAt.isAfter(dayAgo)),
          _LogFilter.unresolved => hasReply(msgs, ReplyVerdict.unreviewed),
        })
          if ([
                for (final l in msgs)
                  if (q.isEmpty ||
                      whoMatches(l) ||
                      l.content.toLowerCase().contains(q))
                    l,
              ]
              case final shown when shown.isNotEmpty)
            shown..sort((a, b) => a.createdAt.compareTo(b.createdAt)),
    ];
  }

  List<FaqEntry> get _filteredFaqs {
    final q = _faqQuery.trim().toLowerCase();
    if (q.isEmpty) return _faqs;
    return [
      for (final f in _faqs)
        if (f.question.toLowerCase().contains(q) ||
            f.answer.toLowerCase().contains(q))
          f,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 18;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Chatbot and FAQ'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : _load,
            icon: const Icon(CupertinoIcons.refresh),
          ),
        ],
      ),
      // A refresh keeps what is already loaded on screen (D10).
      body: _loading && _logs.isEmpty && _faqs.isEmpty
          ? LoadingCard('chatbot', onRetry: _load)
          : Readable(
              builder: (_, insets) => RefreshIndicator(
                onRefresh: _load,
                child: _tab == _WorkspaceTab.logs
                    ? _buildLogsList(context, c, text, insets, largeText)
                    : _buildFaqsList(context, c, text, insets, largeText),
              ),
            ),
    );
  }

  Widget _tabSwitcher(ManisColors c, TextTheme text, bool largeText) {
    Widget seg(String label, _WorkspaceTab target) {
      final selected = _tab == target;
      return Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? c.blush : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => setState(() => _tab = target),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: text.labelLarge?.copyWith(
                      color: selected ? c.inkOnBlush : c.inkMuted,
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

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(25),
      ),
      child: largeText
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                seg('Chat Logs', _WorkspaceTab.logs),
                const SizedBox(height: 4),
                seg('FAQ Entries', _WorkspaceTab.faqs),
              ],
            )
          : Row(
              children: [
                Expanded(child: seg('Chat Logs', _WorkspaceTab.logs)),
                const SizedBox(width: 4),
                Expanded(child: seg('FAQ Entries', _WorkspaceTab.faqs)),
              ],
            ),
    );
  }

  Widget _buildLogsList(
    BuildContext context,
    ManisColors c,
    TextTheme text,
    EdgeInsets insets,
    bool largeText,
  ) {
    final logs = _conversations;
    final canLoadMore = _logs.length >= _logLimit;
    final extraTail = logs.isEmpty ? 1 : (canLoadMore ? 1 : 0);

    return ListView.separated(
      padding: insets,
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: 1 + logs.length + extraTail,
      separatorBuilder: (_, _) => const SizedBox(height: ManisSpace.s3),
      itemBuilder: (_, index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _tabSwitcher(c, text, largeText),
              const SizedBox(height: ManisSpace.s3),
              TextField(
                controller: _logSearchController,
                onChanged: (v) => setState(() => _logQuery = v),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search customer conversations…',
                  hintStyle: text.bodyMedium?.copyWith(color: c.inkMuted),
                  prefixIcon: const Icon(CupertinoIcons.search),
                ),
              ),
              const SizedBox(height: ManisSpace.s2),
              Wrap(
                spacing: ManisSpace.s2,
                runSpacing: ManisSpace.s2,
                children: [
                  for (final f in _LogFilter.values)
                    _FilterChipPill(
                      label: switch (f) {
                        _LogFilter.all => 'All',
                        _LogFilter.flagged => 'Flagged',
                        _LogFilter.active => 'Active',
                        _LogFilter.unresolved => 'Unresolved',
                      },
                      selected: _filter == f,
                      onTap: () => setState(() => _filter = f),
                    ),
                ],
              ),
              OutOfDateNotice(
                show: _logsError != null && _logs.isNotEmpty,
                onRetry: _loading ? null : _load,
                margin: const EdgeInsets.only(top: ManisSpace.s3),
              ),
            ],
          );
        }

        if (_logsError case final e? when _logs.isEmpty) {
          return _loading
              ? LoadingCard('chat logs', onRetry: _load)
              : ErrorCard(subject: 'chat logs', error: e, onRetry: _load);
        }
        if (logs.isEmpty) {
          return EmptyState(
            _logs.isEmpty ? 'No conversations yet' : 'No conversations match',
          );
        }

        final logIndex = index - 1;
        if (logIndex == logs.length) {
          return Center(
            child: TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
              onPressed: _loadOlder,
              child: const Text('Load older messages'),
            ),
          );
        }

        return _ConversationCard(
          messages: logs[logIndex],
          onMark: _markFeedback,
          onUpdateFaq: () => setState(() => _tab = _WorkspaceTab.faqs),
        );
      },
    );
  }

  Widget _buildFaqsList(
    BuildContext context,
    ManisColors c,
    TextTheme text,
    EdgeInsets insets,
    bool largeText,
  ) {
    final faqs = _filteredFaqs;
    return ListView.separated(
      padding: insets,
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: 1 + (faqs.isEmpty ? 1 : faqs.length),
      separatorBuilder: (_, _) => const SizedBox(height: ManisSpace.s3),
      itemBuilder: (_, index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _tabSwitcher(c, text, largeText),
              const SizedBox(height: ManisSpace.s3),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: ManisSpace.s2,
                runSpacing: ManisSpace.s2,
                children: [
                  Text('Knowledge base', style: text.titleSmall),
                  FilledButton(
                    onPressed: () => _openFaqEditor(),
                    child: const Text('+ Add FAQ'),
                  ),
                ],
              ),
              const SizedBox(height: ManisSpace.s2),
              TextField(
                controller: _faqSearchController,
                onChanged: (v) => setState(() => _faqQuery = v),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search FAQ questions…',
                  hintStyle: text.bodyMedium?.copyWith(color: c.inkMuted),
                  prefixIcon: const Icon(CupertinoIcons.search),
                ),
              ),
              if (_faqNotice case final msg?) ...[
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
              OutOfDateNotice(
                show: _faqsError != null && _faqs.isNotEmpty,
                onRetry: _loading ? null : _load,
                margin: const EdgeInsets.only(top: ManisSpace.s3),
              ),
            ],
          );
        }

        if (_faqsError case final e? when _faqs.isEmpty) {
          return _loading
              ? LoadingCard('FAQs', onRetry: _load)
              : ErrorCard(subject: 'FAQs', error: e, onRetry: _load);
        }
        if (faqs.isEmpty) {
          final query = _faqQuery.trim();
          return query.isEmpty
              ? const EmptyState(
                  'No FAQ entries yet',
                  hint: 'Tap + Add FAQ to add one.',
                )
              : EmptyState('No FAQ entries match "$query"');
        }

        final faq = faqs[index - 1];
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(ManisSpace.s3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(faq.question, style: text.titleSmall),
                const SizedBox(height: ManisSpace.s1),
                Text(
                  faq.answer,
                  style: text.bodyMedium?.copyWith(color: c.inkMuted),
                ),
                const SizedBox(height: ManisSpace.s2),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: ManisSpace.s2,
                  runSpacing: ManisSpace.s2,
                  children: [
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: c.action,
                        side: BorderSide(color: c.lineStrong),
                      ),
                      onPressed: () => _openFaqEditor(faq),
                      child: const Text('Edit'),
                    ),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: c.danger,
                        side: BorderSide(color: c.lineStrong),
                      ),
                      onPressed: () => _deleteFaq(faq),
                      child: const Text('Delete'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _FilterChipPill extends StatelessWidget {
  const _FilterChipPill({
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
          side: selected ? BorderSide.none : BorderSide(color: c.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Center(
                widthFactor: 1,
                child: Text(
                  label,
                  style: text.labelMedium?.copyWith(
                    color: selected ? c.inkOnBlush : c.inkMuted,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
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

/// UI-09 Chat Logs (`4:241`): one customer's WhatsApp thread as bubbles,
/// customer on the left, AI replies on the right, oldest first.
class _ConversationCard extends StatelessWidget {
  const _ConversationCard({
    required this.messages,
    required this.onMark,
    required this.onUpdateFaq,
  });

  final List<ChatMessageLog> messages;
  final Future<void> Function(ChatMessageLog, ReplyVerdict) onMark;
  final VoidCallback onUpdateFaq;

  String _formatTime(DateTime dt) {
    final local = dt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '${local.month}/${local.day} $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    final first = messages.first;
    final name = first.customerName?.trim() ?? '';
    final phone = first.whatsappPhone?.trim() ?? '';
    final who = name.isNotEmpty
        ? name
        : (phone.isNotEmpty ? phone : 'Customer');
    final flagged = messages.any(
      (l) => l.sender == MessageSender.bot && l.feedback == ReplyVerdict.wrong,
    );
    final labelStyle = text.labelMedium?.copyWith(
      color: c.action,
      fontWeight: FontWeight.w600,
    );

    Widget bubble(ChatMessageLog log) {
      final isBot = log.sender == MessageSender.bot;
      final isOk = log.feedback == ReplyVerdict.ok;
      final isWrong = log.feedback == ReplyVerdict.wrong;
      final verdict = isWrong ? ' · Flagged' : (isOk ? ' · Reviewed OK' : '');
      return Padding(
        padding: EdgeInsets.only(left: isBot ? 40 : 0, right: isBot ? 0 : 40),
        child: Column(
          crossAxisAlignment: isBot
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            MergeSemantics(
              child: Container(
                padding: const EdgeInsets.all(ManisSpace.s3),
                decoration: BoxDecoration(
                  color: isBot ? c.blushSoft : c.surface,
                  borderRadius: BorderRadius.circular(ManisRadius.sm),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isBot ? 'AI-generated reply$verdict' : who,
                      style: labelStyle,
                    ),
                    const SizedBox(height: 4),
                    Text(log.content, style: text.bodyMedium),
                  ],
                ),
              ),
            ),
            if (isBot) ...[
              const SizedBox(height: ManisSpace.s1),
              Wrap(
                spacing: ManisSpace.s2,
                runSpacing: ManisSpace.s2,
                children: [
                  Semantics(
                    selected: isWrong,
                    child: OutlinedButton.icon(
                      onPressed: () => onMark(log, ReplyVerdict.wrong),
                      style: isWrong
                          ? OutlinedButton.styleFrom(
                              backgroundColor: c.dangerSoft,
                              foregroundColor: c.danger,
                              side: BorderSide(color: c.danger),
                            )
                          : null,
                      icon: const Icon(CupertinoIcons.xmark_circle, size: 18),
                      label: const Text('Wrong'),
                    ),
                  ),
                  Semantics(
                    selected: isOk,
                    child: OutlinedButton.icon(
                      onPressed: () => onMark(log, ReplyVerdict.ok),
                      style: isOk
                          ? OutlinedButton.styleFrom(
                              backgroundColor: c.successSoft,
                              foregroundColor: c.success,
                              side: BorderSide(color: c.success),
                            )
                          : null,
                      icon: const Icon(
                        CupertinoIcons.check_mark_circled,
                        size: 18,
                      ),
                      label: const Text('OK'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      );
    }

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(ManisSpace.s3),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: ManisSpace.s2,
              runSpacing: ManisSpace.s1,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text('Customer', style: text.titleSmall),
                    ),
                    Text(
                      [
                        'WhatsApp conversation',
                        if (phone.isNotEmpty) phone,
                        _formatTime(messages.last.createdAt),
                      ].join(' · '),
                      style: text.bodySmall,
                    ),
                  ],
                ),
                if (flagged)
                  const StatusLabel('Needs review', tone: Tone.blush),
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(ManisSpace.s3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, log) in messages.indexed) ...[
                  if (i > 0) const SizedBox(height: ManisSpace.s2),
                  bubble(log),
                ],
              ],
            ),
          ),
          if (flagged) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(ManisSpace.s3),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: ManisSpace.s2,
                runSpacing: ManisSpace.s2,
                children: [
                  Text(
                    'Flagged: incorrect reply',
                    style: text.labelLarge?.copyWith(
                      color: c.action,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: c.blush,
                      foregroundColor: c.inkOnBlush,
                    ),
                    onPressed: onUpdateFaq,
                    child: const Text('Update FAQ →'),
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

/// UI-09B Edit answer (`28:231`) & UI-09C Add FAQ (`28:281`).
class FaqEditorScreen extends StatefulWidget {
  const FaqEditorScreen({super.key, this.existing, required this.onSave});
  final FaqEntry? existing;

  /// Saves and returns true, or says what went wrong and returns false.
  final Future<bool> Function(String question, String answer) onSave;

  @override
  State<FaqEditorScreen> createState() => _FaqEditorScreenState();
}

class _FaqEditorScreenState extends State<FaqEditorScreen> {
  final _form = GlobalKey<FormState>();
  late final _isNew = widget.existing == null;
  late final _question = TextEditingController(
    text: widget.existing?.question ?? '',
  );
  late final _answer = TextEditingController(
    text: widget.existing?.answer ?? '',
  );

  @override
  void dispose() {
    _question.dispose();
    _answer.dispose();
    super.dispose();
  }

  var _saving = false;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final saved = await widget.onSave(
      _question.text.trim(),
      _answer.text.trim(),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    // Not if the owner already went back while it was saving.
    if (saved && (ModalRoute.isCurrentOf(context) ?? false)) {
      Navigator.pop(context);
    }
  }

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
      onPressed: _saving ? null : () => Navigator.pop(context),
      child: const Text('Cancel'),
    );
    final saveBtn = FilledButton(
      onPressed: _saving ? null : _submit,
      child: Text(
        _saving
            ? 'Saving…'
            : _isNew
            ? 'Save FAQ'
            : 'Save changes',
      ),
    );

    return Scaffold(
      appBar: AppBar(title: Text(_isNew ? 'Add FAQ' : 'Edit answer')),
      body: Readable(
        builder: (_, insets) => Form(
          key: _form,
          child: ListView(
            padding: insets,
            children: [
              Text('CUSTOMER ASSISTANT / FAQ', style: text.labelSmall),
              const SizedBox(height: ManisSpace.s1),
              Text(
                _isNew ? 'New FAQ entry' : 'Update an answer',
                style: text.displayMedium,
              ),
              const SizedBox(height: ManisSpace.s1),
              Text(
                _isNew
                    ? 'Save this entry to add it to the FAQ knowledge base.'
                    : 'Revise the reply for this existing question.',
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
                        'FAQ entry',
                        style: text.titleSmall?.copyWith(fontSize: 17),
                      ),
                      const SizedBox(height: ManisSpace.s3),
                      Text(
                        'Question',
                        style: text.labelMedium?.copyWith(
                          color: c.inkMuted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      TextFormField(
                        key: const ValueKey('faq_question_field'),
                        controller: _question,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          hintText: 'e.g. Can I reschedule my appointment?',
                          hintStyle: text.bodyMedium?.copyWith(
                            color: c.inkMuted,
                          ),
                        ),
                        validator: (v) => (v?.trim().isEmpty ?? true)
                            ? 'Enter a question.'
                            : null,
                      ),
                      const SizedBox(height: ManisSpace.s3),
                      Text(
                        'Answer',
                        style: text.labelMedium?.copyWith(
                          color: c.inkMuted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      TextFormField(
                        key: const ValueKey('faq_answer_field'),
                        controller: _answer,
                        textCapitalization: TextCapitalization.sentences,
                        minLines: 4,
                        maxLines: 6,
                        decoration: InputDecoration(
                          hintText: 'Write a clear reply for WhatsApp…',
                          hintStyle: text.bodyMedium?.copyWith(
                            color: c.inkMuted,
                          ),
                        ),
                        validator: (v) => (v?.trim().isEmpty ?? true)
                            ? 'Enter an answer.'
                            : null,
                      ),
                      const SizedBox(height: ManisSpace.s2),
                      Text(
                        'Keep the answer short and easy to read in chat.',
                        style: text.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: ManisSpace.s3),
              Container(
                padding: const EdgeInsets.all(ManisSpace.s3),
                decoration: BoxDecoration(
                  color: c.blushSoft,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Used in WhatsApp',
                      style: text.labelLarge?.copyWith(
                        color: c.action,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'The booking assistant can use saved FAQ answers when '
                      'replying to customers in WhatsApp.',
                      style: text.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: ManisSpace.s4),
              if (largeText) ...[
                saveBtn,
                const SizedBox(height: ManisSpace.s2),
                cancelBtn,
              ] else
                Row(
                  children: [
                    Expanded(child: cancelBtn),
                    const SizedBox(width: ManisSpace.s2),
                    Expanded(child: saveBtn),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeleteFaqDialog extends StatelessWidget {
  const _DeleteFaqDialog({required this.question});
  final String question;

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
    final deleteBtn = FilledButton(
      onPressed: () => Navigator.pop(context, true),
      child: const Text('Delete FAQ'),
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
              Text('FAQ MANAGEMENT', style: text.labelSmall),
              const SizedBox(height: ManisSpace.s2),
              Text(
                'Delete this FAQ?',
                style: text.headlineSmall?.copyWith(fontSize: 21),
              ),
              const SizedBox(height: ManisSpace.s2),
              Text(question, style: text.titleSmall),
              const SizedBox(height: ManisSpace.s2),
              Text(
                'This removes the question and answer from your FAQ list.',
                style: text.bodySmall?.copyWith(fontSize: 13),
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
