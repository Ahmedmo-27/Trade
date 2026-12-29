import 'package:flutter/material.dart';

import 'proposal.dart';
import 'proposal_repository.dart';
import 'proposal_widgets.dart';
import 'trader_contacts.dart';
import 'transfer_list.dart';

class ProposalDetailScreen extends StatefulWidget {
  const ProposalDetailScreen({
    super.key,
    required this.proposal,
    required this.currentUserId,
    required this.repository,
  });

  final Proposal proposal;
  final String currentUserId;
  final ProposalRepository repository;

  @override
  State<ProposalDetailScreen> createState() => _ProposalDetailScreenState();
}

class _ProposalDetailScreenState extends State<ProposalDetailScreen> {
  late Proposal _proposal = widget.proposal;
  bool _busy = false;
  String? _error;

  /// The signed-in user still has something to do here.
  bool get _canAct =>
      _proposal.needsResponseFrom(widget.currentUserId) || _needsReceipt;

  bool get _needsReceipt => _proposal.needsReceiptFrom(widget.currentUserId);

  /// A failed answer may have been saved, so reload before voting again.
  bool _mustReload = false;

  Future<void> _accept() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    var ready = false;
    try {
      ready =
          await ensureContact(context, widget.repository, widget.currentUserId);
    } catch (error) {
      _error = proposalErrorMessage(error);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (ready) await _respond(true);
  }

  Future<void> _respond(bool accept) => _save(
        () => widget.repository.respond(_proposal.id, accept: accept),
        'You ${accept ? 'accepted' : 'declined'} the trade.',
      );

  Future<void> _save(Future<Proposal> Function() action, String success) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final updated = await action();
      if (!mounted) return;
      setState(() {
        _proposal = updated;
        _busy = false;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(success)));
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = proposalErrorMessage(error));
      await _reload();
    }
  }

  Future<void> _confirmDecline() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Decline this trade?'),
        content: const Text(
            'This ends the trade for everyone. You cannot change your answer.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Decline trade'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await _respond(false);
  }

  Future<void> _confirmReceived() async {
    final trade = _proposal.participants;
    final me = trade.indexWhere((p) => p.userId == widget.currentUserId);
    // The trader before me gives to me. Dart's % keeps -1 in range.
    final item = trade[(me - 1) % trade.length].item;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Did you receive your item?'),
        content: Text('Confirm only once you have $item and have checked it. '
            'You cannot undo this.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Not yet'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Yes, I have it'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _save(() => widget.repository.confirmReceived(_proposal.id),
        'Receipt confirmed.');
  }

  Future<void> _reload() async {
    setState(() => _busy = true);
    try {
      final proposals = await widget.repository.list();
      final updated = proposals.firstWhere((p) => p.id == _proposal.id);
      if (!mounted) return;
      final couldConfirm = _needsReceipt;
      setState(() {
        _proposal = updated;
        _busy = false;
        // Nothing to retry: the answer was saved, or the proposal has closed.
        if (_mustReload || !_canAct || _needsReceipt != couldConfirm) {
          _error = null;
        }
        _mustReload = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _mustReload = true;
        _error = 'Could not check whether your answer was saved.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final agreed = _proposal.status == ProposalStatus.agreed;
    final reason = _proposal.statusReason ??
        (_proposal.isCompleted
            ? 'Everyone has their item.'
            : agreed
                ? 'Swap the items, then confirm you received yours.'
                : null);
    final needsAnswer = _proposal.needsResponseFrom(widget.currentUserId);
    final style = statusStyle(theme.colorScheme, _proposal.status,
        needsAnswer: needsAnswer);
    return Scaffold(
      appBar: AppBar(title: const Text('Trade proposal')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: style.background,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              children: [
                Icon(style.icon, size: 32, color: style.foreground),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        statusLabel(_proposal),
                        style: theme.textTheme.headlineSmall
                            ?.copyWith(color: style.foreground),
                      ),
                      if (reason != null)
                        Text(reason, style: TextStyle(color: style.foreground)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          TransferList(
            participants: _proposal.participants,
            currentUserId: widget.currentUserId,
            status: _proposal.status,
          ),
          if (agreed) ...[
            const SizedBox(height: 16),
            HandoverSection(
              participants: _proposal.participants,
              currentUserId: widget.currentUserId,
              repository: widget.repository,
            ),
          ],
        ],
      ),
      bottomNavigationBar: _mustReload || _canAct || _error != null
          ? ActionBar(
              error: _error,
              actions: [
                if (_mustReload)
                  FilledButton(
                    onPressed: _busy ? null : _reload,
                    child: const Text('Reload'),
                  )
                else if (needsAnswer) ...[
                  FilledButton(
                    onPressed: _busy ? null : _accept,
                    child: const Text('Accept'),
                  ),
                  OutlinedButton(
                    onPressed: _busy ? null : _confirmDecline,
                    child: const Text('Decline'),
                  ),
                ] else if (_canAct)
                  FilledButton(
                    onPressed: _busy ? null : _confirmReceived,
                    child: const Text('I received my item'),
                  ),
              ],
            )
          : null,
    );
  }
}

String statusLabel(Proposal proposal) => switch (proposal.status) {
      ProposalStatus.pending => 'Pending',
      ProposalStatus.agreed => proposal.isCompleted ? 'Completed' : 'Agreed',
      ProposalStatus.declined => 'Declined',
      ProposalStatus.expired => 'Expired',
    };
