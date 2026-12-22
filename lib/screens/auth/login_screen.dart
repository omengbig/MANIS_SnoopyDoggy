import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../repositories/repositories.dart';
import '../../providers/data_providers.dart';
import '../../core/theme/manis_theme.dart';
import '../../providers/auth_controller.dart';
import '../../widgets/confirm_dialog.dart';
import 'auth_widgets.dart';

final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

/// Shows the "No connection" alert used by every auth form.
Future<void> showNoConnectionAlert(BuildContext context) => confirmAction(
  context,
  eyebrow: 'OWNER ACCOUNT',
  title: 'No connection',
  message: "Couldn't reach the server. Check your internet connection and try again.",
  confirmLabel: 'OK',
  cancelLabel: null,
);

String? validateEmail(String? v) {
  final s = v?.trim() ?? '';
  if (s.isEmpty) return 'Enter your email.';
  if (!_emailPattern.hasMatch(s)) return 'Enter a valid email address.';
  return null;
}

/// UI-01 Login (FR-02), restyled to the Figma hi-fi wireframes.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  var _obscure = true;
  var _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      // On success the router redirects to Schedule.
      await ref
          .read(authControllerProvider.notifier)
          .signIn(_email.text.trim(), _password.text);
    } on AuthFailure catch (e) {
      if (!mounted) return;
      if (e.kind == AuthFailureKind.invalidCredentials) {
        setState(() => _error = 'Incorrect email or password.');
      } else {
        await showNoConnectionAlert(context);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            // Figma: padding: 0px (inner horizontal padding keeps cards breathable)
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: ConstrainedBox(
              // Figma: width: 390px; min-height: 844px;
              constraints: const BoxConstraints(maxWidth: 390, minHeight: 844),
              child: AutofillGroup(
                child: Form(
                  key: _form,
                  child: Column(
                    // Figma: display: flex; flex-direction: column; align-items: flex-start;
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
                            'Login',
                            style: text.displayMedium?.copyWith(
                              fontSize: 24,
                              height: 31 / 24,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Sign in to manage your salon.',
                            style: text.bodySmall?.copyWith(fontSize: 13),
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
                            autofillHints: const [AutofillHints.password],
                            suffix: IconButton(
                              tooltip: _obscure
                                  ? 'Show password'
                                  : 'Hide password',
                              icon: Icon(
                                _obscure
                                    ? CupertinoIcons.eye
                                    : CupertinoIcons.eye_slash,
                              ),
                              onPressed: () =>
                                  setState(() => _obscure = !_obscure),
                            ),
                            validator: (v) => (v ?? '').isEmpty
                                ? 'Enter your password.'
                                : null,
                            onSubmitted: (_) => _busy ? null : _submit(),
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: ManisSpace.s3),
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
                                    label: 'Signing in',
                                    child: const CupertinoActivityIndicator(),
                                  )
                                : const Text('Log in'),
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
