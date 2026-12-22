import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../repositories/repositories.dart';
import 'data_providers.dart';

/// Whether the owner is signed in. The router redirects on changes.
class AuthController extends Notifier<bool> {
  @override
  bool build() => ref.watch(authRepositoryProvider).isSignedIn;

  /// Throws [AuthFailure].
  Future<void> signIn(String email, String password) async {
    await ref.read(authRepositoryProvider).signIn(email, password);
    invalidateAllData(ref);
    state = true;
  }

  /// Returns true when signed in straight away (no email confirmation).
  /// Throws [AuthFailure].
  Future<bool> signUp({
    required String name,
    required String email,
    required String password,
  }) async {
    final ok = await ref
        .read(authRepositoryProvider)
        .signUp(name: name, email: email, password: password);
    if (ok) {
      invalidateAllData(ref);
      state = true;
    }
    return ok;
  }

  /// Throws when the server could not be told. Supabase drops the session on
  /// this device before it asks the server, so the owner is signed out here
  /// either way and must not wait on screens that no longer have a session.
  Future<void> signOut() async {
    final request = ref.read(authRepositoryProvider).signOut();
    invalidateAllData(ref);
    state = false;
    await request;
  }
}

final authControllerProvider = NotifierProvider<AuthController, bool>(
  AuthController.new,
);
