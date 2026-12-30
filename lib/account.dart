import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:image_picker/image_picker.dart';

import 'api.dart';
import 'community.dart';
import 'listing.dart' show itemKey;
import 'login.dart';
import 'proposals/proposal_widgets.dart';
import 'proposals/trader_contacts.dart';
import 'safety.dart';

typedef Profile = ({
  String firstName,
  String lastName,
  String mobile,
  String photo,
});

typedef SavePlaces = Future<void> Function(String area, List<String> places);

/// Returns false while a new email still needs confirming.
typedef ChangeLogin = Future<bool> Function(String currentPassword,
    {String? email, String? password});

typedef PickAvatar = Future<Uint8List?> Function({required bool camera});

Future<Uint8List?> pickAvatar({required bool camera}) async {
  final file = await ImagePicker().pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 512,
      maxHeight: 512,
      imageQuality: 80);
  return file?.readAsBytes();
}

class AccountScreen extends StatelessWidget {
  const AccountScreen({
    super.key,
    this.email,
    this.firstName = '',
    this.lastName = '',
    this.area = '',
    this.places = const [],
    this.mobile = '',
    this.photo = '',
    this.pendingEmail = '',
    this.onChangeLogin,
    this.onSave,
    this.onSavePlaces,
    this.onUpload,
    this.pick = pickAvatar,
    this.community,
  });

  final String? email;
  final String firstName;
  final String lastName;
  final String area;

  /// Where the user is willing to go for a trade.
  final List<String> places;
  final String mobile;
  final String photo;

  /// A new email that is waiting for confirmation.
  final String pendingEmail;

  /// Null hides the change email and change password buttons.
  final ChangeLogin? onChangeLogin;
  final Future<void> Function(Profile profile)? onSave;

  /// Null hides the edit location and edit places buttons.
  final SavePlaces? onSavePlaces;

  /// Stores a photo and returns its URL. Null hides the photo buttons.
  final Future<String> Function(Uint8List bytes)? onUpload;
  final PickAvatar pick;

  /// Null hides the blocked traders and reports.
  final Community? community;

  /// Both buttons open one form, because the two answers belong together.
  Widget? _placesButton(BuildContext context, String tooltip) {
    final save = onSavePlaces;
    if (save == null) return null;
    return IconButton(
      tooltip: tooltip,
      icon: const Icon(Icons.edit_outlined),
      onPressed: () async {
        final saved = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => _EditPlaces(area, places, save),
        );
        if (context.mounted && saved == true) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('Places saved')));
        }
      },
    );
  }

  Widget? _changeButton(BuildContext context, {required bool password}) {
    final change = onChangeLogin;
    if (change == null) return null;
    return IconButton(
      tooltip: password ? 'Change password' : 'Change email',
      icon: const Icon(Icons.edit_outlined),
      onPressed: () async {
        final message = await showDialog<String>(
          context: context,
          barrierDismissible: false,
          builder: (_) => _ChangeLogin(change, password: password),
        );
        if (context.mounted && message != null) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(message)));
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final save = onSave;
    final name = '$firstName $lastName'.trim();
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const SizedBox(height: 16),
        Center(child: Avatar(photo)),
        const SizedBox(height: 16),
        Text(name.isEmpty ? 'Add your name' : name,
            textAlign: TextAlign.center, style: theme.textTheme.headlineSmall),
        const SizedBox(height: 24),
        Card(
            child: Column(children: [
          ListTile(
            leading: const Icon(Icons.location_on_outlined),
            title: const Text('Location'),
            subtitle: Text(area.isEmpty ? 'Not provided' : area),
            trailing: _placesButton(context, 'Edit location'),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.directions_outlined),
            title: const Text("Places I'm willing to go"),
            subtitle: Text(places.isEmpty ? 'Not provided' : places.join(', ')),
            trailing: _placesButton(context, 'Edit places'),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.mail_outline),
            title: const Text('Email'),
            subtitle: Text([
              email?.isNotEmpty == true ? email! : 'Not provided',
              if (pendingEmail.isNotEmpty) 'Waiting to confirm $pendingEmail',
            ].join('\n')),
            trailing: _changeButton(context, password: false),
          ),
          if (onChangeLogin != null) ...[
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.lock_outline),
              title: const Text('Password'),
              subtitle: const Text('Hidden'),
              trailing: _changeButton(context, password: true),
            ),
          ],
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.phone_outlined),
            title: const Text('Mobile number'),
            subtitle: Text(mobile.isEmpty ? 'Not provided' : mobile),
          ),
        ])),
        if (community case final community?) ...[
          const SizedBox(height: 12),
          SafetyLinks(community),
        ],
        const SizedBox(height: 20),
        if (save != null)
          FilledButton.icon(
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Edit profile'),
            onPressed: () async {
              final saved = await showDialog<bool>(
                context: context,
                barrierDismissible: false,
                builder: (_) => _EditProfile((
                  firstName: firstName,
                  lastName: lastName,
                  mobile: mobile,
                  photo: photo,
                ), save, onUpload, pick),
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

/// The profile is part of every sign-in token, so the list stays short.
const _maxPlaces = 10;

class _EditPlaces extends StatefulWidget {
  const _EditPlaces(this.area, this.places, this.save);
  final String area;
  final List<String> places;
  final SavePlaces save;

  @override
  State<_EditPlaces> createState() => _EditPlacesState();
}

class _EditPlacesState extends State<_EditPlaces> {
  final form = GlobalKey<FormState>();
  final placeField = GlobalKey<FormFieldState<String>>();
  final place = TextEditingController();
  late String area = widget.area;
  late final places = [...widget.places];
  bool saving = false;
  String? error;

  @override
  void dispose() {
    place.dispose();
    super.dispose();
  }

  String? validatePlace(String? value) =>
      value!.trim().length == 1 ? 'Enter at least 2 characters' : null;

  void add() {
    final value = place.text.trim();
    if (value.isEmpty || !placeField.currentState!.validate()) return;
    setState(() {
      if (!places.map(itemKey).contains(itemKey(value))) places.add(value);
      place.clear();
    });
  }

  Future<void> submit() async {
    if (saving || !form.currentState!.validate()) return;
    // Keeps a place that was typed without tapping Add.
    add();
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.save(area, [...places]);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        saving = false;
        error = 'Could not save. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final full = places.length >= _maxPlaces;
    return PopScope(
      canPop: !saving,
      child: AlertDialog(
        title: const Text('Edit places'),
        scrollable: true,
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              TextFormField(
                initialValue: area,
                enabled: !saving,
                textCapitalization: TextCapitalization.words,
                maxLength: 60,
                decoration: const InputDecoration(
                    labelText: 'My location',
                    hintText: 'Nasr City',
                    helperText: 'Fills in your new listings, where everyone '
                        'can see it. Do not enter your address.',
                    helperMaxLines: 3),
                onChanged: (value) => area = value.trim(),
                validator: validatePlace,
              ),
              TextFormField(
                key: placeField,
                controller: place,
                enabled: !saving && !full,
                textCapitalization: TextCapitalization.words,
                maxLength: 60,
                decoration: InputDecoration(
                    labelText: "Add a place I'm willing to go",
                    hintText: 'Maadi',
                    helperText: full
                        ? 'You can add up to $_maxPlaces places.'
                        : 'Your Matches include traders in these places.',
                    helperMaxLines: 3,
                    suffixIcon: IconButton(
                      tooltip: 'Add place',
                      icon: const Icon(Icons.add),
                      onPressed: saving || full ? null : add,
                    )),
                onFieldSubmitted: (_) => add(),
                validator: validatePlace,
              ),
              Wrap(spacing: 8, children: [
                for (final value in places)
                  InputChip(
                    label: Text(value),
                    deleteButtonTooltipMessage: 'Remove $value',
                    onDeleted: saving
                        ? null
                        : () => setState(() => places.remove(value)),
                  ),
              ]),
              if (error case final error?) ErrorNotice(error),
            ],
          ),
        ),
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

class _ChangeLogin extends StatefulWidget {
  const _ChangeLogin(this.change, {required this.password});
  final ChangeLogin change;

  /// Changes the password if true, otherwise the email.
  final bool password;

  @override
  State<_ChangeLogin> createState() => _ChangeLoginState();
}

class _ChangeLoginState extends State<_ChangeLogin> {
  final form = GlobalKey<FormState>();
  String current = '';
  String email = '';
  String password = '';
  bool hidden = true;
  bool saving = false;
  String? error;

  Future<void> submit() async {
    if (saving || !form.currentState!.validate()) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final done = widget.password
          ? await widget.change(current, password: password)
          : await widget.change(current, email: email);
      if (!mounted) return;
      Navigator.pop(
          context,
          widget.password
              ? 'Password changed'
              : done
                  ? 'Email changed'
                  : 'Open the links we emailed you to confirm the change');
      return;
    } on ApiException catch (exception) {
      error = exception.message;
    } catch (_) {
      error = 'Unable to connect. Please try again.';
    }
    if (mounted) setState(() => saving = false);
  }

  Widget passwordField(
    String label,
    String hint,
    ValueChanged<String> onChanged,
    FormFieldValidator<String> validator,
  ) =>
      TextFormField(
        enabled: !saving,
        autocorrect: false,
        enableSuggestions: false,
        obscureText: hidden,
        autofillHints: [hint],
        decoration: InputDecoration(labelText: label),
        onChanged: onChanged,
        validator: validator,
      );

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !saving,
        child: AlertDialog(
          title: Text(widget.password ? 'Change password' : 'Change email'),
          scrollable: true,
          content: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                passwordField(
                  'Current password',
                  AutofillHints.password,
                  (value) => current = value,
                  (_) => current.isEmpty ? 'Enter your current password' : null,
                ),
                if (widget.password) ...[
                  passwordField(
                    'New password',
                    AutofillHints.newPassword,
                    (value) => password = value,
                    (_) => password.length < 6
                        ? 'Use at least 6 characters'
                        : password == current
                            ? 'Choose a different password'
                            : null,
                  ),
                  passwordField(
                    'Confirm new password',
                    AutofillHints.newPassword,
                    (_) {},
                    (value) =>
                        value == password ? null : 'The passwords do not match',
                  ),
                ] else
                  TextFormField(
                    enabled: !saving,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(labelText: 'New email'),
                    onChanged: (value) => email = value.trim(),
                    validator: validateEmail,
                  ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: () => setState(() => hidden = !hidden),
                    icon: Icon(hidden
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined),
                    label: Text(hidden ? 'Show password' : 'Hide password'),
                  ),
                ),
                if (error case final error?) ErrorNotice(error),
              ],
            ),
          ),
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

bool validPhoto(String value) {
  final uri = Uri.tryParse(value);
  return uri != null &&
      // The local test server has no HTTPS.
      (uri.scheme == 'https' ||
          serverUrl.isNotEmpty && value.startsWith('$serverUrl/')) &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty;
}

class Avatar extends StatelessWidget {
  const Avatar(this.photo, {super.key, this.radius = 52});
  final String photo;
  final double radius;

  @override
  Widget build(BuildContext context) => CircleAvatar(
        radius: radius,
        foregroundImage: validPhoto(photo) ? NetworkImage(photo) : null,
        onForegroundImageError: validPhoto(photo) ? (_, __) {} : null,
        child: Icon(Icons.person_outline, size: radius),
      );
}

class _EditProfile extends StatefulWidget {
  const _EditProfile(this.profile, this.save, this.upload, this.pick);
  final Profile profile;
  final Future<void> Function(Profile) save;
  final Future<String> Function(Uint8List)? upload;
  final PickAvatar pick;

  @override
  State<_EditProfile> createState() => _EditProfileState();
}

class _EditProfileState extends State<_EditProfile> {
  final form = GlobalKey<FormState>();
  late String firstName = widget.profile.firstName;
  late String lastName = widget.profile.lastName;
  late String mobile = widget.profile.mobile;
  late String photo = widget.profile.photo;
  bool saving = false;
  bool uploading = false;
  String? error;

  bool get busy => saving || uploading;

  Future<void> changePhoto({required bool camera}) async {
    if (busy) return;
    setState(() {
      uploading = true;
      error = null;
    });
    try {
      final bytes = await widget.pick(camera: camera);
      if (bytes != null) photo = await widget.upload!(bytes);
    } on PlatformException {
      error = camera
          ? 'Could not open the camera. Choose from the gallery instead.'
          : 'Could not open the gallery. Take a photo instead.';
    } catch (_) {
      error = 'Could not add the photo. Check your connection and try again.';
    } finally {
      if (mounted) setState(() => uploading = false);
    }
  }

  Future<void> submit() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.save((
        firstName: firstName,
        lastName: lastName,
        mobile: mobile,
        photo: photo,
      ));
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        saving = false;
        error = 'Could not save. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: const Text('Edit profile'),
        scrollable: true,
        content: Form(
            key: form,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Avatar(photo),
              if (uploading) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(semanticsLabel: 'Adding photo'),
              ],
              const SizedBox(height: 8),
              Wrap(alignment: WrapAlignment.center, children: [
                if (widget.upload != null) ...[
                  TextButton.icon(
                    onPressed: busy ? null : () => changePhoto(camera: true),
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: const Text('Take photo'),
                  ),
                  TextButton.icon(
                    onPressed: busy ? null : () => changePhoto(camera: false),
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('From gallery'),
                  ),
                ],
                if (photo.isNotEmpty)
                  TextButton.icon(
                    onPressed: busy ? null : () => setState(() => photo = ''),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Remove photo'),
                  ),
              ]),
              const SizedBox(height: 16),
              TextFormField(
                initialValue: firstName,
                enabled: !saving,
                textCapitalization: TextCapitalization.words,
                autofillHints: const [AutofillHints.givenName],
                // Both names and a space must fit the contact's 60 characters.
                maxLength: 29,
                decoration: const InputDecoration(labelText: 'First name'),
                onChanged: (value) => firstName = value.trim(),
                validator: (_) =>
                    firstName.isEmpty ? 'Enter your first name' : null,
              ),
              TextFormField(
                initialValue: lastName,
                enabled: !saving,
                textCapitalization: TextCapitalization.words,
                autofillHints: const [AutofillHints.familyName],
                maxLength: 29,
                decoration: const InputDecoration(labelText: 'Last name'),
                onChanged: (value) => lastName = value.trim(),
                validator: (_) =>
                    lastName.isEmpty ? 'Enter your last name' : null,
              ),
              TextFormField(
                initialValue: mobile,
                enabled: !saving,
                keyboardType: TextInputType.phone,
                autofillHints: const [AutofillHints.telephoneNumber],
                decoration: const InputDecoration(
                    labelText: 'Mobile number (WhatsApp)',
                    errorMaxLines: 3,
                    helperText:
                        'Other traders see your name and photo. They see '
                        'your number only after everyone accepts a trade.',
                    helperMaxLines: 3),
                onChanged: (value) => mobile = value.trim(),
                validator: validateMobile,
              ),
              if (error case final message?) ...[
                const SizedBox(height: 16),
                Text(message,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ])),
        actions: [
          TextButton(
              onPressed: busy ? null : () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: busy ? null : submit,
              child: Text(saving ? 'Saving…' : 'Save')),
        ],
      ),
    );
  }
}
