import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'brand_widgets.dart';
import 'browse.dart';
import 'community.dart';
import 'drafts.dart';
import 'favorites.dart';
import 'item_details.dart';
import 'listing.dart';
import 'listing_detail_screen.dart';
import 'listing_form_screen.dart';
import 'listing_store.dart';
import 'login.dart';
import 'match_card.dart';
import 'proposals/proposal.dart';
import 'proposals/proposal_preview_screen.dart';
import 'proposals/proposal_repository.dart';
import 'safety.dart';
import 'trader.dart';

enum _Show { all, saved, mine }

class MarketScreen extends ConsumerStatefulWidget {
  const MarketScreen({
    super.key,
    required this.store,
    required this.repository,
    required this.showMatches,
    this.community,
    this.area = '',
    this.places = const [],
    this.pick = pickPhotos,
  });

  final Listings store;
  final ProposalRepository repository;
  final bool showMatches;

  /// Null hides saving, reporting, blocking and chat.
  final Community? community;

  /// The location and the places to meet from the user's profile.
  final String area;
  final List<String> places;
  final PickPhotos pick;

  @override
  ConsumerState<MarketScreen> createState() => _MarketScreenState();
}

class _MarketScreenState extends ConsumerState<MarketScreen> {
  bool busy = false;
  var show = _Show.all;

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
      if (widget.community case final community?) {
        ref.invalidate(favoritesProvider(community));
      }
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
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    await refresh();
    if (mounted) setState(() => busy = false);
  }

  bool get isGuest => widget.store.userId.isEmpty;

  DraftsNotifier get drafts =>
      ref.read(draftsProvider(widget.store.userId).notifier);

  /// Opens the form for a new listing, or to edit [row] or finish a draft.
  Future<void> openForm([Listing? row]) async {
    if (isGuest) return openLogin(context, 'Sign in to post an item.');
    final isDraft = row?.status == 'draft';
    final isNew = row == null || isDraft;
    final active = searchListings(
        ref.read(listingsProvider(widget.store)).value ?? const []);
    final areas = listedPlaces([
      for (final row in active.reversed) ...[
        row.details.area,
        row.details.destination,
      ],
      if (widget.area.isNotEmpty) widget.area,
      ...widget.places,
    ]);
    final saved = await Navigator.of(context).push(MaterialPageRoute<bool>(
      builder: (_) => ListingFormScreen(
        listing: row,
        area: widget.area,
        areas: areas,
        onSave: (draft) =>
            isNew ? widget.store.publish(draft) : widget.store.edit(row, draft),
        onSaveDraft: isNew ? drafts.save : null,
        onUpload: widget.store.uploadPhoto,
        pick: widget.pick,
      ),
    ));
    if (!mounted) return;
    if (saved != null) {
      // Drafts are only listed there.
      if (!saved) setState(() => show = _Show.mine);
      var message = !saved
          ? 'Draft saved on this phone'
          : isNew
              ? 'Listing published'
              : 'Listing updated';
      if (saved && isDraft) {
        try {
          await drafts.delete(row!.id);
        } catch (_) {
          message =
              'Listing published, but its draft is still here. Delete it.';
        }
        if (!mounted) return;
      }
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
    // Also after Cancel: a save that timed out may still have reached the server.
    await refresh();
  }

  /// Null for the user's own listings.
  Widget? heart(Listing row) => switch (widget.community) {
        final community? when row.owner != widget.store.userId =>
          HeartButton(community: community, listingId: row.id),
        _ => null,
      };

  void openDetails(Listing row) {
    final community = widget.community;
    final canAct = !isGuest && row.owner != widget.store.userId;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ListingDetailScreen(
        item: row.have,
        details: row.details,
        wants: row.wantSummary,
        owner: community != null && canAct
            ? TraderTile(
                community: community,
                userId: row.owner,
                fallback: 'Trader',
                onOpen: openDetails,
              )
            : null,
        onOffer: row.owner == widget.store.userId || row.status != 'active'
            ? null
            : () => offer(row.id),
        actions: [
          if (heart(row) case final heart?) heart,
          if (community != null && canAct)
            SafetyMenu(
              community: community,
              subjects: [
                (
                  userId: row.owner,
                  name: 'this trader',
                  label: 'Owner of ${row.have}',
                  listingId: row.id,
                  proposalId: null,
                ),
              ],
              onBlocked: () {
                // The owner's profile may be open underneath too.
                Navigator.of(context).popUntil((route) => route.isFirst);
                refresh();
              },
            ),
        ],
      ),
    ));
  }

  /// Lets the user pick one of their items to offer for listing [id].
  Future<void> offer(String id) async {
    if (isGuest) return openLogin(context, 'Sign in to offer a trade.');
    // The rows may have been refreshed since the listing was opened.
    final rows = searchListings(
        ref.read(listingsProvider(widget.store)).value ?? const []);
    final target = rows.where((row) => row.id == id).firstOrNull;
    if (target == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('This listing is no longer available.')));
      return;
    }
    bool wanted(Listing row) => transfersFrom(row, [target]).isNotEmpty;
    final mine = rows.where((row) => row.owner == widget.store.userId);
    final chosen = await showModalBottomSheet<Listing>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheet) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          ListTile(
            title: Text('What will you give for ${target.have}?',
                style: Theme.of(sheet).textTheme.titleLarge),
            subtitle: Text('The owner wants: ${target.wantSummary}'),
          ),
          for (final row in [
            ...mine.where(wanted),
            ...mine.where((row) => !wanted(row)),
          ])
            ListTile(
              leading: thumbnail(row),
              title: Text(row.have),
              subtitle:
                  Text(wanted(row) ? 'What they want' : row.details.summary),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pop(sheet, row),
            ),
          ListTile(
            leading:
                const SizedBox.square(dimension: 56, child: Icon(Icons.add)),
            title: Text(mine.isEmpty
                ? 'List an item to offer it'
                : 'List another item'),
            onTap: () {
              Navigator.pop(sheet);
              openForm();
            },
          ),
        ],
      ),
    );
    if (!mounted || chosen == null) return;
    await preview([chosen.participant, target.participant]);
  }

  Widget thumbnail(Listing row) => ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox.square(
          dimension: 56,
          child: ItemPhoto(
            photo: row.details.photos.firstOrNull,
            category: row.details.category,
            cacheWidth: 200,
          ),
        ),
      );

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
    final confirmed = await confirm('Withdraw listing?',
        '${row.have} for ${row.want} will no longer be offered.', 'Withdraw');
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
        community: widget.community,
      ),
    ));
    if (mounted) await refresh();
  }

  Widget matches(List<Listing> rows) {
    final trades = findTrades(rows, widget.store.userId,
        myPlaces: [widget.area, ...widget.places]);
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: trades.isEmpty ? 1 : trades.length,
      itemBuilder: (context, index) {
        if (trades.isEmpty) {
          return const EmptyState(
            icon: Icons.swap_horiz,
            title: 'No matches yet',
            message: 'Matches need a place in common. Publish a listing, or '
                'add places you are willing to go in Account.',
          );
        }
        final trade = trades[index];
        return MatchCard(
          trade: trade,
          community: widget.community,
          currentUserId: widget.store.userId,
          onReview: () => preview(trade),
        );
      },
    );
  }

  Widget savedListings(List<Listing> rows, Community community) {
    final saved = ref.watch(favoritesProvider(community));
    final ids = saved.value ?? const {};
    // Withdrawn and traded listings are not in rows, except the user's own.
    final visible = searchListings(rows).where((row) => ids.contains(row.id));
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        if (visible.isEmpty)
          if (saved.isLoading)
            const LinearProgressIndicator()
          else if (saved.hasError)
            const EmptyState(
              icon: Icons.cloud_off_outlined,
              title: 'Could not load saved items',
              message: 'Check your connection and pull down to try again.',
            )
          else
            const EmptyState(
              icon: Icons.favorite_border,
              title: 'Nothing saved',
              message: 'Tap the heart on an item to find it here.',
            ),
        for (final row in visible)
          Card(
            child: ListTile(
              onTap: () => openDetails(row),
              leading: thumbnail(row),
              title: Text(row.have),
              subtitle: Text('Wants: ${row.wantSummary}'),
              trailing: heart(row),
            ),
          ),
      ],
    );
  }

  /// The signed-in user's own listings, whatever their status, and drafts.
  Widget myListings(List<Listing> rows) {
    final me = widget.store.userId;
    final visible = rows.where((row) => row.owner == me);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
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
              leading: thumbnail(row),
              title: Text('${row.have} for ${row.want}'),
              subtitle: Text([
                if (row.details.summary.isNotEmpty) row.details.summary,
                'Your listing · ${row.status}',
              ].join('\n')),
              trailing: row.status == 'active'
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
      ],
    );
  }

  Widget marketplace(List<Listing> rows) => Stack(
        children: [
          Column(
            children: [
              if (busy) const LinearProgressIndicator(),
              if (!isGuest)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<_Show>(
                      segments: [
                        const ButtonSegment(
                            value: _Show.all, label: Text('All')),
                        if (widget.community != null)
                          const ButtonSegment(
                              value: _Show.saved, label: Text('Saved')),
                        const ButtonSegment(
                            value: _Show.mine, label: Text('Mine')),
                      ],
                      selected: {show},
                      onSelectionChanged: (value) =>
                          setState(() => show = value.single),
                    ),
                  ),
                ),
              Expanded(
                // Nothing scrolls under the app bar here, so it must not tint.
                child: NotificationListener<Notification>(
                  onNotification: (notification) =>
                      notification is ScrollNotification ||
                      notification is ScrollMetricsNotification,
                  child: switch ((show, widget.community)) {
                    (_Show.mine, _) => RefreshIndicator(
                        onRefresh: refresh, child: myListings(rows)),
                    (_Show.saved, final community?) => RefreshIndicator(
                        onRefresh: refresh,
                        child: savedListings(rows, community)),
                    _ => BrowseView(
                        rows: rows,
                        userId: widget.store.userId,
                        onOpen: openDetails,
                        onRefresh: refresh,
                        heart: heart,
                      ),
                  },
                ),
              ),
            ],
          ),
          Positioned(
            right: 16,
            bottom: 16,
            child: FloatingActionButton.extended(
              onPressed: openForm,
              icon: const Icon(Icons.add),
              label: const Text('New listing'),
            ),
          ),
        ],
      );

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
      child: widget.showMatches
          ? RefreshIndicator(onRefresh: refresh, child: matches(rows))
          : marketplace(rows),
    );
  }
}
