import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../theme/estates_theme.dart';
import '../../widgets/grimoire_widgets.dart';

/// Email + password sign-in and account creation.
///
/// Google and phone sign-in can be added later; email works on every
/// platform without extra native setup.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, this.onExploreDemo});

  final VoidCallback? onExploreDemo;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _creating = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _email.text.trim();
    final password = _password.text;
    if (email.isEmpty || password.length < 6) {
      setState(() => _error = 'Enter your email and a password of at least 6 characters.');
      return;
    }
    if (_creating && _name.text.trim().isEmpty) {
      setState(() => _error = 'Enter your name — stakeholders see it in the audit log.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final auth = FirebaseAuth.instance;
      if (_creating) {
        final cred = await auth.createUserWithEmailAndPassword(email: email, password: password);
        await cred.user?.updateDisplayName(_name.text.trim());
        await cred.user?.reload();
      } else {
        await auth.signInWithEmailAndPassword(email: email, password: password);
      }
      // AuthGate reacts to the auth state change; nothing else to do here.
    } on FirebaseAuthException catch (e) {
      setState(() => _error = _message(e));
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetPassword() async {
    final email = _email.text.trim();
    if (email.isEmpty) {
      setState(() => _error = 'Type your email first, then tap "Forgot password".');
      return;
    }
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      if (mounted) showResult(context, 'Password reset email sent to $email');
    } on FirebaseAuthException catch (e) {
      setState(() => _error = _message(e));
    }
  }

  String _message(FirebaseAuthException e) => switch (e.code) {
        'invalid-email' => 'That email address is not valid.',
        'user-not-found' || 'wrong-password' || 'invalid-credential' => 'Email or password is wrong.',
        'email-already-in-use' => 'An account already exists for that email — sign in instead.',
        'weak-password' => 'Choose a stronger password.',
        'network-request-failed' => 'No connection. Check the internet and try again.',
        'too-many-requests' => 'Too many attempts. Wait a minute and try again.',
        _ => e.message ?? e.code,
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                T('ESTATES', style: Grimoire.label(size: 12, color: Grimoire.gold)),
                T('Mystic Ledger', style: Grimoire.display(44)),
                const SizedBox(height: 12),
                const Observation('One ledger for the whole building — every birr in, every birr out, seen by all who hold a key.'),
                const SizedBox(height: 28),
                Slip(
                  color: Grimoire.slip,
                  raised: true,
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(tr(_creating ? 'Create an Account' : 'Sign In'), style: Grimoire.display(24)),
                      const SizedBox(height: 16),
                      if (_creating) ...[
                        TextField(
                          controller: _name,
                          textCapitalization: TextCapitalization.words,
                          decoration: InputDecoration(labelText: tr('YOUR NAME')),
                        ),
                        const SizedBox(height: 10),
                      ],
                      TextField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        decoration: InputDecoration(labelText: tr('EMAIL')),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _password,
                        obscureText: true,
                        autofillHints: const [AutofillHints.password],
                        onSubmitted: (_) => _submit(),
                        decoration: InputDecoration(labelText: tr('PASSWORD')),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 10),
                        Text(_error!, style: const TextStyle(color: Grimoire.oxblood, fontWeight: FontWeight.w600)),
                      ],
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _busy ? null : _submit,
                        child: Text(_busy ? 'ONE MOMENT…' : _creating ? 'CREATE ACCOUNT' : 'SIGN IN'),
                      ),
                      const SizedBox(height: 6),
                      Row(children: [
                        TextButton(
                          onPressed: _busy ? null : () => setState(() {
                            _creating = !_creating;
                            _error = null;
                          }),
                          child: Text(tr(_creating ? 'I have an account' : 'Create an account')),
                        ),
                        const Spacer(),
                        if (!_creating) TextButton(onPressed: _busy ? null : _resetPassword, child: const T('Forgot password')),
                      ]),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                const Center(child: LanguageButton(color: Grimoire.gold)),
                if (widget.onExploreDemo != null) ...[
                  const SizedBox(height: 20),
                  TextButton(
                    onPressed: widget.onExploreDemo,
                    child: T('EXPLORE THE SAMPLE BUILDING', style: Grimoire.label(size: 11, color: Grimoire.gold)),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
