import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/state/reads.dart';
import '../../staff/people_views.dart';
import '../manage/delivery_area.dart' show kmWords;
import '../manage/hours_strip.dart';
import 'remembered.dart';

/// What there is to do before a new pharmacy can take its first order, in the order that makes
/// the most sense. Nobody has to keep to it. The `details` are the name, the address and the
/// licence that stand on every bill, and `open` is pulling up the shutter.
enum FirstStep { place, details, hours, medicines, pharmacist, rider, open }

/// Steps that need nothing more than a yes, and got it on this phone.
final settledStepsProvider = NotifierProvider<RememberedIds, Set<String>>(
  () => RememberedIds('first-days'),
);

/// Whether the pharmacy is still getting ready. The first order puts an end to that, but not
/// one from the counter while customers cannot order at all.
final firstDaysProvider = Provider<bool>((ref) {
  // Signing out empties everything before the page is gone.
  if (ref.watch(meProvider.select((me) => me == null))) return false;
  final onTheMap = ref.watch(shopProvider.select((s) => s.onTheMap));
  return !onTheMap || ref.watch(ordersProvider.select((orders) => orders.isEmpty));
});

/// How far this pharmacy has come. It follows the live records, so a step that somebody takes
/// on another phone is done here too.
final firstStepsProvider = Provider.autoDispose<FirstSteps>((ref) {
  final products = ref.watch(productsProvider);
  List<AppUser> who(Role role, Provider<List<AppUser>> from) => [
    for (final u in ref.watch(from))
      if (u.role == role && u.status != UserStatus.blocked) u,
  ];
  return FirstSteps(
    shop: ref.watch(shopProvider),
    products: products.length,
    sellable: products.where((p) => p.inStock).length,
    team: {for (final role in FirstSteps.team) role: who(role, peopleProvider)},
    asking: {for (final role in FirstSteps.team) role: who(role, askingProvider)},
    settled: ref.watch(settledStepsProvider),
  );
});

/// How far a new pharmacy has come, and the words for it.
@immutable
final class FirstSteps {
  const FirstSteps({
    required this.shop,
    required this.products,
    required this.sellable,
    required this._team,
    required this.asking,
    required this._settled,
  });

  static const team = [Role.shopkeeper, Role.rider];

  final ShopSettings shop;

  /// Medicines on the list, and those of them with packs to sell.
  final int products, sellable;
  final Map<Role, List<AppUser>> _team;

  /// Those who made an account themselves and wait for a yes.
  final Map<Role, List<AppUser>> asking;
  final Set<String> _settled;

  /// The hours every new pharmacy begins with, in minutes after midnight. Other ones were
  /// chosen by somebody.
  static const _given = (480, 1320);

  bool has(FirstStep step) =>
      _settled.contains(step.name) ||
      switch (step) {
        FirstStep.place => shop.onTheMap,
        FirstStep.details => shop.licenceNo.isNotEmpty,
        FirstStep.hours => (shop.opensAt, shop.closesAt) != _given,
        FirstStep.medicines => sellable > 0,
        FirstStep.pharmacist => _team[Role.shopkeeper]!.isNotEmpty,
        FirstStep.rider => _team[Role.rider]!.isNotEmpty,
        FirstStep.open => shop.open,
      };

  int get done => FirstStep.values.where(has).length;

  /// What to do now. Null when everything is.
  FirstStep? get next => FirstStep.values.where((s) => !has(s)).firstOrNull;

  /// How it is going, for the top of the page.
  String get words {
    const all = 7;
    assert(all == FirstStep.values.length, 'A step came or went.');
    return next == null
        ? 'Everything is ready'
        : done == 0
        ? '$all small steps until you open'
        : '$done of $all steps done';
  }

  String titleOf(FirstStep step) => switch (step) {
    FirstStep.place => shop.onTheMap ? 'On the map' : 'Put the shop on the map',
    FirstStep.details => has(step) ? shop.name : 'Say who you are',
    FirstStep.hours =>
      '${isAllDay(shop) ? 'Open day and night' : 'Open from ${hoursWords(shop)}'}'
          '${has(step) ? '' : '?'}',
    FirstStep.medicines =>
      sellable > 0 ? '${count(sellable, 'medicine')} on the shelves' : 'Fill the shelves',
    FirstStep.pharmacist => switch (_team[Role.shopkeeper]!) {
      [] => has(step) ? 'You pack the orders yourself' : 'Add a pharmacist',
      final some => '${_names(some)} ${some.length == 1 ? 'packs' : 'pack'} the orders',
    },
    FirstStep.rider => switch (_team[Role.rider]!) {
      [] => 'Add a rider',
      final some => '${_names(some)} ${some.length == 1 ? 'rides' : 'ride'} for you',
    },
    FirstStep.open => shop.open ? 'The shop is open' : 'Open the shop',
  };

  /// One line more, once a step is done.
  String noteOf(FirstStep step) => !has(step)
      ? ''
      : switch (step) {
          FirstStep.place => 'You deliver up to ${kmWords(shop.radiusKm)}',
          FirstStep.details when shop.licenceNo.isNotEmpty => 'Licence ${shop.licenceNo}',
          FirstStep.medicines when products > sellable =>
            '${count(products - sellable, 'medicine')} without a pack',
          _ => '',
        };

  static String _names(List<AppUser> people) => people.length > 3
      ? '${people.length} people'
      : joinWords([for (final u in people) u.firstName]);
}
