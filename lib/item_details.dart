import 'package:flutter/material.dart';

import 'api.dart';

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
  const ItemCategory(this.group, this.any, this.icon, this.example,
      {this.specs = const [], this.powered = false});

  /// One of [itemGroups].
  final String group;

  /// How a request for anything in this category reads.
  final String any;
  final IconData icon;

  /// An example brand and model for the form.
  final String example;
  final List<ItemSpec> specs;

  /// Whether a charger could come with it.
  final bool powered;
}

/// The main categories. Only the app knows them: a listing stores its
/// subcategory from [itemCategories].
const itemGroups = {
  'Mobiles & Tablets': Icons.smartphone_outlined,
  'Electronics': Icons.devices_outlined,
  'Vehicles': Icons.directions_car_outlined,
  'Home & Furniture': Icons.chair_outlined,
  'Fashion': Icons.checkroom_outlined,
  'Kids & Babies': Icons.child_friendly_outlined,
  'Hobbies': Icons.sports_basketball_outlined,
  'More': Icons.category_outlined,
};

/// The keys are stored, so they must match the check in the open offers
/// migration.
const itemCategories = {
  'Phones': ItemCategory('Mobiles & Tablets', 'Any phone',
      Icons.smartphone_outlined, 'iPhone 15 Pro',
      powered: true,
      specs: [
        ItemSpec('Storage', '256GB', required: true),
        ItemSpec('Battery health', '89%'),
        ItemSpec('Colour', 'Black'),
      ]),
  'Tablets': ItemCategory('Mobiles & Tablets', 'Any tablet',
      Icons.tablet_mac_outlined, 'iPad Air M2',
      powered: true,
      specs: [
        ItemSpec('Storage', '128GB', required: true),
        ItemSpec('Screen size', '11 inch'),
      ]),
  'Smart watches': ItemCategory('Mobiles & Tablets', 'Any smart watch',
      Icons.watch_outlined, 'Apple Watch Series 9',
      powered: true, specs: [ItemSpec('Size', '45mm')]),
  'Mobile accessories': ItemCategory('Mobiles & Tablets',
      'Any mobile accessory', Icons.cable_outlined, 'Anker power bank',
      specs: [ItemSpec('Works with', 'iPhone 15')]),
  'Computers': ItemCategory(
      'Electronics', 'Any computer', Icons.laptop_outlined, 'MacBook Air M2',
      powered: true,
      specs: [
        ItemSpec('Processor', 'Apple M2', required: true),
        ItemSpec('Memory', '16GB', required: true),
        ItemSpec('Storage', '512GB SSD', required: true),
      ]),
  'Cameras': ItemCategory(
      'Electronics', 'Any camera', Icons.photo_camera_outlined, 'Canon EOS R50',
      powered: true,
      specs: [
        ItemSpec('Lens', '18-45mm, or body only', required: true),
        ItemSpec('Shutter count', '12,000'),
      ]),
  'Gaming': ItemCategory('Electronics', 'Any gaming item',
      Icons.sports_esports_outlined, 'PlayStation 5 Slim',
      powered: true, specs: [ItemSpec('Platform', 'PS5', required: true)]),
  'Audio': ItemCategory('Electronics', 'Any audio item',
      Icons.headphones_outlined, 'Sony WH-1000XM5',
      powered: true,
      specs: [ItemSpec('Type', 'Over-ear headphones', required: true)]),
  'TVs': ItemCategory(
      'Electronics', 'Any TV', Icons.tv_outlined, 'Samsung Crystal UHD',
      specs: [ItemSpec('Screen size', '55 inch', required: true)]),
  'Appliances': ItemCategory('Electronics', 'Any appliance',
      Icons.kitchen_outlined, 'Philips air fryer',
      specs: [ItemSpec('Type', 'Air fryer', required: true)]),
  'Cars': ItemCategory('Vehicles', 'Any car', Icons.directions_car_outlined,
      'Hyundai Elantra HD',
      specs: [
        ItemSpec('Year', '2018', required: true),
        ItemSpec('Kilometres', '90,000', required: true),
        ItemSpec('Transmission', 'Automatic', required: true),
      ]),
  'Motorcycles': ItemCategory(
      'Vehicles', 'Any motorcycle', Icons.two_wheeler_outlined, 'Honda PCX 150',
      specs: [
        ItemSpec('Year', '2021', required: true),
        ItemSpec('Kilometres', '15,000', required: true),
      ]),
  'Bicycles': ItemCategory(
      'Vehicles', 'Any bicycle', Icons.pedal_bike_outlined, 'Trek Marlin 5',
      specs: [ItemSpec('Frame size', 'Medium', required: true)]),
  'Vehicle parts': ItemCategory('Vehicles', 'Any vehicle part',
      Icons.build_outlined, 'Michelin Primacy 4 tyres',
      specs: [ItemSpec('Fits', 'Hyundai Elantra 2018', required: true)]),
  'Home': ItemCategory('Home & Furniture', 'Any home item',
      Icons.light_outlined, 'IKEA table lamp',
      specs: [ItemSpec('Dimensions', '30 x 30 x 45 cm')]),
  'Furniture': ItemCategory('Home & Furniture', 'Any furniture',
      Icons.chair_outlined, 'IKEA Poang armchair',
      specs: [
        ItemSpec('Dimensions', '68 x 82 x 100 cm', required: true),
        ItemSpec('Material', 'Birch wood'),
      ]),
  'Garden': ItemCategory('Home & Furniture', 'Any garden item',
      Icons.yard_outlined, 'Folding garden table',
      specs: [ItemSpec('Dimensions', '80 x 80 x 72 cm')]),
  'Clothing': ItemCategory(
      'Fashion', 'Any clothing', Icons.checkroom_outlined, "Levi's 501 jeans",
      specs: [
        ItemSpec('Size', '32, or M', required: true),
        ItemSpec('Colour', 'Dark blue'),
      ]),
  'Shoes': ItemCategory('Fashion', 'Any shoes', Icons.directions_walk_outlined,
      'Nike Air Force 1',
      specs: [
        ItemSpec('Size', 'EU 43', required: true),
        ItemSpec('Colour', 'White'),
      ]),
  'Bags': ItemCategory(
      'Fashion', 'Any bag', Icons.shopping_bag_outlined, 'Herschel backpack',
      specs: [ItemSpec('Colour', 'Navy')]),
  'Watches & jewellery': ItemCategory('Fashion', 'Any watch or jewellery',
      Icons.diamond_outlined, 'Casio G-Shock',
      specs: [ItemSpec('Material', 'Stainless steel')]),
  'Toys': ItemCategory('Kids & Babies', 'Any toy', Icons.toys_outlined,
      'LEGO City police station',
      specs: [ItemSpec('Age', '6 and over')]),
  'Baby gear': ItemCategory('Kids & Babies', 'Any baby gear',
      Icons.child_friendly_outlined, 'Chicco stroller',
      specs: [ItemSpec('Age', '0 to 3 years')]),
  'Kids clothing': ItemCategory('Kids & Babies', 'Any kids clothing',
      Icons.child_care_outlined, 'Zara Kids winter jacket',
      specs: [ItemSpec('Size', '5 to 6 years', required: true)]),
  'Books': ItemCategory(
      'Hobbies', 'Any book', Icons.menu_book_outlined, 'Clean Code',
      specs: [
        ItemSpec('Author', 'Robert C. Martin', required: true),
        ItemSpec('Edition', '1st, paperback'),
      ]),
  'Musical instruments': ItemCategory(
      'Hobbies', 'Any musical instrument', Icons.piano_outlined, 'Yamaha F310',
      specs: [ItemSpec('Type', 'Acoustic guitar', required: true)]),
  'Sports': ItemCategory('Hobbies', 'Any sports item',
      Icons.sports_basketball_outlined, 'Wilson tennis racket',
      specs: [ItemSpec('Size or weight', '300 g')]),
  'Board games': ItemCategory(
      'Hobbies', 'Any board game', Icons.casino_outlined, 'Catan',
      specs: [ItemSpec('Players', '3 to 4')]),
  'Collectibles': ItemCategory('Hobbies', 'Any collectible',
      Icons.emoji_events_outlined, 'Vintage Egyptian stamps',
      specs: [ItemSpec('Year', '1960')]),
  'Pet supplies': ItemCategory(
      'More', 'Any pet supplies', Icons.pets_outlined, 'Cat carrier',
      specs: [ItemSpec('For', 'Cats', required: true)]),
  'Tools': ItemCategory(
      'More', 'Any tool', Icons.handyman_outlined, 'Bosch cordless drill',
      specs: [ItemSpec('Type', 'Drill', required: true)]),
  'Other': ItemCategory(
      'More', 'Any other item', Icons.category_outlined, 'Brand and model'),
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
    this.destination,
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
        destination: json['destination'] as String?,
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
        'destination': destination,
        'faults': faults,
        'specs': specs,
        'included': included,
      };

  final String? category;
  final ItemCondition? condition;
  final String? description;

  /// Storage keys. See [photoUrl].
  final List<String> photos;

  /// Where the owner is, such as a district. Everyone can see it.
  final String? area;

  /// Where the owner is going, if anywhere. They can trade there too.
  final String? destination;

  /// Null when not stated, and empty when the owner says there are none.
  final String? faults;

  /// Values by [ItemSpec.label].
  final Map<String, String> specs;

  /// Some of [itemExtras].
  final List<String> included;

  bool get isEmpty => category == null && description == null && photos.isEmpty;

  /// For example "Cameras · Like new · Maadi".
  String get summary =>
      [category, condition?.label, places].nonNulls.join(' · ');

  /// For example "Maadi, going to Dokki".
  String? get places => destination == null
      ? area
      : [area, 'going to $destination'].nonNulls.join(', ');
}

String photoUrl(String key) => '$serverUrl/photos/$key';

/// Profiles store a full address. Older ones name a server that has moved.
String avatarUrl(String saved) {
  final key = RegExp(r'[0-9a-f-]{36}/[0-9a-f-]{36}$').stringMatch(saved);
  return key == null ? saved : photoUrl(key);
}

/// A listing photo, or the category icon when there is none or it fails.
class ItemPhoto extends StatelessWidget {
  const ItemPhoto(
      {super.key,
      required this.photo,
      this.category,
      this.label,
      this.cacheWidth});

  final String? photo;
  final String? category;
  final String? label;

  /// Pixels to decode to, so a small photo does not hold a large one in memory.
  final int? cacheWidth;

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
      cacheWidth: cacheWidth,
      errorBuilder: (_, __, ___) => placeholder,
    );
  }
}
