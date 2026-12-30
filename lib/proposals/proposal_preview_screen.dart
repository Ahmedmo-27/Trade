import 'package:flutter/material.dart';

import '../community.dart';
import '../trader.dart';
import 'proposal.dart';
import 'proposal_detail_screen.dart';
import 'proposal_repository.dart';
import 'proposal_widgets.dart';
import 'trader_contacts.dart';
import 'transfer_list.dart';

/// Shows a match before it is proposed. Open it from a match result (KAN-46).
class ProposalPreviewScreen extends StatefulWidget {
  const ProposalPreviewScreen({
    super.key,
    required this.participants,
    required this.currentUserId,
    required this.repository,
    this.community,
  });

  /// In trade order.
  final List<TradeParticipant> participants;
  final String currentUserId;
  final ProposalRepository repository;

  /// Null hides the chat and the traders' profiles.
  final Community? community;

  @override
  State<ProposalPreviewScreen> createState() => _ProposalPreviewScreenState();
}

class _ProposalPreviewScreenState extends State<ProposalPreviewScreen> {
  bool _sending = false;
  int _cash = 0;
  String? _error;

  Future<void> _confirm() async {
    // Two taps can arrive before the disabled button is drawn.
    if (_sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    final Proposal proposal;
    try {
      final ready =
          await ensureContact(context, widget.repository, widget.currentUserId);
      if (!mounted) return;
      if (!ready) {
        setState(() => _sending = false);
        return;
      }
      proposal = await widget.repository.create(
        [for (final p in widget.participants) p.listingId],
        [for (final p in widget.participants) p.listingVersion],
        cash: _cash,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = proposalErrorMessage(error);
      });
      return;
    }
    if (!mounted) return;
    // Another trader may have proposed this first, so the detail screen
    // decides whether this user still has to answer.
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => ProposalDetailScreen(
          proposal: proposal,
          currentUserId: widget.currentUserId,
          repository: widget.repository,
          community: widget.community,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Review trade')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TransferList(
            participants: widget.participants,
            currentUserId: widget.currentUserId,
            community: widget.community,
          ),
          if (widget.community case final community?)
            for (final (index, trader) in widget.participants.indexed)
              if (trader.userId != widget.currentUserId) ...[
                const SizedBox(height: 8),
                TraderTile(
                  community: community,
                  userId: trader.userId,
                  fallback: trader.name ?? 'Trader ${index + 1}',
                ),
              ],
          const SizedBox(height: 16),
          if (widget.participants.length == 2) ...[
            CashField(
              label: 'Add cash to your offer (optional)',
              enabled: !_sending,
              onChanged: (value) => _cash = value,
            ),
            const SizedBox(height: 16),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, color: colors.onSurfaceVariant),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Confirming accepts the trade for you. '
                  'It goes ahead once everyone else accepts.',
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: ActionBar(
        error: _error,
        actions: [
          FilledButton(
            onPressed: _sending ? null : _confirm,
            child: Text(_sending ? 'Sending…' : 'Confirm'),
          ),
          TextButton(
            onPressed: _sending ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }
}
