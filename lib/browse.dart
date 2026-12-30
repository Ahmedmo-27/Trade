import 'package:flutter/material.dart';

import 'brand_widgets.dart';
import 'item_details.dart';
import 'listing.dart';

/// For example "2 days ago".
String listedAgo(DateTime listed, DateTime now) {
  final age = now.difference(listed);
  String ago(int count, String unit) =>
      '$count $unit${count == 1 ? '' : 's'} ago';
  if (age.inHours < 1) return 'Just now';
  if (age.inDays < 1) return ago(age.inHours, 'hour');
  if (age.inDays < 30) return ago(age.inDays, 'day');
  if (age.inDays < 365) return ago(age.inDays ~/ 30, 'month');
  return ago(age.inDays ~/ 365, 'year');
}

/// How many listings a sideways row shows before See all.
const _rowLength = 10;

class ListingFilters {
  const ListingFilters({this.condition, this.area, this.wantsMine = false});

  final ItemCondition? condition;
  final String? area;

  /// Only listings whose owner wants something I have.
  final bool wantsMine;

  int get count =>
      [condition != null, area != null, wantsMine].where((on) => on).length;
}

/// The marketplace: categories and new listings, or the results of a search.
class BrowseView extends StatefulWidget {
  const BrowseView({
    super.key,
    required this.rows,
    required this.userId,
    required this.onOpen,
    required this.onRefresh,
    this.heart,
  });

  /// Newest first.
  final List<Listing> rows;
  final String userId;
  final ValueChanged<Listing> onOpen;
  final RefreshCallback onRefresh;

  /// The save button for a listing, or null to leave it out.
  final Widget? Function(Listing row)? heart;

  @override
  State<BrowseView> createState() => _BrowseViewState();
}

class _BrowseViewState extends State<BrowseView> {
  final search = TextEditingController();
  String? group;
  String? category;
  var filters = const ListingFilters();
  bool seeAll = false;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  String get query => search.text.trim();

  bool get showsResults =>
      seeAll || group != null || query.isNotEmpty || filters.count > 0;

  List<Listing> get active => searchListings(widget.rows);

  List<Listing> get mine =>
      active.where((row) => row.owner == widget.userId).toList();

  void goHome() => setState(() {
        search.clear();
        group = null;
        category = null;
        filters = const ListingFilters();
        seeAll = false;
      });

  /// Null is everything.
  void openGroup(String? name) => setState(() {
        group = name;
        category = null;
        seeAll = true;
      });

  Future<void> openFilters() async {
    FocusScope.of(context).unfocus();
    final areas = listedPlaces(active.reversed.map((row) => row.details.area));
    final chosen = await showModalBottomSheet<ListingFilters>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _FilterSheet(
          filters: filters, areas: areas, hasListing: mine.isNotEmpty),
    );
    if (mounted && chosen != null) setState(() => filters = chosen);
  }

  Widget searchBar() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: search,
                textInputAction: TextInputAction.search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'What are you looking for?',
                  isDense: true,
                  filled: true,
                  fillColor:
                      Theme.of(context).colorScheme.surfaceContainerLowest,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16)),
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(search.clear),
                        ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Filters',
              icon: Badge(
                isLabelVisible: filters.count > 0,
                label: Text('${filters.count}'),
                child: const Icon(Icons.tune),
              ),
              onPressed: openFilters,
            ),
          ],
        ),
      );

  double textHeight(double height) =>
      MediaQuery.textScalerOf(context).scale(14) / 14 * height;

  /// The photo takes what the text leaves.
  double get cardHeight => 150 + textHeight(104);

  Widget card(Listing row) => ListingCard(
        listing: row,
        isMine: row.owner == widget.userId,
        onTap: () => widget.onOpen(row),
        heart: widget.heart?.call(row),
      );

  Widget groupTile(String name, IconData icon) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openGroup(name),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 4,
            children: [
              Icon(icon, size: 28, color: theme.colorScheme.primary),
              Text(name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }

  Widget section(String title, List<Listing> rows, String? group) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(title,
                      style: Theme.of(context).textTheme.titleLarge),
                ),
                TextButton(
                  onPressed: () => openGroup(group),
                  child: Text('See all', semanticsLabel: 'See all, $title'),
                ),
              ],
            ),
          ),
          SizedBox(
            height: cardHeight,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: rows.length > _rowLength ? _rowLength : rows.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, index) =>
                  SizedBox(width: 172, child: card(rows[index])),
            ),
          ),
        ],
      );

  List<Widget> home() {
    final rows = active;
    final sections = [
      if (rows.isNotEmpty) ('Newly listed', rows, null),
      // Until then, Newly listed already shows every listing.
      if (rows.length > _rowLength)
        for (final name in itemGroups.keys)
          if (searchListings(rows, group: name) case final found
              when found.isNotEmpty)
            (name, found, name),
    ];
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        sliver: SliverGrid(
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 104,
            mainAxisExtent: 52 + textHeight(36),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
          ),
          delegate: SliverChildListDelegate([
            for (final MapEntry(:key, :value) in itemGroups.entries)
              groupTile(key, value),
          ]),
        ),
      ),
      if (rows.isEmpty)
        const SliverToBoxAdapter(
          child: EmptyState(
            icon: Icons.inventory_2_outlined,
            title: 'No listings yet',
            message: 'Tap New listing to offer something you own.',
          ),
        ),
      SliverList.builder(
        itemCount: sections.length,
        itemBuilder: (_, index) {
          final (title, rows, group) = sections[index];
          return section(title, rows, group);
        },
      ),
    ];
  }

  List<Widget> results() {
    final found = searchListings(
      widget.rows,
      query: query,
      group: group,
      category: category,
      condition: filters.condition,
      area: filters.area,
      wantedFrom: filters.wantsMine ? mine : null,
    );
    final narrowed = query.isNotEmpty || filters.count > 0;
    return [
      SliverToBoxAdapter(
        child: Row(
          children: [
            IconButton(
              tooltip: 'Back to all categories',
              icon: const Icon(Icons.arrow_back),
              onPressed: goHome,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(category ?? group ?? 'All listings',
                      style: Theme.of(context).textTheme.titleLarge),
                  Text(
                      '${found.length} listing${found.length == 1 ? '' : 's'}'),
                ],
              ),
            ),
          ],
        ),
      ),
      SliverToBoxAdapter(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            spacing: 8,
            children: [
              if (group == null)
                for (final name in itemGroups.keys)
                  ActionChip(
                      label: Text(name), onPressed: () => openGroup(name))
              else ...[
                ChoiceChip(
                  label: const Text('All'),
                  selected: category == null,
                  onSelected: (_) => setState(() => category = null),
                ),
                for (final MapEntry(:key, :value) in itemCategories.entries)
                  if (value.group == group)
                    ChoiceChip(
                      label: Text(key),
                      selected: category == key,
                      onSelected: (_) => setState(() => category = key),
                    ),
              ],
            ],
          ),
        ),
      ),
      if (found.isEmpty)
        SliverToBoxAdapter(
          child: EmptyState(
            icon: Icons.search_off,
            title: narrowed ? 'No results' : 'Nothing here yet',
            message: narrowed
                ? 'Try other words or fewer filters.'
                : 'Be the first to list something here.',
            action: narrowed
                ? FilledButton(
                    onPressed: () => setState(() {
                      search.clear();
                      filters = const ListingFilters();
                      // Stays on the results instead of jumping home.
                      seeAll = true;
                    }),
                    child: const Text('Clear filters'),
                  )
                : null,
          ),
        )
      else
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 240,
              mainAxisExtent: cardHeight,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
            ),
            itemCount: found.length,
            itemBuilder: (_, index) => card(found[index]),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !showsResults,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) goHome();
        },
        child: Column(
          children: [
            searchBar(),
            Expanded(
              child: RefreshIndicator(
                onRefresh: widget.onRefresh,
                child: CustomScrollView(
                  // Each category starts at the top.
                  key: ValueKey((showsResults, group, category)),
                  physics: const AlwaysScrollableScrollPhysics(),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    ...showsResults ? results() : home(),
                    // Room for the New listing button.
                    const SliverToBoxAdapter(child: SizedBox(height: 88)),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
}

/// What the owner wants stands where a shop would show the price.
class ListingCard extends StatelessWidget {
  const ListingCard({
    super.key,
    required this.listing,
    required this.isMine,
    required this.onTap,
    this.heart,
  });

  final Listing listing;
  final bool isMine;
  final VoidCallback onTap;
  final Widget? heart;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final details = listing.details;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ItemPhoto(
                    photo: details.photos.firstOrNull,
                    category: details.category,
                    cacheWidth: 600,
                  ),
                  if (heart case final heart?)
                    Positioned(right: 4, top: 4, child: heart),
                  if (isMine)
                    Positioned(
                      left: 8,
                      top: 8,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.primary,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          child: Text('Your listing',
                              style: text.bodySmall
                                  ?.copyWith(color: colors.onPrimary)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(listing.have,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleSmall),
                  Text('Wants: ${listing.wantSummary}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(
                          color: colors.primary, fontWeight: FontWeight.w700)),
                  for (final (line, maxLines) in [
                    (details.places ?? '', 2),
                    (
                      [
                        details.condition?.label,
                        if (listing.createdAt case final listed?)
                          listedAgo(listed, DateTime.now()),
                      ].nonNulls.join(' · '),
                      1
                    ),
                  ])
                    if (line.isNotEmpty)
                      Text(line,
                          maxLines: maxLines,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall
                              ?.copyWith(color: colors.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({
    required this.filters,
    required this.areas,
    required this.hasListing,
  });

  final ListingFilters filters;
  final List<String> areas;
  final bool hasListing;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late ItemCondition? condition = widget.filters.condition;
  late String? area = widget.filters.area;
  late bool wantsMine = widget.filters.wantsMine;

  Widget choices<T>(String label, T? value, Map<T?, String> options,
          ValueChanged<T?> onChanged) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(label, style: Theme.of(context).textTheme.titleMedium),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final MapEntry(key: option, value: name) in options.entries)
                ChoiceChip(
                  label: Text(name),
                  selected: option == value,
                  onSelected: (_) => setState(() => onChanged(option)),
                ),
            ],
          ),
        ],
      );

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [
            Text('Filters', style: Theme.of(context).textTheme.titleLarge),
            choices<ItemCondition>(
              'Condition',
              condition,
              {
                null: 'Any',
                for (final value in ItemCondition.values.reversed)
                  value: value.label,
              },
              (value) => condition = value,
            ),
            choices<String>(
              'Area',
              area,
              {
                null: 'Anywhere',
                for (final value in widget.areas) value: value,
              },
              (value) => area = value,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Wants something I have'),
              subtitle: widget.hasListing
                  ? null
                  : const Text('Publish a listing first to use this.'),
              value: wantsMine,
              onChanged: widget.hasListing || wantsMine
                  ? (value) => setState(() => wantsMine = value)
                  : null,
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                context,
                ListingFilters(
                    condition: condition, area: area, wantsMine: wantsMine),
              ),
              child: const Text('Show results'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, const ListingFilters()),
              child: const Text('Reset'),
            ),
          ],
        ),
      );
}
