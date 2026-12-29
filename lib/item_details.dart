import 'package:flutter/material.dart';

/// Declared from worst to best, so a higher index meets a lower minimum.
enum ItemCondition {
  fair('fair', 'Fair', 'Works, with clear wear or damage'),
  good('good', 'Good', 'Works fully, with light marks from use'),
  likeNew('like_new', 'Like new', 'Barely used, no visible marks'),
  brandNew('new', 'New', 'Never used');

  const ItemCondition(this.code, this.label, this.meaning);

  static ItemCondition? parse(Object? code) => code == null
      ? null
      : values.firstWhere((c) => c.code == code,
          orElse: () => throw FormatException('Unknown condition $code'));

  final String code;
  final String label;
  final String meaning;
}

/// One extra detail a category asks for, such as a phone's storage.
class ItemSpec {
  const ItemSpec(this.label, this.example, {this.required = false});

  /// Also the stored key.
  final String label;
  final String example;
  final bool required;
}

class ItemCategory {
  const ItemCategory(this.any, this.icon, this.example,
      {this.specs = const [], this.powered = false});

  /// How a request for anything in this category reads.
  final String any;
  final IconData icon;

  /// An example brand and model for the form.
  final String example;
  final List<ItemSpec> specs;

  /// Whether a charger could come with it.
  final bool powered;
}

/// The keys are stored, so they must match the check in the listing migration.
const itemCategories = {
  'Cameras': ItemCategory(
      'Any camera', Icons.photo_camera_outlined, 'Canon EOS R50',
      powered: true,
      specs: [
        ItemSpec('Lens', '18-45mm, or body only', required: true),
        ItemSpec('Shutter count', '12,000'),
      ]),
  'Phones': ItemCategory('Any phone', Icons.smartphone_outlined, 'iPhone 15 Pro',
      powered: true,
      specs: [
        ItemSpec('Storage', '256GB', required: true),
        ItemSpec('Battery health', '89%'),
        ItemSpec('Colour', 'Black'),
      ]),
  'Computers': ItemCategory(
      'Any computer', Icons.laptop_outlined, 'MacBook Air M2',
      powered: true,
      specs: [
        ItemSpec('Processor', 'Apple M2', required: true),
        ItemSpec('Memory', '16GB', required: true),
        ItemSpec('Storage', '512GB SSD', required: true),
      ]),
  'Gaming': ItemCategory(
      'Any gaming item', Icons.sports_esports_outlined, 'PlayStation 5 Slim',
      powered: true, specs: [ItemSpec('Platform', 'PS5', required: true)]),
  'Audio': ItemCategory(
      'Any audio item', Icons.headphones_outlined, 'Sony WH-1000XM5',
      powered: true,
      specs: [ItemSpec('Type', 'Over-ear headphones', required: true)]),
  'Musical instruments': ItemCategory(
      'Any musical instrument', Icons.piano_outlined, 'Yamaha F310',
      specs: [ItemSpec('Type', 'Acoustic guitar', required: true)]),
  'Books': ItemCategory('Any book', Icons.menu_book_outlined, 'Clean Code',
      specs: [
        ItemSpec('Author', 'Robert C. Martin', required: true),
        ItemSpec('Edition', '1st, paperback'),
      ]),
  'Clothing': ItemCategory(
      'Any clothing', Icons.checkroom_outlined, "Levi's 501 jeans",
      specs: [
        ItemSpec('Size', '32, or M', required: true),
        ItemSpec('Colour', 'Dark blue'),
      ]),
  'Sports': ItemCategory(
      'Any sports item', Icons.sports_basketball_outlined, 'Trek Marlin 5 bike',
      specs: [ItemSpec('Size or weight', 'Medium frame')]),
  'Home': ItemCategory(
      'Any home item', Icons.chair_outlined, 'IKEA Poang armchair',
      specs: [ItemSpec('Dimensions', '68 x 82 x 100 cm')]),
  'Other': ItemCategory(
      'Any other item', Icons.category_outlined, 'Brand and model'),
};

/// Stored, so they must match the check in the listing specs migration.
const itemExtras = ['Original box', 'Charger', 'Receipt', 'Warranty'];

IconData categoryIcon(String? category) =>
    itemCategories[category]?.icon ?? Icons.category_outlined;

/// What the owner says about an item. Listings from before details existed have
/// none of it.
class ItemDetails {
  const ItemDetails({
    this.category,
    this.condition,
    this.description,
    this.photos = const [],
    this.area,
    this.faults,
    this.specs = const {},
    this.included = const [],
  });

  factory ItemDetails.fromJson(Map<String, dynamic> json) => ItemDetails(
        category: json['category'] as String?,
        condition: ItemCondition.parse(json['condition']),
        description: json['description'] as String?,
        photos: List<String>.from(json['photos'] as List? ?? const []),
        area: json['area'] as String?,
        faults: json['faults'] as String?,
        specs: Map<String, String>.from(json['specs'] as Map? ?? const {}),
        included: List<String>.from(json['included'] as List? ?? const []),
      );

  Map<String, dynamic> toJson() => {
        'category': category,
        'condition': condition?.code,
        'description': description,
        'photos': photos,
        'area': area,
        'faults': faults,
        'specs': specs,
        'included': included,
      };

  final String? category;
  final ItemCondition? condition;
  final String? description;

  /// Storage keys. See [photoUrl].
  final List<String> photos;

  /// Where to meet, such as a district. Everyone can see it.
  final String? area;

  /// Null when not stated, and empty when the owner says there are none.
  final String? faults;

  /// Values by [ItemSpec.label].
  final Map<String, String> specs;

  /// Some of [itemExtras].
  final List<String> included;

  bool get isEmpty => category == null && description == null && photos.isEmpty;

  /// For example "Cameras · Like new · Maadi".
  String get summary =>
      [category, condition?.label, area].nonNulls.join(' · ');
}

/// The Worker that stores photos in Cloudflare R2. See worker/index.mjs.
const photosUrl = String.fromEnvironment('PHOTOS_URL',
    defaultValue: 'https://trade-photos.ahmed2303479.workers.dev');

String photoUrl(String key) => '$photosUrl/$key';

/// A listing photo, or the category icon when there is none or it fails.
class ItemPhoto extends StatelessWidget {
  const ItemPhoto({super.key, required this.photo, this.category, this.label});

  final String? photo;
  final String? category;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: colors.surfaceContainerHighest,
      child: Center(
        child: Icon(categoryIcon(category), color: colors.onSurfaceVariant),
      ),
    );
    final key = photo;
    if (key == null) return placeholder;
    return Image.network(
      photoUrl(key),
      fit: BoxFit.cover,
      semanticLabel: label,
      errorBuilder: (_, __, ___) => placeholder,
    );
  }
}
