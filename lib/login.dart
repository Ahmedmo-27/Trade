import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// A successful registration may still require an email confirmation.
Future<bool> authenticateWithSupabase(
  String email,
  String password,
  bool register,
) async {
  final auth = Supabase.instance.client.auth;
  final result = register
      ? await auth.signUp(email: email, password: password)
      : await auth.signInWithPassword(email: email, password: password);
  return result.session != null;
}

class Login extends StatefulWidget {
  const Login({super.key, this.register = false, this.authenticate});

  final bool register;
  final Future<bool> Function(String email, String password, bool register)?
      authenticate;
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  final form = GlobalKey<FormState>();
  final email = TextEditingController();
  final password = TextEditingController();
  bool busy = false;
  bool get register => widget.register;
  String message = '';

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      final authenticate = widget.authenticate ?? authenticateWithSupabase;
      final signedIn = await authenticate(email.text.trim(), password.text, register);
      if (!mounted) return;
      if (register && !signedIn) {
        Navigator.pop(context, email.text.trim());
      }
    } on AuthException catch (error) {
      message = error.message;
    } catch (_) {
      message = 'Unable to connect. Please try again.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String? validateEmail(String? value) {
    final address = value?.trim() ?? '';
    if (address.isEmpty) return 'Enter your email';
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(address)) {
      return 'Enter a valid email address';
    }
    return null;
  }

  String? validatePassword(String? value) {
    if (value == null || value.isEmpty) return 'Enter your password';
    if (register && value.length < 6) return 'Use at least 6 characters';
    return null;
  }

  Future<void> switchMode() async {
    if (register) {
      Navigator.pop(context);
      return;
    }
    password.clear();
    final address = await Navigator.push<String>(
      context,
      MaterialPageRoute<String>(
        builder: (_) => Login(register: true, authenticate: widget.authenticate),
      ),
    );
    if (!mounted || address == null) return;
    email.text = address;
    setState(() => message = 'Check your email for confirmation, then sign in.');
  }

  @override
  Widget build(BuildContext context) {
    final title = register ? 'Create account' : 'Sign in';
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Image.asset('assets/logo.png', height: 68),
                    Text(
                      register ? 'Join Trade' : 'Trade',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineLarge,
                    ),
                    const SizedBox(height: 24),
                    TextFormField(
                      controller: email,
                      enabled: !busy,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(labelText: 'Email'),
                      validator: validateEmail,
                    ),
                    TextFormField(
                      controller: password,
                      enabled: !busy,
                      autocorrect: false,
                      enableSuggestions: false,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: 'Password'),
                      validator: validatePassword,
                      onFieldSubmitted: (_) => submit(),
                    ),
                    const SizedBox(height: 16),
                    if (message.isNotEmpty) Text(message),
                    FilledButton(
                      onPressed: busy ? null : submit,
                      child: Text(busy ? 'Please wait.' : title),
                    ),
                    TextButton(
                      onPressed: busy ? null : switchMode,
                      child: Text(register ? 'Back to sign in' : 'Create a Trade account'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
