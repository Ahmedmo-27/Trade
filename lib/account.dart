import 'package:flutter/material.dart';

class AccountScreen extends StatelessWidget {
  const AccountScreen({
    super.key,
    this.email,
    this.mobile = '',
    this.photo = '',
    this.onSave,
  });

  final String? email;
  final String mobile;
  final String photo;
  final Future<void> Function(String, String)? onSave;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final save = onSave;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const SizedBox(height: 16),
        Center(
          child: CircleAvatar(
            radius: 52,
            foregroundImage: validPhoto(photo) ? NetworkImage(photo) : null,
            onForegroundImageError: validPhoto(photo) ? (_, __) {} : null,
            child: const Icon(Icons.person_outline, size: 52),
          ),
        ),
        const SizedBox(height: 16),
        Text('Account information',
            textAlign: TextAlign.center, style: theme.textTheme.headlineSmall),
        const SizedBox(height: 24),
        Card(
            child: Column(children: [
          ListTile(
            leading: const Icon(Icons.mail_outline),
            title: const Text('Email'),
            subtitle: Text(email?.isNotEmpty == true ? email! : 'Not provided'),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.phone_outlined),
            title: const Text('Mobile number'),
            subtitle: Text(mobile.isEmpty ? 'Not provided' : mobile),
          ),
        ])),
        const SizedBox(height: 20),
        if (save != null)
          FilledButton.icon(
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Edit profile'),
            onPressed: () async {
              final saved = await showDialog<bool>(
                context: context,
                barrierDismissible: false,
                builder: (_) => _EditProfile(mobile, photo, save),
              );
              if (context.mounted && saved == true) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Profile saved')),
                );
              }
            },
          ),
      ],
    );
  }
}

bool validPhoto(String value) {
  final uri = Uri.tryParse(value);
  return uri != null &&
      uri.scheme == 'https' &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty;
}

class _EditProfile extends StatefulWidget {
  const _EditProfile(this.mobile, this.photo, this.save);
  final String mobile;
  final String photo;
  final Future<void> Function(String, String) save;

  @override
  State<_EditProfile> createState() => _EditProfileState();
}

class _EditProfileState extends State<_EditProfile> {
  final form = GlobalKey<FormState>();
  late String mobile = widget.mobile;
  late String photo = widget.photo;
  bool saving = false;
  bool failed = false;

  Future<void> submit() async {
    if (saving || !form.currentState!.validate()) return;
    setState(() {
      saving = true;
      failed = false;
    });
    try {
      await widget.save(mobile.trim(), photo.trim());
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        saving = false;
        failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !saving,
      child: AlertDialog(
        title: const Text('Edit profile'),
        scrollable: true,
        content: Form(
            key: form,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextFormField(
                initialValue: widget.mobile,
                enabled: !saving,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Mobile number'),
                onChanged: (value) => mobile = value,
                validator: (value) {
                  final digits = value!.replaceAll(RegExp(r'[\s()-]'), '');
                  return value.trim().isEmpty ||
                          RegExp(r'^\+?[0-9]{7,15}$').hasMatch(digits)
                      ? null
                      : 'Enter 7 to 15 digits';
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                initialValue: widget.photo,
                enabled: !saving,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                    labelText: 'Photo URL', hintText: 'https://…'),
                onChanged: (value) => photo = value,
                validator: (value) =>
                    value!.trim().isEmpty || validPhoto(value.trim())
                        ? null
                        : 'Use an HTTPS photo link',
              ),
              if (failed)
                Text('Could not save. Please try again.',
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
            ])),
        actions: [
          TextButton(
              onPressed: saving ? null : () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: saving ? null : submit,
              child: Text(saving ? 'Saving…' : 'Save')),
        ],
      ),
    );
  }
}
