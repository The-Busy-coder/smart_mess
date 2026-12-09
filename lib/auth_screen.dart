import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _email = TextEditingController(), _pass = TextEditingController();
  bool _signup = false, _busy = false, _hide = true;
  String? _error;

  static final _emailRe = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  @override
  void dispose() {
    _email.dispose();
    _pass.dispose();
    super.dispose();
  }

  String _message(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-credential':
      case 'wrong-password':
      case 'user-not-found':
        return 'Incorrect email or password. If you forgot it, tap "Forgot password?".';
      case 'invalid-email':
        return 'Enter a valid email address.';
      case 'email-already-in-use':
        return 'An account already exists for this email. Sign in, or tap "Forgot password?".';
      case 'weak-password':
        return 'Choose a stronger password (at least 6 characters).';
      case 'network-request-failed':
        return 'No internet connection. Please try again.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a few minutes and try again.';
      case 'user-disabled':
        return 'This account has been disabled. Please contact the mess admin.';
      default:
        return e.message ?? 'Something went wrong. Please try again.';
    }
  }

  Future<void> _submit() async {
    if (_email.text.trim().isEmpty || _pass.text.isEmpty) {
      setState(() => _error = 'Enter your email and password.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final auth = FirebaseAuth.instance;
    try {
      if (_signup) {
        final cred = await auth.createUserWithEmailAndPassword(
            email: _email.text.trim(), password: _pass.text);
        await cred.user!.sendEmailVerification();
      } else {
        await auth.signInWithEmailAndPassword(
            email: _email.text.trim(), password: _pass.text);
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Sends Firebase's password-reset email. Works for students and admins alike.
  Future<void> _forgot() async {
    final c = TextEditingController(text: _email.text.trim());
    final email = await showDialog<String>(
        context: context,
        builder: (dc) => AlertDialog(
                title: const Text('Reset your password'),
                content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                          "Enter the email you registered with. We'll send you a link to choose a new password."),
                      const SizedBox(height: 12),
                      TextField(
                          controller: c,
                          autofocus: true,
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(
                              labelText: 'Email',
                              border: OutlineInputBorder())),
                    ]),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dc),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () => Navigator.pop(dc, c.text.trim()),
                      child: const Text('Send link')),
                ]));
    c.dispose();
    if (email == null || !mounted) return;
    if (!_emailRe.hasMatch(email)) {
      setState(() => _error = 'Enter a valid email address.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _email.text = email;
    });
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
    } on FirebaseAuthException catch (e) {
      // "user-not-found" is hidden on purpose, so nobody can test which emails are registered.
      if (e.code != 'user-not-found') {
        if (mounted)
          setState(() {
            _busy = false;
            _error = _message(e);
          });
        return;
      }
    }
    if (!mounted) return;
    setState(() => _busy = false);
    showDialog(
        context: context,
        builder: (dc) => AlertDialog(
                icon: const Icon(Icons.mark_email_read, size: 40),
                title: const Text('Check your email'),
                content: Text(
                    'If an account exists for $email, a password reset link is on its way. It can take a few minutes and may land in your spam folder.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dc),
                      child: const Text('OK'))
                ]));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
            child: Center(
                child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 400),
                      child: Column(children: [
                        const Icon(Icons.restaurant,
                            size: 56, color: Colors.green),
                        Text('Smart Mess',
                            style: Theme.of(context).textTheme.headlineMedium),
                        const SizedBox(height: 8),
                        Text(
                            'Students: use your college email.\nCatering company staff: use your company email; admin access must be approved by the college authority.',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall),
                        const SizedBox(height: 16),
                        TextField(
                            controller: _email,
                            keyboardType: TextInputType.emailAddress,
                            decoration:
                                const InputDecoration(labelText: 'Email')),
                        TextField(
                            controller: _pass,
                            obscureText: _hide,
                            onSubmitted: (_) {
                              if (!_busy) _submit();
                            },
                            decoration: InputDecoration(
                                labelText: 'Password',
                                suffixIcon: IconButton(
                                    tooltip: _hide
                                        ? 'Show password'
                                        : 'Hide password',
                                    icon: Icon(_hide
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined),
                                    onPressed: () =>
                                        setState(() => _hide = !_hide)))),
                        if (!_signup)
                          Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                  onPressed: _busy ? null : _forgot,
                                  child: const Text('Forgot password?'))),
                        if (_error != null)
                          Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(_error!,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .error))),
                        const SizedBox(height: 12),
                        SizedBox(
                            width: double.infinity,
                            child: FilledButton(
                                onPressed: _busy ? null : _submit,
                                child: Text(_busy
                                    ? 'Please wait…'
                                    : (_signup ? 'Sign up' : 'Sign in')))),
                        TextButton(
                            onPressed: () => setState(() {
                                  _signup = !_signup;
                                  _error = null;
                                }),
                            child: Text(_signup
                                ? 'Have an account? Sign in'
                                : 'New here? Sign up')),
                      ]),
                    )))),
      );
}
