import 'package:flutter/material.dart';

import 'brand_widgets.dart';
import 'listing.dart';
import 'listing_store.dart';
import 'match_card.dart';
import 'proposals/proposal.dart';
import 'proposals/proposal_preview_screen.dart';
import 'proposals/proposal_repository.dart';

class MarketScreen extends StatefulWidget {
  const MarketScreen({
    super.key,
    required this.store,
    required this.repository,
    required this.showMatches,
  });

  final Listings store;
  final ProposalRepository repository;
  final bool showMatches;

  @override
  State<MarketScreen> createState() => _MarketScreenState();
}

class _MarketScreenState extends State<MarketScreen> {
  late Future<List<Listing>> data = widget.store.load();
  bool busy = false;
  bool mineOnly = false;

  Future<void> refresh() async {
    final next = widget.store.load();
    setState(() {
      data = next;
    });
    try {
      await data;
    } catch (_) {
      // The FutureBuilder displays a retry button.
    }
  }

  Future<void> change(Future<void> Function() save, String success) async {
    if (busy) return;
    setState(() => busy = true);
    var message = success;
    try {
      await save();
    } catch (_) {
      message = 'Could not save. Check the listing and your connection.';
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    await refresh();
    if (mounted) setState(() => busy = false);
  }

  Future<void> create() async {
    final pair = await showDialog<(String, String)>(
      context: context,
      builder: (_) => const ListingDialog(),
    );
    if (!mounted || pair == null) return;
    await change(() => widget.store.publish(pair.$1, pair.$2), 'Listing published');
  }

  Future<void> preview(List<TradeParticipant> trade) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ProposalPreviewScreen(
        participants: trade,
        currentUserId: widget.store.userId,
        repository: widget.repository,
      ),
    ));
    if (mounted) await refresh();
  }

  Widget matches(List<Listing> rows) {
    final trades = findTrades(rows, widget.store.userId);
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: trades.isEmpty ? 1 : trades.length,
      itemBuilder: (context, index) {
        if (trades.isEmpty) {
          return const EmptyState(
            icon: Icons.swap_horiz,
            title: 'No matches yet',
            message: 'Publish a listing or pull down to refresh.',
          );
        }
        final trade = trades[index];
        return MatchCard(
          trade: trade,
          currentUserId: widget.store.userId,
          onReview: () => preview(trade),
        );
      },
    );
  }

  List<Widget> listings(List<Listing> rows) {
    final me = widget.store.userId;
    final visible = rows.where((row) =>
        mineOnly ? row.owner == me : row.status == 'active');
    return [
      FilledButton.icon(
        onPressed: create,
        icon: const Icon(Icons.add),
        label: const Text('New listing'),
      ),
      SwitchListTile(
        title: const Text('My listings'),
        value: mineOnly,
        onChanged: (value) => setState(() => mineOnly = value),
      ),
      if (visible.isEmpty) const Center(child: Text('No listings yet.')),
      for (final row in visible)
        Card(
          child: ListTile(
            title: Text('${row.have} for ${row.want}'),
            subtitle: Text(row.owner == me ? 'Your listing · ${row.status}' : 'Available'),
            trailing: row.owner == me && row.status == 'active'
                ? TextButton(
                    onPressed: () => change(
                      () => widget.store.withdraw(row),
                      'Listing withdrawn',
                    ),
                    child: const Text('Withdraw'),
                  )
                : null,
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Listing>>(
        future: data,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: OutlinedButton(
              onPressed: refresh,
              child: const Text('Could not load listings. Retry'),
            ));
          }
          final rows = snapshot.requireData;
          return AbsorbPointer(
            absorbing: busy,
            child: RefreshIndicator(
              onRefresh: refresh,
              child: widget.showMatches
                  ? matches(rows)
                  : ListView(
                      padding: const EdgeInsets.all(16),
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        if (busy) const LinearProgressIndicator(),
                        ...listings(rows),
                      ],
                    ),
            ),
          );
        },
      );
}

class ListingDialog extends StatefulWidget {
  const ListingDialog({super.key});

  @override
  State<ListingDialog> createState() => _ListingDialogState();
}

class _ListingDialogState extends State<ListingDialog> {
  final form = GlobalKey<FormState>();
  String have = '';
  String want = '';

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('New listing'),
        scrollable: true,
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                decoration: const InputDecoration(labelText: 'I have'),
                maxLength: 80,
                onChanged: (value) => have = value.trim(),
                validator: (_) => have.isEmpty ? 'Enter your item' : null,
              ),
              TextFormField(
                decoration: const InputDecoration(labelText: 'I want'),
                maxLength: 80,
                onChanged: (value) => want = value.trim(),
                validator: (_) {
                  if (want.isEmpty) return 'Enter the item you want';
                  return itemKey(have) == itemKey(want) ? 'Choose a different item' : null;
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(context, (have, want));
            },
            child: const Text('Publish'),
          ),
        ],
      );
}
