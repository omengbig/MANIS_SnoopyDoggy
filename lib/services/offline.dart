import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Small on-device key/value store: memory always, plus SharedPreferences
/// when main() supplies one, so cached lists and queued edits survive a
/// restart (NFR-SUS-03, NFR-04).
class LocalStore {
  LocalStore([this._prefs]);
  final SharedPreferences? _prefs;
  final _memory = <String, String>{};

  String? read(String key) => _memory[key] ?? _prefs?.getString(key);

  void write(String key, String value) {
    _memory[key] = value;
    _prefs?.setString(key, value); // persists in the background
  }
}

final localStoreProvider = Provider<LocalStore>((ref) => LocalStore());

/// A load that takes longer than this counts as failed (D08).
const loadLimit = Duration(seconds: 20);

/// Values that came from the device because the last fetch failed (D10).
final _savedCopies = Expando<bool>();

/// Whether [value] is a saved copy, so it may be out of date.
bool isSavedCopy(Object? value) => switch (value) {
  // An Expando can't hold these.
  null || String() || num() || bool() || Record() => false,
  _ => _savedCopies[value] ?? false,
};

/// [value] was made from [source]: it is a saved copy if [source] is one.
T keepSavedMark<T extends Object>(Object source, T value) {
  if (isSavedCopy(source)) _savedCopies[value] = true;
  return value;
}

/// Read-through cache: stores each good response under [key] and serves the
/// last one when [fetch] fails or takes longer than [loadLimit], so lists
/// already opened stay readable offline; see [isSavedCopy]. With nothing saved
/// yet the original error is thrown. A value that [isComplete] rejects is
/// shown but not stored, keeping the last good copy.
Future<T> cachedRead<T extends Object>(
  Ref ref,
  String key,
  Future<T> fetch,
  Object? Function(T value) encode,
  T Function(dynamic json) decode, {
  bool Function(T value)? isComplete,
}) async {
  final store = ref.read(localStoreProvider);
  try {
    final value = await fetch.timeout(loadLimit);
    if (isComplete?.call(value) ?? true) {
      store.write(key, jsonEncode(encode(value)));
    }
    return value;
  } catch (e, st) {
    final saved = store.read(key);
    if (saved == null) rethrow;
    try {
      final copy = decode(jsonDecode(saved));
      _savedCopies[copy] = true;
      return copy;
    } catch (_) {
      // Unreadable cache (older format): report the real failure.
      Error.throwWithStackTrace(e, st);
    }
  }
}

/// Encoders for lists of models with `toJson`.
List<Object?> encodeAll<T>(List<T> items, Object? Function(T) toJson) => [
  for (final i in items) toJson(i),
];
List<T> decodeAll<T>(dynamic json, T Function(Map<String, dynamic>) fromJson) =>
    [for (final j in json as List) fromJson(j as Map<String, dynamic>)];

/// Whether the device has a network. Tests override it with a stub stream.
// shortcut: a network is not proof the API is reachable; failed calls still
// fall back to the cache, so that is enough for the banner and the queue.
final connectivityProvider = Provider<Stream<bool>>((ref) => _platformOnline());

Stream<bool> _platformOnline() async* {
  bool up(List<ConnectivityResult> r) =>
      r.any((x) => x != ConnectivityResult.none);
  final c = Connectivity();
  final List<ConnectivityResult> now;
  try {
    now = await c.checkConnectivity();
  } catch (_) {
    return; // no plugin on this platform (tests, desktop): stay online
  }
  yield up(now);
  yield* c.onConnectivityChanged.map(up);
}
