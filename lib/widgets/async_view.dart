import 'dart:async';
// Riverpod exports a different AsyncError.
import 'dart:async' as async show AsyncError;
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/theme/manis_theme.dart';
import '../repositories/repositories.dart' show SlotTakenException;
import '../services/cloudinary.dart' show PhotoUploadException;
import '../services/offline.dart' show isSavedCopy, loadLimit;
import 'confirm_dialog.dart';
import 'readable.dart';

/// `.wait` reports a record or list of per-future [async.AsyncError]s (null
/// where that future succeeded); this is the first real error inside.
Object _firstError(Object error) {
  if (error is async.AsyncError) return _firstError(error.error);
  if (error is! ParallelWaitError) return error;
  final first = switch (error.errors) {
    (final Object a, _) || (_, final Object a) => a,
    (final Object a, _, _) ||
    (_, final Object a, _) ||
    (_, _, final Object a) => a,
    final List<Object?> list => list.nonNulls.firstOrNull,
    _ => null,
  };
  return first == null ? error : _firstError(first);
}

/// The request never got an answer, so checking the connection may help.
bool _isConnectionError(Object error) =>
    error is SocketException ||
    error is http.ClientException ||
    error is TimeoutException ||
    error is AuthRetryableFetchException;

/// A plain message for a failed action. Only text this app wrote itself is
/// shown; server replies and exceptions are not (D15).
String formatErrorMessage(Object error, String connectionFallback) {
  error = _firstError(error);
  if (error is ParallelWaitError || _isConnectionError(error)) {
    return connectionFallback;
  }
  return switch (error) {
    StateError(:final message) => message,
    ArgumentError(:final message) => '$message',
    SlotTakenException() || PhotoUploadException() => '$error',
    // Refused by RLS, or the session is no longer valid.
    PostgrestException(code: '42501' || 'PGRST301' || 'PGRST303') =>
      "That wasn't allowed. Log out and back in, then try again.",
    _ => 'Something went wrong. Please try again.',
  };
}

/// Data is on screen but the last refresh failed (D10).
bool isOutOfDate(AsyncValue<Object?> value) =>
    value.hasValue &&
    ((value.hasError && !value.isLoading) || isSavedCopy(value.value));

/// Loading, error-with-retry and data states for one provider value.
/// A failed refresh keeps the last data on screen, with a notice above it.
class AsyncView<T> extends StatelessWidget {
  const AsyncView({
    super.key,
    required this.subject,
    required this.value,
    required this.onRetry,
    required this.builder,
  });

  /// What is being loaded, for the card titles: "Loading [subject]…" and
  /// "Couldn’t load [subject]".
  final String subject;
  final AsyncValue<T> value;
  final VoidCallback onRetry;
  final Widget Function(T data) builder;

  @override
  Widget build(BuildContext context) => value.when(
    skipError: true,
    // Keep loaded data on screen while it reloads. With nothing loaded, Retry
    // shows the loading card, so the owner sees that the tap did something.
    skipLoadingOnReload: value.hasValue,
    skipLoadingOnRefresh: value.hasValue,
    data: _withNotice,
    loading: () => LoadingCard(subject, onRetry: onRetry),
    error: (err, _) =>
        ErrorCard(subject: subject, error: err, onRetry: onRetry),
  );

  Widget _withNotice(T data) {
    final child = builder(data);
    // The same tree with or without the notice, so [child] keeps its state.
    return LayoutBuilder(
      builder: (_, box) {
        final wholeBody = box.hasBoundedHeight;
        final gutter = readableInsets(box.maxWidth).left;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OutOfDateNotice(
              show: isOutOfDate(value),
              onRetry: value.isLoading ? null : onRetry,
              margin: wholeBody
                  ? EdgeInsets.fromLTRB(gutter, ManisSpace.s3, gutter, 0)
                  : const EdgeInsets.only(bottom: ManisSpace.s3),
            ),
            wholeBody ? Expanded(child: child) : child,
          ],
        );
      },
    );
  }
}

/// Says that the data below it could not be refreshed (D10). Takes no space
/// unless [show] is true.
class OutOfDateNotice extends StatelessWidget {
  const OutOfDateNotice({
    super.key,
    required this.show,
    required this.onRetry,
    this.margin = const EdgeInsets.only(bottom: ManisSpace.s3),
  });

  final bool show;

  /// Null while a retry is running.
  final VoidCallback? onRetry;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) {
    if (!show) return const SizedBox.shrink();
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    return Container(
      margin: margin,
      padding: const EdgeInsets.only(left: ManisSpace.s3),
      decoration: BoxDecoration(
        color: c.warningSoft,
        borderRadius: BorderRadius.circular(ManisRadius.sm),
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                'Couldn’t refresh. This may be out of date.',
                style: text.bodySmall?.copyWith(color: c.ink),
              ),
            ),
          ),
          TextButton(
            onPressed: onRetry,
            style: TextButton.styleFrom(
              foregroundColor: c.ink,
              minimumSize: const Size(48, 48),
            ),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

/// Layout shared by the Figma "Shared feedback states" cards (4:1109): a
/// title, a plain message and, for loading and errors, something below them.
class _FeedbackCard extends StatelessWidget {
  const _FeedbackCard({
    required this.title,
    this.message,
    this.below,
    this.announce = false,
  });

  final String title;
  final String? message;
  final Widget? below;

  /// Screen readers read it out as soon as it appears.
  final bool announce;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final card = Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Semantics(
              liveRegion: announce,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  Text(title, style: text.titleSmall?.copyWith(fontSize: 16)),
                  if (message case final m?)
                    Text(m, style: text.bodySmall?.copyWith(fontSize: 13)),
                ],
              ),
            ),
            ?below,
          ],
        ),
      ),
    );
    // As a whole screen body it needs the page gutter and must scroll at
    // large text sizes; inside a list, the list already gives both.
    return LayoutBuilder(
      builder: (_, box) => box.hasBoundedHeight
          ? ListView(padding: readableInsets(box.maxWidth), children: [card])
          : card,
    );
  }
}

/// Figma loading card (4:1114). Halfway to [loadLimit] it says it is still
/// loading; at the limit it becomes the error card, even if retries of a
/// failing load are still running (D08).
class LoadingCard extends StatefulWidget {
  const LoadingCard(this.subject, {super.key, required this.onRetry});

  final String subject;
  final VoidCallback onRetry;

  @override
  State<LoadingCard> createState() => _LoadingCardState();
}

class _LoadingCardState extends State<LoadingCard> {
  late Timer _timer;

  /// Halves of [loadLimit] that have passed.
  var _halves = 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    _halves = 0;
    _timer = Timer.periodic(loadLimit ~/ 2, (timer) {
      setState(() => _halves++);
      if (_halves == 2) timer.cancel();
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    if (_halves == 2) {
      return ErrorCard(
        subject: widget.subject,
        error: TimeoutException(null, loadLimit),
        onRetry: () {
          setState(_start);
          widget.onRetry();
        },
      );
    }
    return _FeedbackCard(
      announce: _halves == 1,
      title: 'Loading ${widget.subject}…',
      message: _halves == 1 ? 'Still loading…' : 'Getting the latest details.',
      below: LinearProgressIndicator(
        minHeight: 5,
        borderRadius: BorderRadius.circular(4),
        color: c.action,
        backgroundColor: c.blushSoft,
      ),
    );
  }
}

/// Figma empty card (4:1120).
class EmptyState extends StatelessWidget {
  const EmptyState(this.text, {super.key, this.hint});
  final String text;

  /// Optional next step, e.g. "Pull down to check for new requests."
  final String? hint;

  @override
  Widget build(BuildContext context) =>
      _FeedbackCard(title: text, message: hint);
}

/// Figma error card (4:1124): what failed, a plain message and a full-width
/// Retry. Never shows the raw error.
class ErrorCard extends StatelessWidget {
  const ErrorCard({
    super.key,
    required this.subject,
    required this.error,
    required this.onRetry,
  });

  final String subject;
  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => _FeedbackCard(
    announce: true,
    title: 'Couldn’t load $subject',
    message: _isConnectionError(_firstError(error))
        ? 'Check your connection and try again.'
        : 'Something went wrong. Please try again.',
    below: FilledButton(onPressed: onRetry, child: const Text('Retry')),
  );
}

/// Shown where allergies would be when they failed to load (D11), so a missing
/// alert is never read as "no allergies".
class AllergyUnavailableCard extends StatelessWidget {
  const AllergyUnavailableCard({super.key, required this.onRetry});

  /// Null while a retry is running.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => _FeedbackCard(
    announce: true,
    title: 'Allergy information unavailable',
    message: 'It couldn’t be loaded.',
    below: FilledButton(onPressed: onRetry, child: const Text('Retry')),
  );
}

/// Pull-to-refresh for data the WhatsApp bot can change behind the owner's
/// back. On failure the current list stays and a snackbar says so.
/// [child] must be a scroll view with [AlwaysScrollableScrollPhysics].
class PullToRefresh extends StatelessWidget {
  const PullToRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
  });

  final Future<Object?> Function() onRefresh;
  final Widget child;

  @override
  Widget build(BuildContext context) => RefreshIndicator.adaptive(
    onRefresh: () async {
      final messenger = ScaffoldMessenger.of(context);
      try {
        await onRefresh();
      } catch (_) {
        showSnack(messenger, "Couldn't refresh. Showing the last loaded list.");
      }
    },
    child: child,
  );
}
