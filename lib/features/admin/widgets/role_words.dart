import 'package:pillion_core/pillion_core.dart';

/// What somebody in this role does here.
String workOf(Role role) => switch (role) {
  Role.customer => 'Buys in the app',
  Role.rider => 'Collects orders and brings them to the door',
  Role.shopkeeper => 'Packs orders, checks prescriptions, sells at the counter',
  Role.support => 'Answers customers and helps with orders',
  Role.admin => 'Everything you can do, adding people included',
};

/// What an account opens up to somebody. Worth knowing before it is handed out.
String accessOf(Role role) => switch (role) {
  Role.customer => 'Customers see their own orders and nothing of anybody else.',
  Role.rider =>
    'Delivery partners see the name, phone number and address on the orders they bring, and '
        'they carry the cash.',
  Role.shopkeeper =>
    'Shopkeepers see every order and prescription, change the stock and take payments.',
  Role.support =>
    'Support sees customers with their orders and wallets, and answers in the name of the '
        'pharmacy.',
  Role.admin => 'Admins can do everything you can, adding and blocking people included.',
};
