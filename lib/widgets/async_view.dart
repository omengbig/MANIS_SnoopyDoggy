import 'dart:async';
// Riverpod exports a different AsyncError.
import 'dart:async' as async show AsyncError;
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/theme/manis_theme.dart';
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

String formatErrorMessage(Object error, String connectionFallback) {
  error = _firstError(error);
  if (error is ParallelWaitError || _isConnectionError(error)) {
    return connectionFallback;
  }
  if (error is PostgrestException) return error.message;
  if (error is StateError) return error.message;
  return error.toString();
}

/// Loading, error-with-retry and data states for one provider value.
/// A failed refresh keeps showing the last data instead of blanking the screen.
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
    data: builder,
    loading: () => LoadingCard(subject),
    error: (err, _) =>
        ErrorCard(subject: subject, error: err, onRetry: onRetry),
  );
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

/// Figma loading card (4:1114).
class LoadingCard extends StatelessWidget {
  const LoadingCard(this.subject, {super.key});

  final String subject;

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    return _FeedbackCard(
      title: 'Loading $subject…',
      message: 'Getting the latest details.',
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
