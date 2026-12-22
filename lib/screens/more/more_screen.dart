import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/manis_theme.dart';
import '../../providers/auth_controller.dart';
import '../../providers/theme_mode_provider.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/readable.dart';

/// NAV · More (`4:275`) and UI-12 Log out confirmation (`187:9`).
class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('More')),
      body: Readable(
        builder: (_, insets) => ListView(
          padding: insets,
          children: [
            Text('SALON TOOLS', style: text.labelSmall),
            const SizedBox(height: ManisSpace.s1),
            Text('Manage by.cashlyn', style: text.displayMedium),
            const SizedBox(height: ManisSpace.s1),
            Text(
              'Open the tools you use to run the salon.',
              style: text.bodySmall?.copyWith(fontSize: 13),
            ),
            const SizedBox(height: ManisSpace.s3),
            _MoreToolCard(
              title: 'Services',
              subtitle: 'Edit services, prices, and durations',
              onTap: () => context.go('/more/services'),
            ),
            const SizedBox(height: ManisSpace.s3),
            _MoreToolCard(
              title: 'Sales and reports',
              subtitle: 'View your ledger and export monthly sales',
              onTap: () => context.go('/more/reports'),
            ),
            const SizedBox(height: ManisSpace.s3),
            _MoreToolCard(
              title: 'Bot Logs & FAQ',
              subtitle: 'Review replies and update answers',
              onTap: () => context.go('/more/assistant'),
            ),
            const SizedBox(height: ManisSpace.s3),
            _MoreToolCard(
              title: 'Help',
              subtitle: 'Read quick guides for salon tasks',
              onTap: () => context.go('/more/help'),
            ),
            const SizedBox(height: ManisSpace.s3),
            _AppearanceCard(
              mode: ref.watch(themeModeProvider),
              onChanged: ref.read(themeModeProvider.notifier).setMode,
            ),
            const SizedBox(height: ManisSpace.s3),
            _MoreToolCard(
              title: 'Log out',
              subtitle: 'End your owner session',
              titleColor: c.action,
              onTap: () async {
                // Read now: this screen is gone once the owner is signed out.
                final messenger = ScaffoldMessenger.of(context);
                final auth = ref.read(authControllerProvider.notifier);
                final ok = await confirmAction(
                  context,
                  eyebrow: 'OWNER ACCOUNT',
                  title: 'Log out of MANIS?',
                  message:
                      'You’ll return to the welcome screen and need to log in '
                      'again to manage your salon.',
                  confirmLabel: 'Log out',
                );
                if (!ok) return;
                try {
                  await auth.signOut();
                } catch (_) {
                  showSnack(
                    messenger,
                    "You're logged out on this device, but the server "
                    "couldn't be reached.",
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _MoreToolCard extends StatelessWidget {
  const _MoreToolCard({
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.titleColor,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Color? titleColor;

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.all(ManisSpace.s3),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          title,
                          style: text.titleSmall?.copyWith(color: titleColor),
                        ),
                        const SizedBox(height: 3),
                        Text(subtitle, style: text.bodySmall),
                      ],
                    ),
                  ),
                  const SizedBox(width: ManisSpace.s2),
                  ExcludeSemantics(
                    child: Text(
                      '›',
                      style: text.headlineSmall?.copyWith(color: c.action),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 3-way segmented pill card (`System` / `Light` / `Dark`) matching Figma
/// `4:275` card chrome and `160:4` segmented switch tokens.
class _AppearanceCard extends StatelessWidget {
  const _AppearanceCard({required this.mode, required this.onChanged});

  final ThemeMode mode;
  final ValueChanged<ThemeMode> onChanged;

  static const _options = <(ThemeMode, String)>[
    (ThemeMode.system, 'System'),
    (ThemeMode.light, 'Light'),
    (ThemeMode.dark, 'Dark'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = ManisColors.of(context);
    final text = Theme.of(context).textTheme;
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 18;

    Widget segmentButton(ThemeMode target, String label) {
      final selected = mode == target;
      return Semantics(
        button: true,
        selected: selected,
        label: '$label theme',
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(9),
            onTap: () => onChanged(target),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              child: Center(
                child: Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(minHeight: 40),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected ? c.action : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: ExcludeSemantics(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label,
                        maxLines: 1,
                        style: text.labelMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: selected ? c.onAction : c.ink,
                        ),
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

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(ManisSpace.s3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Appearance', style: text.titleSmall),
            const SizedBox(height: 3),
            Text('Choose System, Light, or Dark theme', style: text.bodySmall),
            const SizedBox(height: ManisSpace.s3),
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: c.blushSoft,
                borderRadius: BorderRadius.circular(ManisRadius.sm),
              ),
              child: largeText
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < _options.length; i++) ...[
                          if (i > 0) const SizedBox(height: 2),
                          segmentButton(_options[i].$1, _options[i].$2),
                        ],
                      ],
                    )
                  : Row(
                      children: [
                        for (var i = 0; i < _options.length; i++) ...[
                          if (i > 0) const SizedBox(width: 2),
                          Expanded(
                            child: segmentButton(
                              _options[i].$1,
                              _options[i].$2,
                            ),
                          ),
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
