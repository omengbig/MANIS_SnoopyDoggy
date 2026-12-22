import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_application_1/core/theme/manis_theme.dart';
import 'package:flutter_application_1/providers/theme_mode_provider.dart';
import 'package:flutter_application_1/services/offline.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

double contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (max(la, lb) + 0.05) / (min(la, lb) + 0.05);
}

void main() {
  switchAdaptationTests();
  for (final (name, c) in [
    ('light', ManisColors.light),
    ('dark', ManisColors.dark),
  ]) {
    test('$name: text pairs meet WCAG AA 4.5:1', () {
      final pairs = {
        'ink/surface': (c.ink, c.surface),
        'ink/surfaceRaised': (c.ink, c.surfaceRaised),
        'ink/blushSoft': (c.ink, c.blushSoft),
        'inkMuted/surface': (c.inkMuted, c.surface),
        'inkMuted/surfaceRaised': (c.inkMuted, c.surfaceRaised),
        'inkOnBlush/blush': (c.inkOnBlush, c.blush),
        'onAction/action': (c.onAction, c.action),
        'success/successSoft': (c.success, c.successSoft),
        'warning/warningSoft': (c.warning, c.warningSoft),
        'danger/dangerSoft': (c.danger, c.dangerSoft),
      };
      pairs.forEach(
        (k, p) =>
            expect(contrast(p.$1, p.$2), greaterThanOrEqualTo(4.5), reason: k),
      );
      expect(
        contrast(c.lineStrong, c.surface),
        greaterThanOrEqualTo(3),
        reason: 'lineStrong/surface',
      );
    });
  }

  test('light palette matches the Figma hi-fi wireframes', () {
    const c = ManisColors.light;
    expect(c.surface, const Color(0xFFFFF9FA));
    expect(c.ink, const Color(0xFF2B2228));
    expect(c.action, const Color(0xFF71384F));
    expect(c.line, const Color(0xFFE9DCE3));
    expect(c.blushSoft, const Color(0xFFF5EAF0));
  });

  test('theme builds for both brightnesses', () {
    expect(
      manisTheme(Brightness.light).colorScheme.primary,
      ManisColors.light.action,
    );
    expect(
      manisTheme(Brightness.dark).colorScheme.primary,
      ManisColors.dark.action,
    );
  });

  testWidgets('brand fonts are bundled for every weight the theme uses', (
    tester,
  ) async {
    final manifest = await rootBundle.loadString('FontManifest.json');
    for (final asset in [
      'assets/fonts/Inter-Regular.otf',
      'assets/fonts/Inter-Medium.otf',
      'assets/fonts/Inter-SemiBold.otf',
      'assets/fonts/Inter-Bold.otf',
    ]) {
      expect(manifest, contains(asset));
      expect((await rootBundle.load(asset)).lengthInBytes, greaterThan(0));
    }
  });

  test('input and label roles stay on the token scale', () {
    final t = manisTheme(Brightness.light).textTheme;
    expect(t.bodyLarge?.fontFamily, 'Inter');
    expect(t.displayMedium?.fontFamily, 'Inter');
    expect(t.bodyLarge?.letterSpacing, 0);
    expect(t.labelMedium?.fontSize, 12);
    expect(t.labelMedium?.letterSpacing, 0);
  });

  test('manisTheme syncs cupertinoOverrideTheme and switchTheme for both brightnesses', () {
    for (final (b, c) in [
      (Brightness.light, ManisColors.light),
      (Brightness.dark, ManisColors.dark),
    ]) {
      final theme = manisTheme(b);
      expect(theme.cupertinoOverrideTheme?.brightness, b);
      expect(theme.cupertinoOverrideTheme?.primaryColor, c.action);
      expect(
        theme.switchTheme.trackColor?.resolve({WidgetState.selected}),
        c.action,
      );
      expect(
        theme.switchTheme.thumbColor?.resolve({WidgetState.selected}),
        c.onAction,
      );
      expect(theme.switchTheme.trackColor?.resolve({}), c.line);
      expect(theme.switchTheme.trackOutlineColor?.resolve({}), c.lineStrong);
    }
  });

  test('themeModeProvider defaults to dark, persists via LocalStore, and falls back safely on corrupt values', () {
    final store = LocalStore();
    final c1 = ProviderContainer(
      overrides: [localStoreProvider.overrideWithValue(store)],
    );
    addTearDown(c1.dispose);

    expect(c1.read(themeModeProvider), ThemeMode.dark);

    c1.read(themeModeProvider.notifier).setMode(ThemeMode.light);
    expect(c1.read(themeModeProvider), ThemeMode.light);
    expect(store.read(themeModeStorageKey), 'light');

    // Fresh container sharing the same LocalStore restores ThemeMode.light.
    final c2 = ProviderContainer(
      overrides: [localStoreProvider.overrideWithValue(store)],
    );
    addTearDown(c2.dispose);
    expect(c2.read(themeModeProvider), ThemeMode.light);

    // Corrupt stored value falls back cleanly to ThemeMode.dark.
    store.write(themeModeStorageKey, 'unexpected-value');
    final c3 = ProviderContainer(
      overrides: [localStoreProvider.overrideWithValue(store)],
    );
    addTearDown(c3.dispose);
    expect(c3.read(themeModeProvider), ThemeMode.dark);
  });

  testWidgets(
    'ManisApp binds MaterialApp.router themeMode to themeModeProvider',
    (tester) async {
      final store = LocalStore()..write(themeModeStorageKey, 'dark');
      await pumpApp(
        tester,
        overrides: [localStoreProvider.overrideWithValue(store)],
      );

      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.themeMode, ThemeMode.dark);
      final scaffoldCtx = tester.element(find.byType(Scaffold).first);
      expect(Theme.of(scaffoldCtx).brightness, Brightness.dark);
    },
  );
}

void switchAdaptationTests() {
  for (final b in [Brightness.light, Brightness.dark]) {
    testWidgets('$b: adaptive switch uses brand switchTheme on iOS', (
      tester,
    ) async {
      final c = b == Brightness.dark ? ManisColors.dark : ManisColors.light;
      final theme = manisTheme(b);
      final adapted = theme.getAdaptation<SwitchThemeData>()?.adapt(
        theme,
        theme.switchTheme,
      );
      expect(adapted?.trackColor?.resolve({WidgetState.selected}), c.action);
      final thumb = adapted!.thumbColor!.resolve({});
      final track = adapted.trackColor!.resolve({});
      expect(
        // Light relies on the lineStrong track outline; Dark on the thumb.
        b == Brightness.dark
            ? contrast(thumb!, track!)
            : contrast(thumb!, c.lineStrong),
        greaterThanOrEqualTo(3.0),
        reason: 'unselected switch boundary (WCAG 1.4.11)',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: SwitchListTile.adaptive(
              title: const Text('Active'),
              value: true,
              onChanged: (_) {},
            ),
          ),
        ),
      );
      expect(find.byType(Switch), findsOneWidget);
    });
  }
}
