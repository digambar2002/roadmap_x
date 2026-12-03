import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/layout/adaptive_page.dart';
import '../../../core/layout/breakpoints.dart';
import '../../../core/sync/account_service.dart';
import '../../../shared/widgets/grouped_list.dart';
import '../../premium/providers/premium_provider.dart';

enum AuthMode { signIn, signUp }

/// The one place to sign in or create an account.
///
/// It used to live inside the Premium page, below a list of paid perks, which
/// made signing in look like buying something. An account is free; Premium is
/// a separate step on its own screen.
class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key, this.initialMode = AuthMode.signIn});

  final AuthMode initialMode;

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  late AuthMode _mode = widget.initialMode;
  bool _obscure = true;

  /// Set after a sign-up that needs email confirmation, or a reset request.
  String? _sentTo;
  bool _sentReset = false;

  @override
  void initState() {
    super.initState();
    // A stale error from a previous attempt should not greet the user.
    WidgetsBinding.instance
        .addPostFrameCallback((_) => AccountService.instance.clearError());
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _setMode(AuthMode mode) {
    AccountService.instance.clearError();
    setState(() => _mode = mode);
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    final email = _email.text.trim();
    final password = _password.text;

    if (_mode == AuthMode.signUp) {
      final needsConfirmation =
          await AccountService.instance.signUp(email, password);
      if (needsConfirmation && mounted) {
        setState(() {
          _sentTo = email;
          _sentReset = false;
        });
      }
    } else {
      await AccountService.instance.signIn(email, password);
    }
  }

  Future<void> _forgotPassword() async {
    final email = _email.text.trim();
    if (!_looksLikeEmail(email)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter your email above, then tap "Forgot password".'),
        ),
      );
      return;
    }
    final sent = await AccountService.instance.sendPasswordReset(email);
    if (sent && mounted) {
      setState(() {
        _sentTo = email;
        _sentReset = true;
      });
    }
  }

  static bool _looksLikeEmail(String v) =>
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v.trim());

  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/me');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final account =
        ref.watch(accountProvider).valueOrNull ?? AccountService.instance.state;

    // Google sign-in and email confirmation both finish outside the app; when
    // the session lands, this screen's job is done.
    ref.listen(accountProvider, (previous, next) {
      final now = next.valueOrNull?.isSignedIn ?? false;
      final before = previous?.valueOrNull?.isSignedIn ?? false;
      if (now && !before && mounted) _leave();
    });

    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(
        backgroundColor: cs.surface,
        elevation: 0,
        title: const Text('Account'),
      ),
      body: AdaptivePage(
        child: SafeArea(
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              context.pageGutter,
              8,
              context.pageGutter,
              40,
            ),
            children: [
              if (!account.isConfigured)
                const _Unavailable()
              else if (account.isSignedIn)
                _AlreadySignedIn(email: account.email, onDone: _leave)
              else if (_sentTo != null)
                _CheckInbox(
                  email: _sentTo!,
                  isReset: _sentReset,
                  onBack: () => setState(() {
                    _sentTo = null;
                    _mode = AuthMode.signIn;
                  }),
                )
              else ...[
                Text(
                  _mode == AuthMode.signIn
                      ? 'Welcome back'
                      : 'Create your account',
                  style:
                      tt.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  'An account keeps your goals and habits backed up and in '
                  'sync across devices. The app works fully offline without '
                  'one.',
                  style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 24),
                OutlinedButton.icon(
                  onPressed: account.isBusy
                      ? null
                      : AccountService.instance.signInWithGoogle,
                  icon: const Icon(Icons.g_mobiledata_rounded, size: 28),
                  label: const Text('Continue with Google'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(child: Divider(color: cs.outline)),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        'or with email',
                        style:
                            tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ),
                    Expanded(child: Divider(color: cs.outline)),
                  ],
                ),
                const SizedBox(height: 20),
                SegmentedButton<AuthMode>(
                  segments: const [
                    ButtonSegment(
                      value: AuthMode.signIn,
                      label: Text('Sign in'),
                    ),
                    ButtonSegment(
                      value: AuthMode.signUp,
                      label: Text('Create account'),
                    ),
                  ],
                  selected: {_mode},
                  showSelectedIcon: false,
                  onSelectionChanged: account.isBusy
                      ? null
                      : (selection) => _setMode(selection.first),
                ),
                const SizedBox(height: 20),
                Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        autocorrect: false,
                        autofillHints: const [AutofillHints.email],
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Email',
                          prefixIcon: Icon(Icons.mail_outline_rounded),
                        ),
                        validator: (v) => _looksLikeEmail(v ?? '')
                            ? null
                            : 'Enter a valid email',
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _password,
                        obscureText: _obscure,
                        autofillHints: [
                          _mode == AuthMode.signIn
                              ? AutofillHints.password
                              : AutofillHints.newPassword,
                        ],
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => _submit(),
                        decoration: InputDecoration(
                          labelText: 'Password',
                          helperText: _mode == AuthMode.signUp
                              ? 'At least 6 characters'
                              : null,
                          prefixIcon: const Icon(Icons.lock_outline_rounded),
                          suffixIcon: IconButton(
                            tooltip: _obscure ? 'Show' : 'Hide',
                            icon: Icon(
                              _obscure
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            onPressed: () =>
                                setState(() => _obscure = !_obscure),
                          ),
                        ),
                        validator: (v) => (v ?? '').length < 6
                            ? 'At least 6 characters'
                            : null,
                      ),
                    ],
                  ),
                ),
                if (_mode == AuthMode.signIn)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: account.isBusy ? null : _forgotPassword,
                      child: const Text('Forgot password?'),
                    ),
                  )
                else
                  const SizedBox(height: 12),
                if (account.error != null) ...[
                  _ErrorBanner(message: account.error!),
                  const SizedBox(height: 12),
                ],
                FilledButton(
                  onPressed: account.isBusy ? null : _submit,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                  child: account.isBusy
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          _mode == AuthMode.signIn
                              ? 'Sign in'
                              : 'Create account',
                        ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Creating an account is free. Cloud sync is part of '
                  'Premium, which you can turn on afterwards.',
                  textAlign: TextAlign.center,
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SurfaceCard(
      tone: cs.error,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, color: cs.error, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(message, style: TextStyle(color: cs.error)),
          ),
        ],
      ),
    );
  }
}

class _CheckInbox extends StatelessWidget {
  const _CheckInbox({
    required this.email,
    required this.isReset,
    required this.onBack,
  });

  final String email;
  final bool isReset;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        Center(
          child: Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              color: cs.primary.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.mark_email_unread_outlined,
                size: 40, color: cs.primary),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'Check your inbox',
          textAlign: TextAlign.center,
          style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(
          isReset
              ? 'We sent a password reset link to $email. Open it on this '
                  'device to choose a new password.'
              : 'We sent a confirmation link to $email. Open it on this '
                  'device and you\'ll be signed in automatically.',
          textAlign: TextAlign.center,
          style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 28),
        OutlinedButton(
          onPressed: onBack,
          child: const Text('Back to sign in'),
        ),
      ],
    );
  }
}

class _AlreadySignedIn extends StatelessWidget {
  const _AlreadySignedIn({required this.email, required this.onDone});
  final String? email;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        Text(
          'You\'re signed in',
          style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(email ?? '', style: tt.bodyMedium),
        const SizedBox(height: 24),
        FilledButton(onPressed: onDone, child: const Text('Done')),
      ],
    );
  }
}

class _Unavailable extends StatelessWidget {
  const _Unavailable();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.cloud_off_rounded, color: cs.onSurfaceVariant),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'This build has no sync backend configured, so accounts are '
              'unavailable. Everything local keeps working.',
              style: TextStyle(color: cs.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}
