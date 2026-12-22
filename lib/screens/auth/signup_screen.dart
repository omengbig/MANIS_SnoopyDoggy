import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/manis_theme.dart';
import '../../providers/auth_controller.dart';
import '../../providers/data_providers.dart';
import '../../repositories/repositories.dart';
import '../../widgets/confirm_dialog.dart';
import 'auth_widgets.dart';
import 'login_screen.dart' show showNoConnectionAlert, validateEmail;

/// UI-01 Create account. Backed by Supabase Auth `signUp`; the owner's name is
/// stored in the user metadata.
class SignUpScreen extends ConsumerStatefulWidget {
  const SignUpScreen({super.key});

  @override
  ConsumerState<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends ConsumerState<SignUpScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  var _obscure = true;
  var _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final signedIn = await ref
          .read(authControllerProvider.notifier)
          .signUp(
            name: _name.text.trim(),
            email: _email.text.trim(),
            password: _password.text,
          );
      if (!signedIn && mounted) {
        // Email confirmation is on: the account exists but has no session yet.
        await confirmAction(
          context,
          eyebrow: 'OWNER ACCOUNT',
          title: 'Check your email',
          message: 'We sent a confirmation link. Open it, then log in.',
          confirmLabel: 'OK',
          cancelLabel: null,
        );
        if (mounted) context.pop();
      }
      // When signed in the router redirects to Schedule.
    } on AuthFailure catch (e) {
      if (!mounted) return;
      switch (e.kind) {
        case AuthFailureKind.emailTaken:
          setState(() => _error = 'An account with this email already exists.');
        case AuthFailureKind.weakPassword:
          setState(() => _error = 'Choose a stronger password.');
        case AuthFailureKind.invalidCredentials:
          setState(() => _error = "Couldn't create the account. Try again.");
        case AuthFailureKind.connection:
          await showNoConnectionAlert(context);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final toggle = IconButton(
      tooltip: _obscure ? 'Show password' : 'Hide password',
      icon: Icon(_obscure ? CupertinoIcons.eye : CupertinoIcons.eye_slash),
      onPressed: () => setState(() => _obscure = !_obscure),
    );
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 18),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: Form(
                  key: _form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const AuthBrandPanel(),
                      if (ref.watch(usingMockDataProvider)) ...[
                        const SizedBox(height: ManisSpace.s3),
                        Material(
                          color: ManisColors.of(context).warningSoft,
                          borderRadius: BorderRadius.circular(8),
                          child: const Padding(
                            padding: EdgeInsets.all(ManisSpace.s3),
                            child: Text(
                              'Demo data: not connected to Supabase, so '
                              "changes won't be saved. Run with "
                              '--dart-define-from-file=env.json.',
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      AuthCard(
                        children: [
                          Text(
                            'Create Account',
                            style: text.displayMedium?.copyWith(
                              fontSize: 24,
                              height: 31 / 24,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Create a new account to get started',
                            style: text.bodySmall?.copyWith(fontSize: 13),
                          ),
                          const SizedBox(height: 13),
                          LabeledField(
                            label: 'Name',
                            hint: 'Enter your name',
                            controller: _name,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [AutofillHints.name],
                            validator: (v) => (v ?? '').trim().isEmpty
                                ? 'Enter your name.'
                                : null,
                          ),
                          const SizedBox(height: 13),
                          LabeledField(
                            label: 'Email',
                            hint: 'Enter your email',
                            controller: _email,
                            keyboardType: TextInputType.emailAddress,
                            autofillHints: const [AutofillHints.email],
                            textInputAction: TextInputAction.next,
                            validator: validateEmail,
                          ),
                          const SizedBox(height: 13),
                          LabeledField(
                            label: 'Password',
                            hint: 'Enter your password',
                            controller: _password,
                            obscure: _obscure,
                            suffix: toggle,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [AutofillHints.newPassword],
                            validator: (v) => (v ?? '').length < 6
                                ? 'Use at least 6 characters.'
                                : null,
                          ),
                          const SizedBox(height: 13),
                          LabeledField(
                            label: 'Confirm Password',
                            hint: 'Confirm your password',
                            controller: _confirm,
                            obscure: _obscure,
                            autofillHints: const [AutofillHints.newPassword],
                            validator: (v) => v != _password.text
                                ? 'Passwords do not match.'
                                : null,
                            onSubmitted: (_) => _busy ? null : _submit(),
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 12),
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                _error!,
                                style: text.bodyMedium?.copyWith(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 13),
                          FilledButton(
                            onPressed: _busy ? null : _submit,
                            child: _busy
                                ? Semantics(
                                    label: 'Creating account',
                                    child: const CupertinoActivityIndicator(),
                                  )
                                : const Text('Create account'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                    ],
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
