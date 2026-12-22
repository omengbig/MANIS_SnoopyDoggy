import 'package:material_ui/material_ui.dart';

import '../core/theme/manis_theme.dart';

/// Asks before a data-changing action with the branded card (Figma `187:87`,
/// `387:962`, `387:978`, `387:1231`). Resolves false on [cancelLabel] or a tap
/// outside. A null [cancelLabel] leaves one button, for plain notices.
Future<bool> confirmAction(
  BuildContext context, {
  required String eyebrow,
  required String title,
  required String confirmLabel,
  String? message,

  /// What the action applies to; boxed when it has a [detail] line.
  String? subject,
  String? detail,

  /// The new time a reschedule asks for.
  String? requested,
  String? cancelLabel = 'Cancel',
  bool destructive = false,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) {
        final c = ManisColors.of(context);
        final text = Theme.of(context).textTheme;
        final largeText = MediaQuery.textScalerOf(context).scale(14) > 18;
        const padding = EdgeInsets.symmetric(horizontal: 8, vertical: 6);

        final confirm = FilledButton(
          style: FilledButton.styleFrom(
            padding: padding,
            backgroundColor: destructive ? c.danger : null,
          ),
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmLabel, textAlign: TextAlign.center),
        );
        final cancel = cancelLabel == null
            ? null
            : OutlinedButton(
                style: OutlinedButton.styleFrom(
                  padding: padding,
                  foregroundColor: c.action,
                ),
                onPressed: () => Navigator.pop(context, false),
                child: Text(cancelLabel, textAlign: TextAlign.center),
              );

        return Dialog(
          backgroundColor: c.surface,
          insetPadding: const EdgeInsets.all(20),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(eyebrow, style: text.labelSmall),
                  const SizedBox(height: ManisSpace.s2),
                  Semantics(
                    namesRoute: true,
                    container: true,
                    child: Text(
                      title,
                      style: text.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (subject != null) ...[
                    const SizedBox(height: ManisSpace.s3),
                    if (detail == null)
                      Text(subject, style: text.titleSmall)
                    else
                      Container(
                        padding: const EdgeInsets.all(ManisSpace.s3),
                        decoration: BoxDecoration(
                          color: c.blushSoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(subject, style: text.titleSmall),
                            Text(
                              detail,
                              style: text.bodySmall?.copyWith(color: c.ink),
                            ),
                          ],
                        ),
                      ),
                  ],
                  if (requested != null) ...[
                    const SizedBox(height: ManisSpace.s3),
                    Text('Requested schedule', style: text.labelMedium),
                    const SizedBox(height: ManisSpace.s1),
                    Container(
                      padding: const EdgeInsets.all(ManisSpace.s3),
                      decoration: BoxDecoration(
                        color: c.surfaceRaised,
                        border: Border.all(color: c.lineStrong),
                        borderRadius: BorderRadius.circular(ManisRadius.sm),
                      ),
                      child: Text(requested, style: text.bodyMedium),
                    ),
                  ],
                  if (message != null) ...[
                    const SizedBox(height: ManisSpace.s3),
                    Text(
                      message,
                      style: text.bodyMedium?.copyWith(color: c.inkMuted),
                    ),
                  ],
                  const SizedBox(height: ManisSpace.s4),
                  if (cancel == null)
                    confirm
                  else if (largeText) ...[
                    confirm,
                    const SizedBox(height: ManisSpace.s2),
                    cancel,
                  ] else
                    Row(
                      children: [
                        Expanded(child: cancel),
                        const SizedBox(width: ManisSpace.s2),
                        Expanded(child: confirm),
                      ],
                    ),
                ],
              ),
            ),
          ),
        );
      },
    ) ??
    false;

void showSnack(ScaffoldMessengerState messenger, String text) => messenger
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));
