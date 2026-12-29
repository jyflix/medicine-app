import 'package:pharmacy_core/pharmacy_core.dart';

/// What somebody in this role does here.
String workOf(Role role) => switch (role) {
  Role.customer => 'Buys in the app',
  Role.rider => 'Delivers orders to the door',
  Role.shopkeeper => 'Packs orders, checks prescriptions',
  Role.support => 'Answers customers',
  Role.admin => 'Full access',
};

/// What an account opens up to somebody. Worth knowing before it is handed out.
String accessOf(Role role) => switch (role) {
  Role.customer => 'Customers see only their own orders.',
  Role.rider => 'Riders see the name, phone and address on their orders, and carry cash.',
  Role.shopkeeper =>
    'Shopkeepers see all orders and prescriptions, change stock and take payments.',
  Role.support => 'Support sees customers, their orders and wallets, and replies to them.',
  Role.admin => 'Admins can do everything you can, including adding and blocking people.',
};
