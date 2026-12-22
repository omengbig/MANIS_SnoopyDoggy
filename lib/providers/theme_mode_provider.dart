import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../services/offline.dart';

/// Storage key in [LocalStore] / `SharedPreferences` for the owner's selected
/// appearance (`'system'`, `'light'`, or `'dark'`).
const themeModeStorageKey = 'theme_mode';

/// Controls and persists the app's [ThemeMode] across sessions.
class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() =>
      switch (ref.watch(localStoreProvider).read(themeModeStorageKey)) {
        'light' => ThemeMode.light,
        'system' => ThemeMode.system,
        _ => ThemeMode.dark, // the default until the owner picks one
      };

  void setMode(ThemeMode mode) {
    ref.read(localStoreProvider).write(themeModeStorageKey, mode.name);
    state = mode;
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);
