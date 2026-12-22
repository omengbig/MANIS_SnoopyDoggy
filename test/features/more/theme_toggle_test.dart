import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_application_1/core/theme/manis_theme.dart';
import 'package:flutter_application_1/providers/theme_mode_provider.dart';
import 'package:flutter_application_1/services/offline.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers.dart';

void main() {
  a11yFixTests();

  for (final (saved, mode) in [
    (null, ThemeMode.dark),
    ('system', ThemeMode.system),
    ('light', ThemeMode.light),
    ('dark', ThemeMode.dark),
  ]) {
    test('saved appearance $saved starts in ${mode.name}', () {
      final store = LocalStore();
      if (saved != null) store.write(themeModeStorageKey, saved);
      final container = ProviderContainer(
        overrides: [localStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      expect(container.read(themeModeProvider), mode);
    });
  }

  testWidgets(
    'Appearance card sits between Help and Log out and switches app brightness live',
    (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

      await pumpApp(tester);
      await goTab(tester, 'More');

      expect(find.text('Appearance'), findsOneWidget);
      expect(find.text('Choose System, Light, or Dark theme'), findsOneWidget);
      expect(find.text('System'), findsOneWidget);
      expect(find.text('Light'), findsOneWidget);
      expect(find.text('Dark'), findsOneWidget);

      final helpY = tester.getTopLeft(cardOf('Help')).dy;
      final appearanceY = tester.getTopLeft(cardOf('Appearance')).dy;
      final logoutY = tester.getTopLeft(cardOf('Log out')).dy;
      expect(helpY, lessThan(appearanceY));
      expect(appearanceY, lessThan(logoutY));

      Brightness currentBrightness() =>
          Theme.of(tester.element(find.text('Appearance'))).brightness;
      Color currentSurface() =>
          ManisColors.of(tester.element(find.text('Appearance'))).surface;

      // Dark is the default, even on a Light OS platform.
      expect(currentBrightness(), Brightness.dark);

      // System follows the Light OS platform.
      await tester.tap(find.text('System'));
      await tester.pumpAndSettle();
      expect(currentBrightness(), Brightness.light);

      // Force Dark mode on a Light OS platform.
      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();
      expect(currentBrightness(), Brightness.dark);
      expect(currentSurface(), ManisColors.dark.surface);

      // Force Light mode on a Dark OS platform.
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();
      expect(currentBrightness(), Brightness.light);
      expect(currentSurface(), ManisColors.light.surface);

      // Return to System mode (follows Dark OS platform).
      await tester.tap(find.text('System'));
      await tester.pumpAndSettle();
      expect(currentBrightness(), Brightness.dark);
    },
  );

  testWidgets(
    'Cupertino Log out dialog inherits selected Dark brightness on a Light OS platform',
    (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

      await pumpApp(tester);
      await goTab(tester, 'More');

      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Log out'));
      await tester.pumpAndSettle();

      final dialogElement = tester.element(find.byType(CupertinoAlertDialog));
      expect(CupertinoTheme.of(dialogElement).brightness, Brightness.dark);

      await tapAlert(tester, 'Cancel');
    },
  );

  testWidgets(
    'Selected Light theme persists across Log out and across app restarts sharing LocalStore',
    (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

      final store = LocalStore();
      await pumpApp(
        tester,
        overrides: [localStoreProvider.overrideWithValue(store)],
      );
      await goTab(tester, 'More');

      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Log out'));
      await tester.pumpAndSettle();
      await tapAlert(tester, 'Log out');

      expect(find.text('Welcome'), findsOneWidget);
      expect(
        Theme.of(tester.element(find.text('Welcome'))).brightness,
        Brightness.light,
      );

      // Simulate app restart with a fresh ProviderScope sharing LocalStore.
      await pumpApp(
        tester,
        overrides: [localStoreProvider.overrideWithValue(store)],
      );
      expect(
        Theme.of(tester.element(find.byType(Scaffold).first)).brightness,
        Brightness.light,
      );
    },
  );

  testWidgets(
    'MoreScreen meets WCAG 2.2 AA text contrast in both Light and Dark modes',
    (tester) async {
      final semantics = tester.ensureSemantics();
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

      await pumpApp(tester, size: const Size(390, 844));
      await goTab(tester, 'More');

      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();
      await expectLater(
        tester,
        meetsGuideline(textContrastGuideline),
        reason: 'MoreScreen contrast in Light mode',
      );

      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();
      await expectLater(
        tester,
        meetsGuideline(textContrastGuideline),
        reason: 'MoreScreen contrast in Dark mode',
      );

      semantics.dispose();
    },
  );

  testWidgets(
    'Appearance card fits at 360 dp width and 2x text scale without overflow or wrapping',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpApp(tester, size: const Size(360, 740), textScale: 2);
      await goTab(tester, 'More');

      final moreScroll = find.byType(Scrollable).first;
      final darkText = find.text('Dark');
      await tester.scrollUntilVisible(darkText, 200, scrollable: moreScroll);
      await tester.ensureVisible(darkText);
      await tester.pumpAndSettle();

      for (final label in ['System', 'Light', 'Dark']) {
        final textSize = tester.getSize(find.text(label));
        final buttonSize = tester.getSize(
          find.bySemanticsLabel('$label theme'),
        );
        expect(textSize.height, lessThanOrEqualTo(40), reason: label);
        expect(buttonSize.height, greaterThanOrEqualTo(48), reason: label);
        expect(buttonSize.width, greaterThanOrEqualTo(48), reason: label);
        expect(
          buttonSize.width,
          greaterThanOrEqualTo(textSize.width),
          reason: label,
        );
      }

      semantics.dispose();
    },
  );
}

void a11yFixTests() {
  testWidgets(
    'Appearance pills expose SemanticsAction.tap and tap guidelines',
    (tester) async {
      final semantics = tester.ensureSemantics();
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await pumpApp(tester, size: const Size(390, 844));
      await goTab(tester, 'More');

      tester.semantics.tap(find.semantics.byLabel('Dark theme'));
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.text('Appearance'))).brightness,
        Brightness.dark,
      );
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    },
  );

  for (final mode in ['Light', 'Dark']) {
    testWidgets('Pill label contrast >= 4.5 in $mode', (tester) async {
      await pumpApp(tester, size: const Size(390, 844));
      await goTab(tester, 'More');
      await tester.tap(find.text(mode));
      await tester.pumpAndSettle();
      final ctx = tester.element(find.text('Appearance'));
      final c = ManisColors.of(ctx);
      double ratio(Color a, Color b) {
        final x = a.computeLuminance(), y = b.computeLuminance();
        return (x > y ? x + 0.05 : y + 0.05) / (x > y ? y + 0.05 : x + 0.05);
      }

      for (final label in ['System', 'Light', 'Dark']) {
        final fg = tester.widget<Text>(find.text(label)).style!.color!;
        final selected = label == mode;
        final bg = selected ? c.action : c.blushSoft;
        expect(ratio(fg, bg), greaterThanOrEqualTo(4.5), reason: label);
      }
    });
  }
}
