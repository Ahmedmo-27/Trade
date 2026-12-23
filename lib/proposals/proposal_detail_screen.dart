import 'package:flutter/material.dart';

import 'proposal.dart';
import 'proposal_repository.dart';
import 'proposal_widgets.dart';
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

  /// A failed answer may have been saved, so reload before voting again.
  bool _mustReload = false;

  Future<void> _respond(bool accept) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final updated =
          await widget.repository.respond(_proposal.id, accept: accept);
      if (!mounted) return;
      setState(() {
        _proposal = updated;
        _busy = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('You ${accept ? 'accepted' : 'declined'} the trade.'),
      ));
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

  Future<void> _reload() async {
    setState(() => _busy = true);
    try {
      final proposals = await widget.repository.list();
      final updated = proposals.firstWhere((p) => p.id == _proposal.id);
      if (!mounted) return;
      setState(() {
        _proposal = updated;
        _busy = false;
        // Nothing to retry: the answer was saved, or the proposal has closed.
        if (_mustReload || !updated.needsResponseFrom(widget.currentUserId)) {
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
    final reason = _proposal.statusReason;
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
                        statusLabel(_proposal.status),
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
        ],
      ),
      bottomNavigationBar: _mustReload || needsAnswer || _error != null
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
                    onPressed: _busy ? null : () => _respond(true),
                    child: const Text('Accept'),
                  ),
                  OutlinedButton(
                    onPressed: _busy ? null : _confirmDecline,
                    child: const Text('Decline'),
                  ),
                ],
              ],
            )
          : null,
    );
  }
}

String statusLabel(ProposalStatus status) => switch (status) {
      ProposalStatus.pending => 'Pending',
      ProposalStatus.agreed => 'Agreed',
      ProposalStatus.declined => 'Declined',
      ProposalStatus.expired => 'Expired',
    };
