import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _email = TextEditingController(), _pass = TextEditingController();
  bool _signup = false, _busy = false, _obscure = true;
  String? _error;

  Future<void> _submit() async {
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
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
            child: Center(
                child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 350),
                      child: Column(children: [
                        const Icon(Icons.restaurant,
                            size: 70, color: Colors.green),
                        Text('Smart Mess',
                            style: Theme.of(context).textTheme.headlineMedium),
                        const SizedBox(height: 18),
                        Text(
                            'Students: use your college email.\nCatering company staff: use your company email; admin access must be approved by the college authority.',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall),
                        const SizedBox(height: 16),
                        TextField(
                            controller: _email,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(
                                labelText: 'Email',
                                suffixIcon: Icon(Icons.email))),
                        SizedBox(height: 15),
                        TextField(
                            controller: _pass,
                            obscureText: _obscure,
                            decoration: InputDecoration(
                              labelText: 'Password',
                              suffixIcon: IconButton(
                                onPressed: () {
                                  setState(() {
                                    _obscure = !_obscure;
                                  });
                                },
                                icon: Icon(
                                  _obscure
                                      ? Icons.visibility
                                      : Icons.visibility_off,
                                ),
                              ),
                            )),
                        if (_error != null)
                          Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Text(_error!,
                                  style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .error))),
                        const SizedBox(height: 16),
                        FilledButton(
                            onPressed: _busy ? null : _submit,
                            child: Text(_busy
                                ? 'Please wait…'
                                : (_signup ? 'Sign up' : 'Sign in'))),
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
