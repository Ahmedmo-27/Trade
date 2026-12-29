import 'package:trade/listing.dart';

/// Two-person swap. The messy text tests normalization.
const directFixture = [
  Listing('l1', 'user-1', 'Guitar', 'Road  Bike', 1, 'active'),
  Listing('l2', 'user-2', ' road bike ', 'GUITAR', 1, 'active'),
];

/// Three-person swap: user-3 gives to user-4, who gives to user-5,
/// who gives back to user-3.
const threeWayFixture = [
  Listing('l3', 'user-3', 'PlayStation', 'Camera', 1, 'active'),
  Listing('l4', 'user-4', 'Laptop', 'PlayStation', 1, 'active'),
  Listing('l5', 'user-5', 'Camera', 'Laptop', 1, 'active'),
];

/// A chain that never closes.
const noMatchFixture = [
  Listing('l6', 'user-6', 'Watch', 'Tablet', 1, 'active'),
  Listing('l7', 'user-7', 'Tablet', 'Drone', 1, 'active'),
];
