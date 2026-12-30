import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../community.dart';
import 'proposal.dart';
import 'proposal_detail_screen.dart';
import 'proposal_repository.dart';
import 'proposal_widgets.dart';

/// Sent and received proposals. The app shell provides the Scaffold.
class ProposalsScreen extends ConsumerStatefulWidget {
  const ProposalsScreen({
    super.key,
    required this.currentUserId,
    required this.repository,
    this.community,
  });

  final String currentUserId;
  final ProposalRepository repository;

  /// Null hides the chat.
  final Community? community;

  @override
  ConsumerState<ProposalsScreen> createState() => _ProposalsScreenState();
}

class _ProposalsScreenState extends ConsumerState<ProposalsScreen> {
  Future<void> _load() async {
    try {
      ref.invalidate(proposalsProvider(widget.repository));
      await ref.read(proposalsProvider(widget.repository).future);
    } catch (_) {
      // build shows the error.
    }
  }

  Future<void> _open(Proposal proposal) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProposalDetailScreen(
          proposal: proposal,
          currentUserId: widget.currentUserId,
          repository: widget.repository,
          community: widget.community,
        ),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final inbox = ref.watch(proposalsProvider(widget.repository));
    // After a failed refresh this is still the last list that loaded.
    final proposals = inbox.value;
    if (proposals == null && inbox.isLoading) {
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
          if (inbox.error case final error? when !inbox.isLoading) ...[
            ErrorNotice(proposalErrorMessage(error)),
            TextButton(onPressed: _load, child: const Text('Try again')),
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
            currentUserId: widget.currentUserId,
            needsAnswer: proposal.needsResponseFrom(widget.currentUserId),
            onTap: () => _open(proposal),
          ),
      ];
}

class _ProposalCard extends StatelessWidget {
  const _ProposalCard({
    required this.proposal,
    required this.currentUserId,
    required this.needsAnswer,
    required this.onTap,
  });

  final Proposal proposal;
  final String currentUserId;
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
                    if (proposal.cash > 0)
                      Text(cashLabel(proposal, currentUserId)),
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
                                  : statusLabel(proposal),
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
