import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'proposal.dart';
import 'proposal_repository.dart';

/// The database checks the same pattern.
final _phonePattern = RegExp(r'^\+?[0-9][0-9 ()-]{6,19}$');

/// The number as WhatsApp links need it: country code first, digits only.
/// Null if it is not an Egyptian mobile or a full international number.
String? whatsAppNumber(String phone) {
  if (!_phonePattern.hasMatch(phone)) return null;
  var digits = phone.replaceAll(RegExp(r'\D'), '');
  if (phone.startsWith('+') || digits.startsWith('00')) {
    digits = digits.replaceFirst(RegExp('^00'), '');
  } else if (digits.startsWith('01')) {
    digits = '2$digits';
  } else if (!digits.startsWith('201')) {
    return null;
  }
  // "+20 010..." keeps a zero that only belongs in the local form.
  digits = digits.replaceFirst(RegExp('^2001'), '201');
  final valid = digits.startsWith('20')
      ? RegExp(r'^201[0125]\d{8}$')
      : RegExp(r'^[1-9]\d{7,14}$');
  return valid.hasMatch(digits) ? digits : null;
}

String? validateMobile(String? value) =>
    whatsAppNumber(value?.trim() ?? '') == null
        ? 'Enter a mobile number, like 01012345678. Start with + if it is not '
            'Egyptian.'
        : null;

/// Asks for a name and mobile number unless usable ones are already saved. Returns
/// false if the user cancels. A trade nobody can arrange is no use, so call
/// this before accepting one.
Future<bool> ensureContact(
  BuildContext context,
  ProposalRepository repository,
  String userId,
) async {
  final contacts = await repository.contacts();
  final mine = contacts[userId];
  if (mine != null && whatsAppNumber(mine.phone) != null) return true;
  if (!context.mounted) return false;
  return editContact(context, repository, mine);
}

Future<bool> editContact(
  BuildContext context,
  ProposalRepository repository,
  TraderContact? current,
) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ContactDialog(repository: repository, current: current),
    ) ??
    false;

class _ContactDialog extends StatefulWidget {
  const _ContactDialog({required this.repository, this.current});

  final ProposalRepository repository;
  final TraderContact? current;

  @override
  State<_ContactDialog> createState() => _ContactDialogState();
}

class _ContactDialogState extends State<_ContactDialog> {
  final _form = GlobalKey<FormState>();
  late final _names = widget.current?.nameFields(null);
  late String _firstName = _names?['first_name'] ?? '';
  late String _lastName = _names?['last_name'] ?? '';
  late String _phone = widget.current?.phone ?? '';
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.saveContact(
          TraderContact(name: '$_firstName $_lastName', phone: _phone));
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = proposalErrorMessage(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_saving,
        child: AlertDialog(
          title: const Text('Your contact details'),
          scrollable: true,
          content: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                const Text('Other traders see your name. Only the traders in '
                    'a trade see your number, after everyone has accepted it.'),
                TextFormField(
                  enabled: !_saving,
                  decoration: const InputDecoration(labelText: 'First name'),
                  textCapitalization: TextCapitalization.words,
                  autofillHints: const [AutofillHints.givenName],
                  // Both names and a space must fit the contact's 60 characters.
                  maxLength: 29,
                  initialValue: _firstName,
                  onChanged: (value) => _firstName = value.trim(),
                  validator: (_) =>
                      _firstName.isEmpty ? 'Enter your first name' : null,
                ),
                TextFormField(
                  enabled: !_saving,
                  decoration: const InputDecoration(labelText: 'Last name'),
                  textCapitalization: TextCapitalization.words,
                  autofillHints: const [AutofillHints.familyName],
                  maxLength: 29,
                  initialValue: _lastName,
                  onChanged: (value) => _lastName = value.trim(),
                  validator: (_) =>
                      _lastName.isEmpty ? 'Enter your last name' : null,
                ),
                TextFormField(
                  enabled: !_saving,
                  decoration: const InputDecoration(
                      labelText: 'Mobile number (WhatsApp)', errorMaxLines: 3),
                  keyboardType: TextInputType.phone,
                  autofillHints: const [AutofillHints.telephoneNumber],
                  initialValue: _phone,
                  onChanged: (value) => _phone = value.trim(),
                  validator: validateMobile,
                ),
                if (_error case final error?)
                  Text(
                    error,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: _saving ? null : () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Saving...' : 'Save'),
            ),
          ],
        ),
      );
}

/// Who to call about an agreed trade, and who already has their item.
class HandoverSection extends StatefulWidget {
  const HandoverSection({
    super.key,
    required this.participants,
    required this.currentUserId,
    required this.repository,
  });

  final List<TradeParticipant> participants;
  final String currentUserId;
  final ProposalRepository repository;

  @override
  State<HandoverSection> createState() => _HandoverSectionState();
}

class _HandoverSectionState extends State<HandoverSection> {
  late Future<Map<String, TraderContact>> _contacts =
      widget.repository.contacts();

  void _load() => setState(() {
        _contacts = widget.repository.contacts();
      });

  Future<void> _edit(TraderContact? current) async {
    final saved = await editContact(context, widget.repository, current);
    if (saved && mounted) _load();
  }

  Future<void> _copy(String phone) async {
    await Clipboard.setData(ClipboardData(text: phone));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Phone number copied')));
  }

  Future<void> _message(String number, String name) async {
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.https('wa.me', '/$number', {
          'text': 'Hi $name, we agreed a trade on Trade. '
              'When and where can we swap?',
        }),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      // Handled below, like a refusal to open.
    }
    if (opened || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Could not open WhatsApp. Copy the number instead.')));
  }

  Widget _trader(
    int index,
    TradeParticipant trader,
    Map<String, TraderContact> contacts,
  ) {
    final mine = trader.userId == widget.currentUserId;
    final contact = contacts[trader.userId];
    final label = mine ? 'You' : 'Trader ${index + 1}';
    final number =
        mine || contact == null ? null : whatsAppNumber(contact.phone);
    final tile = ListTile(
      leading:
          Icon(trader.receivedAt == null ? Icons.schedule : Icons.check_circle),
      title: Text(contact == null ? label : '$label · ${contact.name}'),
      subtitle: Text([
        contact?.phone ??
            (mine
                ? 'Add your contact details'
                : 'No contact details yet. Check again later.'),
        if (trader.receivedAt != null)
          mine ? 'Done: you have your item' : 'Done: has their item'
        else
          mine ? 'Waiting for your item' : 'Waiting for their item',
      ].join('\n')),
      trailing: mine
          ? IconButton(
              tooltip: 'Edit your contact details',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _edit(contact),
            )
          : contact == null
              ? null
              : IconButton(
                  tooltip: 'Copy phone number',
                  icon: const Icon(Icons.copy),
                  onPressed: () => _copy(contact.phone),
                ),
    );
    if (number == null) return tile;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        tile,
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: FilledButton.icon(
            icon: const Icon(Icons.chat_outlined),
            label: const Text('Message on WhatsApp'),
            onPressed: () => _message(number, contact!.name),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Text('Handover', style: Theme.of(context).textTheme.titleLarge),
          if (widget.participants.any((p) => p.receivedAt == null))
            const Text('Contact each other on WhatsApp to agree where and '
                'when to swap.'),
          FutureBuilder(
            future: _contacts,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              if (snapshot.hasError) {
                return OutlinedButton(
                  onPressed: _load,
                  child: const Text('Could not load contacts. Retry'),
                );
              }
              return Card(
                margin: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (final (index, trader) in widget.participants.indexed)
                      _trader(index, trader, snapshot.requireData),
                  ],
                ),
              );
            },
          ),
        ],
      );
}
