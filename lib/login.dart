import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show LengthLimitingTextInputFormatter;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'brand_widgets.dart';
import 'proposals/proposal.dart';
import 'proposals/proposal_widgets.dart';
import 'proposals/supabase_proposal_repository.dart';
import 'proposals/trader_contacts.dart';

/// What a new account must give, so traders can arrange a swap on WhatsApp.
typedef NewTrader = ({String firstName, String lastName, String mobile});

/// Registers if [trader] is given, otherwise signs in. A successful
/// registration may still require an email confirmation.
Future<bool> authenticateWithSupabase(
  String email,
  String password,
  NewTrader? trader,
) async {
  final client = Supabase.instance.client;
  if (trader == null) {
    final result = await client.auth
        .signInWithPassword(email: email, password: password);
    return result.session != null;
  }
  final result = await client.auth.signUp(email: email, password: password, data: {
    'first_name': trader.firstName,
    'last_name': trader.lastName,
    'contact_mobile': trader.mobile,
  });
  if (result.session == null) return false;
  try {
    await SupabaseProposalRepository(client).saveContact(TraderContact(
        name: '${trader.firstName} ${trader.lastName}', phone: trader.mobile));
  } catch (_) {
    // The account exists, so this is not a failed sign up. The app asks for
    // the contact again before the first trade.
  }
  return true;
}

/// Changes the email or password after checking the current password, so a
/// borrowed phone cannot take over the account. Returns false while a new email
/// still needs confirming.
Future<bool> changeLogin(
  String currentPassword, {
  String? email,
  String? password,
}) async {
  final auth = Supabase.instance.client.auth;
  // An email confirmed in the browser is not in the saved session yet.
  final user = (await auth.getUser()).user!;
  try {
    await auth.signInWithPassword(
        email: user.email, password: currentPassword);
  } on AuthException catch (exception) {
    if (exception.code != 'invalid_credentials') rethrow;
    throw const AuthException('Your current password is wrong');
  }
  final result = await auth.updateUser(UserAttributes(
    email: email,
    password: password,
    // Some Supabase projects require this for a new password.
    currentPassword: password == null ? null : currentPassword,
  ));
  return email == null ||
      result.user?.email?.toLowerCase() == email.toLowerCase();
}

String? validateEmail(String? value) {
  final address = value?.trim() ?? '';
  if (address.isEmpty) return 'Enter your email';
  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(address)) {
    return 'Enter a valid email address';
  }
  return null;
}

/// AccountGate replaces every route once the user has signed in.
void openLogin(BuildContext context, [String message = '']) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => Login(message: message),
    ));

/// Fills a tab that only makes sense with an account.
class SignInPrompt extends StatelessWidget {
  const SignInPrompt({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => EmptyState(
        icon: icon,
        title: title,
        message: message,
        action: FilledButton(
          onPressed: () => openLogin(context),
          child: const Text('Sign in or create account'),
        ),
      );
}

class Login extends StatefulWidget {
  const Login(
      {super.key, this.register = false, this.message = '', this.authenticate});

  final bool register;

  /// Why the user has to sign in.
  final String message;
  final Future<bool> Function(
          String email, String password, NewTrader? trader)?
      authenticate;
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  final form = GlobalKey<FormState>();
  String firstName = '';
  String lastName = '';
  String mobile = '';
  final email = TextEditingController();
  final password = TextEditingController();
  final confirmation = TextEditingController();
  bool busy = false;
  bool hidden = true;
  bool get register => widget.register;
  late String message = widget.message;
  String? error;

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    confirmation.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      message = '';
      error = null;
    });
    try {
      final authenticate = widget.authenticate ?? authenticateWithSupabase;
      final signedIn = await authenticate(
        email.text.trim(),
        password.text,
        register
            ? (firstName: firstName, lastName: lastName, mobile: mobile)
            : null,
      );
      if (!mounted) return;
      if (register && !signedIn) {
        Navigator.pop(context, email.text.trim());
      }
    } on AuthException catch (exception) {
      error = exception.message;
    } catch (_) {
      error = 'Unable to connect. Please try again.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String? validatePassword(String? value) {
    if (value == null || value.isEmpty) return 'Enter your password';
    if (register && value.length < 6) return 'Use at least 6 characters';
    return null;
  }

  String? validateConfirmation(String? value) {
    if (value == null || value.isEmpty) return 'Enter the password again';
    return value == password.text ? null : 'The passwords do not match';
  }

  Widget nameField(String label, String hint, ValueChanged<String> onChanged) =>
      TextFormField(
        enabled: !busy,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.next,
        autofillHints: [hint],
        // Both names and a space must fit the contact's 60 characters.
        inputFormatters: [LengthLimitingTextInputFormatter(29)],
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: const Icon(Icons.person_outline),
        ),
        onChanged: (value) => onChanged(value.trim()),
        validator: (value) => (value ?? '').trim().isEmpty
            ? 'Enter your ${label.toLowerCase()}'
            : null,
      );

  Widget passwordField({
    required String label,
    required TextEditingController controller,
    required FormFieldValidator<String> validator,
    required bool last,
  }) =>
      TextFormField(
        controller: controller,
        enabled: !busy,
        autocorrect: false,
        enableSuggestions: false,
        obscureText: hidden,
        textInputAction: last ? TextInputAction.done : TextInputAction.next,
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: const Icon(Icons.lock_outline),
          suffixIcon: IconButton(
            tooltip: hidden ? 'Show password' : 'Hide password',
            icon: Icon(hidden
                ? Icons.visibility_outlined
                : Icons.visibility_off_outlined),
            onPressed: () => setState(() => hidden = !hidden),
          ),
        ),
        validator: validator,
        onFieldSubmitted: last ? (_) => submit() : null,
      );

  Future<void> switchMode() async {
    if (register) {
      Navigator.pop(context);
      return;
    }
    password.clear();
    setState(() {
      message = '';
      error = null;
    });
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Theme(
                data: theme.copyWith(
                  inputDecorationTheme: InputDecorationTheme(
                    filled: true,
                    fillColor: colors.surfaceContainerLowest,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                ),
                child: Form(
                  key: form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          // The logo's dark green needs a light tile in dark mode.
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: colors.outlineVariant),
                          ),
                          child: Image.asset(
                            'assets/logo.png',
                            height: 56,
                            excludeFromSemantics: true,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        register ? 'Join Trade' : 'Welcome back',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        register
                            ? 'Swap what you have for what you want.'
                            : 'Sign in to keep trading.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyLarge
                            ?.copyWith(color: colors.onSurfaceVariant),
                      ),
                      const SizedBox(height: 24),
                      if (message.isNotEmpty) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: colors.primaryContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.info_outline,
                                  color: colors.onPrimaryContainer),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(message,
                                    style: TextStyle(
                                        color: colors.onPrimaryContainer)),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      if (register) ...[
                        nameField('First name', AutofillHints.givenName,
                            (value) => firstName = value),
                        const SizedBox(height: 12),
                        nameField('Last name', AutofillHints.familyName,
                            (value) => lastName = value),
                        const SizedBox(height: 12),
                        TextFormField(
                          enabled: !busy,
                          keyboardType: TextInputType.phone,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.telephoneNumber],
                          decoration: const InputDecoration(
                            labelText: 'Mobile number (WhatsApp)',
                            helperText: 'Traders see your name and number only '
                                'after everyone accepts a trade.',
                            helperMaxLines: 3,
                            errorMaxLines: 3,
                            prefixIcon: Icon(Icons.phone_outlined),
                          ),
                          onChanged: (value) => mobile = value.trim(),
                          validator: validateMobile,
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextFormField(
                        controller: email,
                        enabled: !busy,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Email',
                          prefixIcon: Icon(Icons.mail_outline),
                        ),
                        validator: validateEmail,
                      ),
                      const SizedBox(height: 12),
                      passwordField(
                        label: 'Password',
                        controller: password,
                        validator: validatePassword,
                        last: !register,
                      ),
                      if (register) ...[
                        const SizedBox(height: 12),
                        passwordField(
                          label: 'Confirm password',
                          controller: confirmation,
                          validator: validateConfirmation,
                          last: true,
                        ),
                      ],
                      const SizedBox(height: 16),
                      if (error case final error?) ...[
                        ErrorNotice(error),
                        const SizedBox(height: 16),
                      ],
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
      ),
    );
  }
}
