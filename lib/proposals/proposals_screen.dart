import 'package:flutter/material.dart';

import 'proposal.dart';
import 'proposal_detail_screen.dart';
import 'proposal_repository.dart';
import 'proposal_widgets.dart';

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
            ErrorNotice(error),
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
        const SizedBox(height: 8),
        if (proposals.isEmpty)
          Card(
            margin: EdgeInsets.zero,
            child: ListTile(
              leading: const Icon(Icons.inbox_outlined),
              title: Text(emptyMessage),
            ),
          ),
        for (final proposal in proposals)
          _ProposalCard(
            proposal: proposal,
            needsAnswer: proposal.needsResponseFrom(widget.currentUserId),
            onTap: () => _open(proposal),
          ),
      ];
}

class _ProposalCard extends StatelessWidget {
  const _ProposalCard({
    required this.proposal,
    required this.needsAnswer,
    required this.onTap,
  });

  final Proposal proposal;
  final bool needsAnswer;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = statusStyle(theme.colorScheme, proposal.status,
        needsAnswer: needsAnswer);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 12,
                  children: [
                    Text(
                      proposal.participants.map((p) => p.item).join(' → '),
                      style: theme.textTheme.titleMedium,
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: style.background,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                          Icon(style.icon, size: 16, color: style.foreground),
                          Flexible(
                            child: Text(
                              needsAnswer
                                  ? 'Pending: needs your answer'
                                  : statusLabel(proposal.status),
                              style: theme.textTheme.labelLarge
                                  ?.copyWith(color: style.foreground),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right,
                  color: theme.colorScheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}
