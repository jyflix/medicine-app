import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../common/address_words.dart';
import 'folds.dart';

/// Minutes for [km] as the crow flies, in steps of five. Along the streets it is at most as far as
/// two sides of a square instead of its diagonal, so nobody waits longer than they are told here.
int _minutes(double km) => (etaMinutes(km * math.sqrt2) / 5).ceil() * 5;

/// What people ask most, answered from what this pharmacy really does.
List<Fold> commonQuestions(ShopSettings shop, {required bool onThisPhone}) => [
  (
    icon: Icons.two_wheeler_rounded,
    title: 'Delivery time',
    child: Points([
      (
        'Express',
        'About ${_minutes(1)} minutes close by, up to ${_minutes(shop.radiusKm)} at the edge of '
            'our area, once the pharmacy accepts your order.',
      ),
      (
        'Scheduled',
        'Choose a two-hour slot in the next three days'
            '${shop.expressFee.isPositive ? ' and save the ${shop.expressFee} express fee' : ''}.',
      ),
      ('Delivery area', 'Up to ${shop.reach} from the pharmacy.'),
    ]),
  ),
  (
    icon: Icons.description_rounded,
    title: 'Prescriptions',
    child: const Points([
      ('When you need one', 'For every medicine marked Rx. Take a photo or use an earlier one.'),
      (
        'Who checks it',
        'A pharmacist, before anything is packed. If something is not clear, they write to you.',
      ),
    ]),
  ),
  (
    icon: Icons.payments_rounded,
    title: 'Payments',
    child: const Points([
      ('Ways to pay', 'Cash, UPI or card at your door, or your wallet when you order.'),
      (
        'If your bill changes',
        'It gets smaller when an item is missing. If we offer a replacement, you see its price '
            'before you say yes.',
      ),
    ]),
  ),
  (
    icon: Icons.undo_rounded,
    title: 'Cancel an order',
    child: const Points([
      ('Until when', 'Until it is packed. Open the order to cancel it.'),
      ('Refund', 'What you paid is back in your wallet at once, also when we cancel.'),
    ]),
  ),
  (
    icon: Icons.assignment_return_rounded,
    title: 'Returns',
    child: const Points([
      ('Delivered medicines', 'We cannot take them back, because nobody knows how they were kept.'),
      (
        'Wrong, damaged or missing items',
        'Send us a photo, and you get a replacement or your money back.',
      ),
    ]),
  ),
  (
    icon: Icons.lock_rounded,
    title: 'Privacy',
    child: Points([
      (
        'Where it is kept',
        onThisPhone
            ? 'This is a demo, so everything stays on this phone.'
            : 'On the server of ${shop.name}, with a copy on this phone.',
      ),
      (
        'Who sees it',
        'Pharmacists see prescriptions, allergies and conditions. Support sees your orders and '
            'messages. The rider sees your address and number while bringing your order. Only you '
            'see your reminders.',
      ),
      (
        'If you delete your account',
        'All of it is deleted, your reviews too. For prescription medicines the law wants the '
            'pharmacy to keep the names of the patient and the doctor.',
      ),
    ]),
  ),
];
