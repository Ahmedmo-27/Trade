import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'admin_screen.dart';
import 'brand_widgets.dart';
import 'community.dart';
import 'proposals/proposal_repository.dart';
import 'proposals/proposal_widgets.dart';

const reportReasons = [
  'Scam or fraud',
  'Fake or misleading item',
  'Prohibited item',
  'Rude or abusive',
  'Something else',
];

/// Report and block, for each of [subjects].
class SafetyMenu extends ConsumerWidget {
  const SafetyMenu({
    super.key,
    required this.community,
    required this.subjects,
    required this.onBlocked,
  });

  final Community community;
  final List<Subject> subjects;

  /// The screen shows something the user can no longer see, so leave it.
  final VoidCallback onBlocked;

  Future<void> _report(
      BuildContext context, WidgetRef ref, Subject subject) async {
    final sent = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ReportDialog(community, subject),
    );
    if (sent != true || !context.mounted) return;
    // The profile counts reports.
    ref.invalidate(traderProvider((community, subject.userId)));
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Report sent. An admin will look at it.')));
  }

  Future<void> _block(
      BuildContext context, WidgetRef ref, Subject subject) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Block ${subject.name}?'),
        content: const Text(
            'You will not see each other\'s listings, trade or chat. Pending '
            'proposals you share will close. If you already agreed a trade, '
            'they can still see your phone number.\n\n'
            'You can unblock them from Account.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Block'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    var message = 'Trader blocked';
    try {
      await community.block(subject);
    } catch (error) {
      message = proposalErrorMessage(error);
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    if (message != 'Trader blocked') return;
    ref.invalidate(blockedProvider(community));
    onBlocked();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final named = [
      for (final subject in subjects)
        (
          userId: subject.userId,
          name: ref
                  .watch(traderProvider((community, subject.userId)))
                  .value
                  ?.name ??
              subject.name,
          label: subject.label,
          listingId: subject.listingId,
          proposalId: subject.proposalId,
        ),
    ];
    return PopupMenuButton<VoidCallback>(
      tooltip: 'Report or block',
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        for (final subject in named) ...[
          PopupMenuItem(
            value: () => _report(context, ref, subject),
            child: Text('Report ${subject.name}'),
          ),
          PopupMenuItem(
            value: () => _block(context, ref, subject),
            child: Text('Block ${subject.name}'),
          ),
        ],
      ],
    );
  }
}

class _ReportDialog extends StatefulWidget {
  const _ReportDialog(this.community, this.subject);

  final Community community;
  final Subject subject;

  @override
  State<_ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<_ReportDialog> {
  final _form = GlobalKey<FormState>();
  String? _reason;
  String _details = '';
  bool _sending = false;
  String? _error;

  Future<void> _send() async {
    if (_sending || !_form.currentState!.validate()) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.community.report(widget.subject, _reason!, _details.trim());
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = proposalErrorMessage(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_sending,
        child: AlertDialog(
          title: Text('Report ${widget.subject.name}'),
          scrollable: true,
          content: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                if (widget.subject.proposalId != null)
                  const Text('An admin will be able to read this chat.'),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Reason'),
                  items: [
                    for (final reason in reportReasons)
                      DropdownMenuItem(value: reason, child: Text(reason)),
                  ],
                  onChanged: _sending ? null : (reason) => _reason = reason,
                  validator: (reason) =>
                      reason == null ? 'Choose a reason' : null,
                ),
                TextFormField(
                  enabled: !_sending,
                  decoration: const InputDecoration(
                      labelText: 'What happened? (optional)'),
                  textCapitalization: TextCapitalization.sentences,
                  maxLength: 500,
                  minLines: 2,
                  maxLines: 5,
                  onChanged: (value) => _details = value,
                ),
                if (_error case final error?) ErrorNotice(error),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: _sending ? null : () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: _sending ? null : _send,
              child: Text(_sending ? 'Sending…' : 'Send report'),
            ),
          ],
        ),
      );
}

/// The Account tab's links to the blocked list and, for an admin, the reports.
class SafetyLinks extends ConsumerWidget {
  const SafetyLinks(this.community, {super.key});

  final Community community;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void open(Widget screen) => Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));
    return Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.block),
            title: const Text('Blocked traders'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => open(BlockedScreen(community)),
          ),
          if (ref.watch(isAdminProvider(community)).value ?? false) ...[
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.flag_outlined),
              title: const Text('Reports'),
              subtitle: const Text('Only admins see this'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => open(AdminScreen(community)),
            ),
          ],
        ],
      ),
    );
  }
}

class BlockedScreen extends ConsumerWidget {
  const BlockedScreen(this.community, {super.key});

  final Community community;

  Future<void> _unblock(BuildContext context, WidgetRef ref, String id) async {
    var message = 'Trader unblocked';
    try {
      await community.unblock(id);
    } catch (_) {
      message = 'Could not unblock. Check your connection and try again.';
    }
    if (!context.mounted) return;
    ref.invalidate(blockedProvider(community));
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: const Text('Blocked traders')),
        body: switch (ref.watch(blockedProvider(community))) {
          AsyncValue(hasError: true, isLoading: false) => EmptyState(
              icon: Icons.cloud_off_outlined,
              title: 'Could not load the list',
              message: 'Check your connection and try again.',
              action: FilledButton(
                onPressed: () => ref.invalidate(blockedProvider(community)),
                child: const Text('Try again'),
              ),
            ),
          AsyncValue(value: final blocked?) when blocked.isEmpty =>
            const EmptyState(
              icon: Icons.people_outline,
              title: 'Nobody is blocked',
              message: 'You can block a trader from their listing or a chat.',
            ),
          AsyncValue(value: final blocked?) => ListView(
              children: [
                for (final MapEntry(key: id, value: label) in blocked.entries)
                  ListTile(
                    leading: const Icon(Icons.person_off_outlined),
                    title: Text(label),
                    trailing: TextButton(
                      onPressed: () => _unblock(context, ref, id),
                      child: const Text('Unblock'),
                    ),
                  ),
              ],
            ),
          _ => const Center(child: CircularProgressIndicator()),
        },
      );
}
