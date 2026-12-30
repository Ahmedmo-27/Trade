import 'package:flutter/material.dart';

import 'item_details.dart';
import 'proposals/proposal_widgets.dart';

/// Everything known about one item, from a listing or a proposal's copy of it.
class ListingDetailScreen extends StatelessWidget {
  const ListingDetailScreen({
    super.key,
    required this.item,
    required this.details,
    this.wants,
    this.owner,
    this.onOffer,
    this.actions,
  });

  final String item;
  final ItemDetails details;

  /// What the owner asks for in return. Null inside a proposal.
  final String? wants;

  /// Links to the owner's profile. Null hides it.
  final Widget? owner;

  /// Starts a trade for this item. Null hides the button.
  final VoidCallback? onOffer;

  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Item details'), actions: actions),
        body: ListingDetails(
            item: item, details: details, wants: wants, owner: owner),
        bottomNavigationBar: onOffer == null
            ? null
            : ActionBar(actions: [
                FilledButton.icon(
                  onPressed: onOffer,
                  icon: const Icon(Icons.swap_horiz),
                  label: const Text('Offer a trade'),
                ),
              ]),
      );
}

/// The scrolling details, also shown as the last step of the form.
class ListingDetails extends StatelessWidget {
  const ListingDetails({
    super.key,
    required this.item,
    required this.details,
    this.wants,
    this.owner,
  });

  final String item;
  final ItemDetails details;
  final String? wants;
  final Widget? owner;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final photos = details.photos;
    final specs = [
      // The database does not keep the order of the keys.
      for (final spec
          in itemCategories[details.category]?.specs ?? const <ItemSpec>[])
        if (details.specs[spec.label] case final value?) (spec.label, value),
      if (details.included.isNotEmpty)
        ('Included', details.included.join(', ')),
    ];
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SizedBox(
          height: 280,
          child: photos.isEmpty
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: ItemPhoto(photo: null, category: details.category),
                )
              : PageView(
                  children: [
                    for (final (index, photo) in photos.indexed)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: ItemPhoto(
                          photo: photo,
                          category: details.category,
                          label: 'Photo ${index + 1} of ${photos.length}',
                        ),
                      ),
                  ],
                ),
        ),
        if (photos.length > 1) ...[
          const SizedBox(height: 8),
          Text('Swipe to see all ${photos.length} photos',
              style: text.bodySmall, textAlign: TextAlign.center),
        ],
        const SizedBox(height: 16),
        Text(item, style: text.headlineSmall),
        if (details.summary.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(details.summary, style: text.titleMedium),
        ],
        if (owner case final owner?) ...[
          const SizedBox(height: 16),
          owner,
        ],
        if (details.faults case final faults?) ...[
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Icon(faults.isEmpty
                  ? Icons.verified_outlined
                  : Icons.report_problem_outlined),
              Expanded(
                child: Text(
                  faults.isEmpty ? 'No known faults' : 'Faults: $faults',
                  style: text.bodyLarge,
                ),
              ),
            ],
          ),
        ],
        if (specs.isNotEmpty) ...[
          const SizedBox(height: 16),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                spacing: 12,
                children: [
                  for (final (label, value) in specs)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      spacing: 12,
                      children: [
                        Expanded(flex: 2, child: Text(label)),
                        Expanded(
                          flex: 3,
                          child: Text(value, style: text.titleMedium),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Text(details.description ?? 'The owner has not described this item.',
            style: text.bodyLarge),
        if (wants case final wants?) ...[
          const SizedBox(height: 24),
          Text('Wants in return', style: text.bodySmall),
          Text(wants, style: text.titleMedium),
        ],
      ],
    );
  }
}
