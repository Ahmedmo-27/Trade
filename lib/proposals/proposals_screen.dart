import 'package:flutter/material.dart';

import 'proposal.dart';
import 'proposal_detail_screen.dart';
import 'proposal_repository.dart';

/// Sent and received proposals. The app shell provides the Scaffold.
class ProposalsScreen extends StatefulWidget {
  const ProposalsScreen({
    super.key,
    required this.currentUserId,
    required this.repository,
  });

  final String currentUserId;
  final ProposalRepository repository;

  @override
  State<ProposalsScreen> createState() => _ProposalsScreenState();
}

class _ProposalsScreenState extends State<ProposalsScreen> {
  List<Proposal>? _proposals;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final proposals = await widget.repository.list();
      if (!mounted) return;
      setState(() {
        _proposals = proposals;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = proposalErrorMessage(error));
    }
  }

  void _retry() {
    setState(() => _error = null);
    _load();
  }

  Future<void> _open(Proposal proposal) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProposalDetailScreen(
          proposal: proposal,
          currentUserId: widget.currentUserId,
          repository: widget.repository,
        ),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final proposals = _proposals;
    if (proposals == null && _error == null) {
      return const Center(
        child: CircularProgressIndicator(semanticsLabel: 'Loading proposals'),
      );
    }
    bool isSent(Proposal p) => p.creatorId == widget.currentUserId;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          if (_error case final error?) ...[
            Text(error,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
            TextButton(onPressed: _retry, child: const Text('Try again')),
          ],
          if (proposals != null) ...[
            ..._section('Received', 'No proposals received yet.',
                proposals.where((p) => !isSent(p))),
            const SizedBox(height: 24),
            ..._section(
                'Sent', 'No proposals sent yet.', proposals.where(isSent)),
          ],
        ],
      ),
    );
  }

  List<Widget> _section(
    String title,
    String emptyMessage,
    Iterable<Proposal> proposals,
  ) =>
      [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        if (proposals.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(emptyMessage),
          ),
        for (final proposal in proposals)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(proposal.participants.map((p) => p.item).join(' → ')),
            subtitle: Text(proposal.needsResponseFrom(widget.currentUserId)
                ? 'Pending: needs your answer'
                : statusLabel(proposal.status)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _open(proposal),
          ),
      ];
}
