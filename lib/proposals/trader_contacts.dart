import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'proposal.dart';
import 'proposal_repository.dart';

/// Asks for a name and phone unless they are already saved. Returns false if
/// the user cancels. A trade nobody can arrange is no use, so call this before
/// accepting one.
Future<bool> ensureContact(
  BuildContext context,
  ProposalRepository repository,
  String userId,
) async {
  final contacts = await repository.contacts();
  if (contacts.containsKey(userId)) return true;
  if (!context.mounted) return false;
  return editContact(context, repository, null);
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
  late String _name = widget.current?.name ?? '';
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
      await widget.repository
          .saveContact(TraderContact(name: _name, phone: _phone));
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
                const Text('Only the traders in a trade see these, and only '
                    'after everyone has accepted it.'),
                TextFormField(
                  enabled: !_saving,
                  decoration: const InputDecoration(labelText: 'Name'),
                  textCapitalization: TextCapitalization.words,
                  autofillHints: const [AutofillHints.name],
                  maxLength: 60,
                  initialValue: _name,
                  onChanged: (value) => _name = value.trim(),
                  validator: (_) => _name.isEmpty ? 'Enter your name' : null,
                ),
                TextFormField(
                  enabled: !_saving,
                  decoration: const InputDecoration(labelText: 'Phone'),
                  keyboardType: TextInputType.phone,
                  autofillHints: const [AutofillHints.telephoneNumber],
                  initialValue: _phone,
                  onChanged: (value) => _phone = value.trim(),
                  // The database checks the same pattern.
                  validator: (_) =>
                      RegExp(r'^\+?[0-9][0-9 ()-]{6,19}$').hasMatch(_phone)
                          ? null
                          : 'Enter a valid phone number',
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

  Widget _trader(
    int index,
    TradeParticipant trader,
    Map<String, TraderContact> contacts,
  ) {
    final mine = trader.userId == widget.currentUserId;
    final contact = contacts[trader.userId];
    final label = mine ? 'You' : 'Trader ${index + 1}';
    return ListTile(
      leading:
          Icon(trader.receivedAt == null ? Icons.schedule : Icons.check_circle),
      title: Text(contact == null ? label : '$label · ${contact.name}'),
      subtitle: Text([
        contact?.phone ??
            (mine
                ? 'Add your contact details'
                : 'No contact details yet. Check again later.'),
        if (trader.receivedAt != null)
          'Item received'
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
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Text('Handover', style: Theme.of(context).textTheme.titleLarge),
          if (widget.participants.any((p) => p.receivedAt == null))
            const Text('Contact each other to agree where and when to swap.'),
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
