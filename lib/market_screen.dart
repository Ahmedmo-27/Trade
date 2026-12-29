import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'brand_widgets.dart';
import 'drafts.dart';
import 'item_details.dart';
import 'listing.dart';
import 'listing_detail_screen.dart';
import 'listing_form_screen.dart';
import 'listing_store.dart';
import 'match_card.dart';
import 'proposals/proposal.dart';
import 'proposals/proposal_preview_screen.dart';
import 'proposals/proposal_repository.dart';

class MarketScreen extends ConsumerStatefulWidget {
  const MarketScreen({
    super.key,
    required this.store,
    required this.repository,
    required this.showMatches,
    this.pick = pickPhotos,
  });

  final Listings store;
  final ProposalRepository repository;
  final bool showMatches;
  final PickPhotos pick;

  @override
  ConsumerState<MarketScreen> createState() => _MarketScreenState();
}

class _MarketScreenState extends ConsumerState<MarketScreen> {
  bool busy = false;
  bool mineOnly = false;

  @override
  void initState() {
    super.initState();
    // Switching tabs shows the shared listings at once, then updates them.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !ref.read(listingsProvider(widget.store)).isLoading) {
        refresh();
      }
    });
  }

  Future<void> refresh() async {
    try {
      ref.invalidate(listingsProvider(widget.store));
      await ref.read(listingsProvider(widget.store).future);
    } catch (_) {
      // build shows a retry button.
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

  DraftsNotifier get drafts =>
      ref.read(draftsProvider(widget.store.userId).notifier);

  /// Opens the form for a new listing, or to edit [row] or finish a draft.
  Future<void> openForm([Listing? row]) async {
    final isDraft = row?.status == 'draft';
    final isNew = row == null || isDraft;
    final saved = await Navigator.of(context).push(MaterialPageRoute<bool>(
      builder: (_) => ListingFormScreen(
        listing: row,
        onSave: (draft) => isNew
            ? widget.store.publish(draft)
            : widget.store.edit(row, draft),
        onSaveDraft: isNew ? drafts.save : null,
        onUpload: widget.store.uploadPhoto,
        pick: widget.pick,
      ),
    ));
    if (!mounted) return;
    if (saved != null) {
      var message = !saved
          ? 'Draft saved on this phone'
          : isNew
              ? 'Listing published'
              : 'Listing updated';
      if (saved && isDraft) {
        try {
          await drafts.delete(row!.id);
        } catch (_) {
          message = 'Listing published, but its draft is still here. Delete it.';
        }
        if (!mounted) return;
      }
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
    // Also after Cancel: a save that timed out may still have reached the server.
    await refresh();
  }

  void openDetails(Listing row) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ListingDetailScreen(
        item: row.have,
        details: row.details,
        wants: row.wantSummary,
      ),
    ));
  }

  Future<bool> confirm(String title, String content, String action) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> confirmWithdraw(Listing row) async {
    final confirmed = await confirm(
        'Withdraw listing?',
        '${row.have} for ${row.want} will no longer be offered.',
        'Withdraw');
    if (!mounted || !confirmed) return;
    await change(() => widget.store.withdraw(row), 'Listing withdrawn');
  }

  Future<void> confirmDeleteDraft(Listing row) async {
    final confirmed = await confirm('Delete draft?',
        'It is only on this phone and cannot be recovered.', 'Delete');
    if (!mounted || !confirmed) return;
    var message = 'Draft deleted';
    try {
      await drafts.delete(row.id);
    } catch (_) {
      message = 'Could not delete the draft. Try again.';
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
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
        onPressed: openForm,
        icon: const Icon(Icons.add),
        label: const Text('New listing'),
      ),
      const SizedBox(height: 8),
      SegmentedButton<bool>(
        segments: const [
          ButtonSegment(value: false, label: Text('All')),
          ButtonSegment(value: true, label: Text('Mine')),
        ],
        selected: {mineOnly},
        onSelectionChanged: (value) => setState(() => mineOnly = value.single),
      ),
      DraftSection(
        userId: me,
        onOpen: openForm,
        onDelete: confirmDeleteDraft,
      ),
      if (visible.isEmpty)
        const EmptyState(
          icon: Icons.inventory_2_outlined,
          title: 'No listings yet',
          message: 'Tap New listing to offer something you own.',
        ),
      for (final row in visible)
        Card(
          child: ListTile(
            onTap: () => openDetails(row),
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox.square(
                dimension: 56,
                child: ItemPhoto(
                  photo: row.details.photos.firstOrNull,
                  category: row.details.category,
                ),
              ),
            ),
            title: Text('${row.have} for ${row.want}'),
            subtitle: Text([
              if (row.details.summary.isNotEmpty) row.details.summary,
              row.owner == me ? 'Your listing · ${row.status}' : 'Available',
            ].join('\n')),
            trailing: row.owner == me && row.status == 'active'
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Edit',
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () => openForm(row),
                      ),
                      IconButton(
                        tooltip: 'Withdraw',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => confirmWithdraw(row),
                      ),
                    ],
                  )
                : null,
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(listingsProvider(widget.store));
    // A refresh keeps the loaded rows on screen, but a retry shows progress.
    if (data.isLoading && (data.hasError || !data.hasValue)) {
      return const Center(child: CircularProgressIndicator());
    }
    if (data.hasError) {
      return EmptyState(
        icon: Icons.cloud_off_outlined,
        title: 'Could not load listings',
        message: 'Check your connection and try again.',
        action: FilledButton.icon(
          onPressed: refresh,
          icon: const Icon(Icons.refresh),
          label: const Text('Try again'),
        ),
      );
    }
    final rows = data.requireValue;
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
  }
}
