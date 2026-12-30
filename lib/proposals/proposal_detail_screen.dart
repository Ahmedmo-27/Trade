import 'package:flutter/material.dart';

import '../chat_screen.dart';
import '../community.dart';
import '../safety.dart';
import '../trader.dart';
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
    this.community,
  });

  final Proposal proposal;
  final String currentUserId;
  final ProposalRepository repository;

  /// Null hides the chat and the traders' profiles.
  final Community? community;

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

  Future<void> _accept() => _withContact(() => _respond(true));

  Future<void> _requestCash() async {
    final form = GlobalKey<FormState>();
    var cash = 0;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ask for extra cash'),
        scrollable: true,
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              Text(
                  '${_proposal.cash > 0 ? 'They offered ${_proposal.cash} EGP. '
                      'Enter the new total. ' : ''}'
                  'You accept the trade at this amount, and they can accept or '
                  'decline. You can ask once.'),
              CashField(
                label: 'Total cash',
                autofocus: true,
                onChanged: (value) => cash = value,
                validator: (_) => cash > _proposal.cash
                    ? null
                    : 'Enter more than ${_proposal.cash} EGP',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.of(context).pop(true);
              }
            },
            child: const Text('Send request'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _withContact(() => _save(
          () => widget.repository.requestCash(_proposal.id, cash),
          'You asked for $cash EGP.',
        ));
  }

  /// Runs [answer] once the user has contact details to share.
  Future<void> _withContact(Future<void> Function() answer) async {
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
    if (ready) await answer();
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
    final item = [
      trade[(me - 1) % trade.length].item,
      if (_proposal.cash > 0 && _proposal.creatorId != widget.currentUserId)
        '${_proposal.cash} EGP',
    ].join(' and ');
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
        'Marked as done.');
  }

  /// Until the real name is known.
  String _nameOf(String userId) {
    final trade = _proposal.participants;
    final index = trade.indexWhere((p) => p.userId == userId);
    return trade[index].name ?? 'Trader ${index + 1}';
  }

  Future<void> _openChat(Community community) async {
    final trade = _proposal.participants;
    final markDone = await Navigator.of(context).push(MaterialPageRoute<bool>(
      builder: (chat) => ChatScreen(
        community: community,
        proposalId: _proposal.id,
        nameOf: _nameOf,
        readOnly: switch (_proposal.status) {
          ProposalStatus.pending || ProposalStatus.agreed => null,
          _ => 'This proposal is closed, so the chat is too.',
        },
        actions: [
          if (_needsReceipt)
            TextButton(
              onPressed: () => Navigator.of(chat).pop(true),
              child: const Text('Mark as done'),
            ),
          SafetyMenu(
            community: community,
            subjects: [
              for (final trader in trade)
                if (trader.userId != widget.currentUserId)
                  (
                    userId: trader.userId,
                    name: _nameOf(trader.userId),
                    label: 'Owner of ${trader.item}',
                    listingId: null,
                    proposalId: _proposal.id,
                  ),
            ],
            onBlocked: () => Navigator.of(chat).pop(),
          ),
        ],
      ),
    ));
    if (!mounted) return;
    if (markDone == true) return _confirmReceived();
    // Someone may have answered meanwhile, and a block closes the proposal.
    try {
      final proposals = await widget.repository.list();
      final updated = proposals.firstWhere((p) => p.id == _proposal.id);
      if (mounted && !_busy) setState(() => _proposal = updated);
    } catch (_) {
      // Any answer is checked by the database, so an old screen is safe.
    }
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
    final trade = _proposal.participants;
    final done = trade.where((p) => p.receivedAt != null).length;
    final reason = _proposal.statusReason ??
        (_proposal.isCompleted
            ? 'Everyone has their item.'
            : agreed
                ? '$done of ${trade.length} done. ${_needsReceipt ? 'Swap the '
                    'items, then mark your side as done.' : 'Waiting for the '
                    'others.'}'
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
          if (_proposal.cash > 0) ...[
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.payments_outlined),
                title: Text(cashLabel(_proposal, widget.currentUserId)),
                subtitle: _proposal.cashRequested
                    ? Text(_proposal.creatorId == widget.currentUserId
                        ? 'The other trader asked for this amount.'
                        : 'You asked for this amount.')
                    : null,
              ),
            ),
            const SizedBox(height: 16),
          ],
          TransferList(
            participants: _proposal.participants,
            currentUserId: widget.currentUserId,
            status: _proposal.status,
            community: widget.community,
          ),
          if (widget.community case final community?) ...[
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _openChat(community),
              icon: const Icon(Icons.chat_bubble_outline),
              label: const Text('Chat'),
            ),
            for (final trader in trade)
              if (trader.userId != widget.currentUserId) ...[
                const SizedBox(height: 8),
                TraderTile(
                  community: community,
                  userId: trader.userId,
                  fallback: _nameOf(trader.userId),
                ),
              ],
          ],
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
                  if (_proposal.canRequestCash(widget.currentUserId))
                    OutlinedButton(
                      onPressed: _busy ? null : _requestCash,
                      child: const Text('Ask for cash'),
                    ),
                  OutlinedButton(
                    onPressed: _busy ? null : _confirmDecline,
                    child: const Text('Decline'),
                  ),
                ] else if (_canAct)
                  FilledButton(
                    onPressed: _busy ? null : _confirmReceived,
                    child: const Text('Mark as done'),
                  ),
              ],
            )
          : null,
    );
  }
}

String statusLabel(Proposal proposal) => switch (proposal.status) {
      ProposalStatus.pending => 'Pending',
      ProposalStatus.agreed => proposal.isCompleted ? 'Done' : 'Agreed',
      ProposalStatus.declined => 'Declined',
      ProposalStatus.expired => 'Expired',
    };
