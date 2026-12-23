import 'package:flutter/material.dart';

import 'proposal.dart';
import 'proposal_repository.dart';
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
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = proposalErrorMessage(error));
      await _reload();
    }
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
    return Scaffold(
      appBar: AppBar(title: const Text('Trade proposal')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(statusLabel(_proposal.status),
              style: theme.textTheme.headlineSmall),
          if (reason != null) Text(reason),
          const SizedBox(height: 16),
          TransferList(
            participants: _proposal.participants,
            currentUserId: widget.currentUserId,
            status: _proposal.status,
          ),
          if (_error case final error?) ...[
            const SizedBox(height: 16),
            Semantics(
              liveRegion: true,
              child:
                  Text(error, style: TextStyle(color: theme.colorScheme.error)),
            ),
          ],
          const SizedBox(height: 16),
          if (_mustReload)
            FilledButton(
              onPressed: _busy ? null : _reload,
              child: const Text('Reload'),
            )
          else if (_proposal.needsResponseFrom(widget.currentUserId)) ...[
            FilledButton(
              onPressed: _busy ? null : () => _respond(true),
              child: const Text('Accept'),
            ),
            OutlinedButton(
              onPressed: _busy ? null : () => _respond(false),
              child: const Text('Decline'),
            ),
          ],
        ],
      ),
    );
  }
}

String statusLabel(ProposalStatus status) => switch (status) {
      ProposalStatus.pending => 'Pending',
      ProposalStatus.agreed => 'Agreed',
      ProposalStatus.declined => 'Declined',
      ProposalStatus.expired => 'Expired',
    };
