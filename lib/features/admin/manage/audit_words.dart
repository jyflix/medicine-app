import 'package:material_ui/material_ui.dart' show IconData, Icons;
import 'package:pharmacy_core/pharmacy_core.dart';

import 'audience.dart' show receivers, roleCalled;

// Turns the activity log into sentences. An entry has an action, always in the same words, and
// a line of details. For every action a pattern takes the details apart, and a sentence is
// made of the pieces. The engine in `pharmacy_core` writes both, so whoever changes the details
// there has to change the pattern here.

/// What an entry of the log is about.
enum AuditKind {
  orders('Orders', Icons.receipt_long_rounded),
  products('Products', Icons.inventory_2_rounded),
  money('Money', Icons.payments_rounded),
  offers('Offers', Icons.local_offer_rounded),
  people('People', Icons.people_alt_rounded),
  shop('Shop', Icons.storefront_rounded);

  const AuditKind(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// Something with a page of its own that an entry names: the number of an order, the name of
/// a product or a person, the code of a coupon.
enum AuditSubject { order, product, coupon, person }

/// An entry in plain words. `did` goes after the name of whoever did it.
typedef AuditLine = ({
  AuditKind kind,
  String did,

  /// A reason or a detail, on a line of its own. May be empty.
  String note,

  /// What the entry names, if that has a page of its own.
  (AuditSubject, String)? about,
});

/// How to say one kind of entry. The pattern takes the details apart, and `say` gets the
/// pieces. Details that look different fall back to what the log says itself.
typedef _Saying = ({AuditKind kind, RegExp details, AuditLine Function(List<String> p) say});

_Saying _saying(
  AuditKind kind,
  String details,
  String Function(List<String> p) did, {
  String Function(List<String> p)? note,
  (AuditSubject, String) Function(List<String> p)? about,
}) => (
  kind: kind,
  details: RegExp('^$details\$', dotAll: true),
  say: (p) => (kind: kind, did: did(p), note: note?.call(p) ?? '', about: about?.call(p)),
);

/// A name first, whatever comes after the last comma second: "Kiran Gowda, rider".
const _named = r'(.+), ([^,]+)';

/// The word for a role in a sentence. Riders are always called so, whatever the entry says.
String _role(String logged) => roleCalled(logged) == Role.rider ? 'rider' : logged;

final Map<String, _Saying> _sayings = {
  'Took an item off an order': _saying(
    AuditKind.orders,
    r'(.+), ([\w-]+)',
    (p) => 'took ${p[0]} off ${p[1]}',
    about: (p) => (AuditSubject.order, p[1]),
  ),
  'Offered another item': _saying(
    AuditKind.orders,
    r'(.+), ([\w-]+)',
    (p) => 'offered ${p[0]} on ${p[1]}',
    about: (p) => (AuditSubject.order, p[1]),
  ),
  'Opened a bag again': _saying(
    AuditKind.orders,
    r'([\w-]+)',
    (p) => 'opened the bag of ${p[0]} again',
    about: (p) => (AuditSubject.order, p[0]),
  ),
  'Marked an order as paid': _saying(
    AuditKind.money,
    r'(.+) for ([\w-]+)',
    (p) => 'marked ${p[1]} as paid, ${p[0]}',
    about: (p) => (AuditSubject.order, p[1]),
  ),
  'Closed a delivery': _saying(
    AuditKind.orders,
    r'([\w-]+)\. (.+)',
    (p) => 'closed the delivery of ${p[0]}',
    note: (p) => p[1],
    about: (p) => (AuditSubject.order, p[0]),
  ),
  'Unpacked a bag that came back': _saying(
    AuditKind.orders,
    r'([\w-]+)(?:\. (.+))?',
    (p) => 'unpacked the bag of ${p[0]}, which came back',
    note: (p) => p[1],
    about: (p) => (AuditSubject.order, p[0]),
  ),
  'Marked an order as delivered': _saying(
    AuditKind.orders,
    r'([\w-]+)\. (.+)',
    (p) => 'marked ${p[0]} as delivered',
    note: (p) => p[1],
    about: (p) => (AuditSubject.order, p[0]),
  ),
  'Undid a counter sale': _saying(
    AuditKind.money,
    r'([\w-]+), (\S+)\. (.+)',
    (p) => 'undid the counter sale ${p[0]}, ${p[1]}',
    note: (p) => p[2],
    about: (p) => (AuditSubject.order, p[0]),
  ),
  'Refunded an order': _saying(
    AuditKind.money,
    r'(.+?) on ([\w-]+)\. (.+)',
    (p) => 'refunded ${p[0]} for ${p[1]}',
    note: (p) => p[2],
    about: (p) => (AuditSubject.order, p[1]),
  ),
  'Credited a wallet': _saying(
    AuditKind.money,
    r'(.+?) to (.+?)\. (.+)',
    (p) => 'gave ${p[1]} ${p[0]} in the wallet',
    note: (p) => p[2],
    about: (p) => (AuditSubject.person, p[1]),
  ),
  'Received cash': _saying(
    AuditKind.money,
    '(.+?) from (.+)',
    (p) => 'received ${p[0]} from ${p[1]}',
    about: (p) => (AuditSubject.person, p[1]),
  ),
  'Paid a rider': _saying(
    AuditKind.money,
    '(.+?) to (.+)',
    (p) => 'paid ${p[1]} ${p[0]}',
    about: (p) => (AuditSubject.person, p[1]),
  ),
  'Settled up with a rider': _saying(
    AuditKind.money,
    '(.+?): (.+)',
    (p) => 'settled up with ${p[0]}',
    note: (p) => p[1],
    about: (p) => (AuditSubject.person, p[0]),
  ),
  'Counted the drawer': _saying(
    AuditKind.money,
    r'(\S+)\. (.+)',
    (p) => 'counted ${p[0]} in the drawer',
    note: (p) => p[1],
  ),
  'Unpacked new stock': _saying(
    AuditKind.products,
    r'(.+?)(?:\. (Not in the box: .+))?',
    (p) => 'unpacked ${p[0]}',
    note: (p) => p[1],
  ),
  'Added a product': _saying(
    AuditKind.products,
    r'(.+), (\S+)',
    (p) => 'added ${p[0]} for ${p[1]}',
    about: (p) => (AuditSubject.product, p[0]),
  ),
  'Changed a price': _saying(
    AuditKind.products,
    r'(.+): (\S+) to (\S+)',
    (p) => 'changed the price of ${p[0]}',
    note: (p) => 'From ${p[1]} to ${p[2]}',
    about: (p) => (AuditSubject.product, p[0]),
  ),
  'Changed a printed price': _saying(
    AuditKind.products,
    r'(.+): (\S+) to (\S+)',
    (p) => 'changed the printed price of ${p[0]}',
    note: (p) => 'From ${p[1]} to ${p[2]}',
    about: (p) => (AuditSubject.product, p[0]),
  ),
  'Changed a prescription rule': _saying(
    AuditKind.products,
    r'(.+) (now needs|no longer needs) a prescription',
    (p) => p[1] == 'now needs'
        ? 'made a prescription necessary for ${p[0]}'
        : 'put ${p[0]} on sale without a prescription',
    about: (p) => (AuditSubject.product, p[0]),
  ),
  'Put a product on sale': _saying(
    AuditKind.products,
    '(.+)',
    (p) => 'put ${p[0]} on sale',
    about: (p) => (AuditSubject.product, p[0]),
  ),
  'Took a product off sale': _saying(
    AuditKind.products,
    '(.+)',
    (p) => 'took ${p[0]} off sale',
    about: (p) => (AuditSubject.product, p[0]),
  ),
  'Recalled a batch': _saying(
    AuditKind.products,
    r'(.+), batch (.+?)\. (.+)',
    (p) => 'recalled batch ${p[1]} of ${p[0]}',
    note: (p) => p[2],
    about: (p) => (AuditSubject.product, p[0]),
  ),
  'Took back a recall': _saying(
    AuditKind.products,
    '(.+), batch (.+)',
    (p) => 'took back the recall of batch ${p[1]} of ${p[0]}',
    about: (p) => (AuditSubject.product, p[0]),
  ),
  'Swapped a batch': _saying(
    AuditKind.orders,
    r'(\d+ × .+), ([\w-]+): (.+) for (.+)',
    (p) => 'swapped ${p[0]} in ${p[1]}',
    note: (p) => 'Batch ${p[2]} for ${p[3]}',
    about: (p) => (AuditSubject.order, p[1]),
  ),
  'Added stock': _saying(
    AuditKind.products,
    r'(\d+) × (.+), batch (\S*)',
    (p) => 'added ${p[0]} × ${p[1]}',
    note: (p) => p[2].isEmpty ? '' : 'Batch ${p[2]}',
    about: (p) => (AuditSubject.product, p[1]),
  ),
  'Corrected stock': _saying(
    AuditKind.products,
    r'(.+), batch (\S*): (\d+) to (\d+)\. (.+)',
    (p) => 'corrected the stock of ${p[0]} from ${p[2]} to ${p[3]}',
    note: (p) => [p[4], if (p[1].isNotEmpty) 'Batch ${p[1]}'].join('. '),
    about: (p) => (AuditSubject.product, p[0]),
  ),
  'Corrected what a pack cost': _saying(
    AuditKind.products,
    r'(.+), batch (\S*): (\S+) to (\S+)',
    (p) => 'corrected what a pack of ${p[0]} cost',
    note: (p) => '${p[2]} to ${p[3]}. Batch ${p[1]}',
    about: (p) => (AuditSubject.product, p[0]),
  ),
  for (final did in const ['Created', 'Changed', 'Deleted'])
    '$did a coupon': _saying(
      AuditKind.offers,
      '(.+)',
      (p) => '${did.toLowerCase()} the coupon ${p[0]}',
      about: (p) => (AuditSubject.coupon, p[0]),
    ),
  'Took down a banner': _saying(
    AuditKind.offers,
    r'(.+)\. (.+)',
    (p) => 'took down the banner "${p[0]}"',
    note: (p) => p[1],
  ),
  'Hid a review': _saying(
    AuditKind.offers,
    'On (.+)',
    (p) => 'hid a review of ${p[0]}',
    about: (p) => (AuditSubject.product, p[0]),
  ),
  'Showed a review again': _saying(
    AuditKind.offers,
    'On (.+)',
    (p) => 'showed a review of ${p[0]} again',
    about: (p) => (AuditSubject.product, p[0]),
  ),
  for (final did in const ['Approved', 'Blocked', 'Unblocked'])
    '$did an account': _saying(
      AuditKind.people,
      _named,
      (p) => '${did.toLowerCase()} ${p[0]}, ${_role(p[1])}',
      about: (p) => (AuditSubject.person, p[0]),
    ),
  'Added a team member': _saying(
    AuditKind.people,
    _named,
    (p) => 'added ${p[0]} to the team, ${_role(p[1])}',
    about: (p) => (AuditSubject.person, p[0]),
  ),
  'Reset a password': _saying(
    AuditKind.people,
    '(.+)',
    (p) => 'set a new password for ${p[0]}',
    about: (p) => (AuditSubject.person, p[0]),
  ),
  'Confirmed a phone number': _saying(
    AuditKind.people,
    '(.+)',
    (p) => 'confirmed the phone number of ${p[0]}',
    about: (p) => (AuditSubject.person, p[0]),
  ),
  'Changed their name': _saying(
    AuditKind.people,
    'Now (.+)',
    (p) => 'changed their name to ${p[0]}',
  ),
  'Changed their licence number': _saying(
    AuditKind.people,
    '(?:(.+) to (.+))?',
    (p) => 'changed their licence number',
    note: (p) => p[1].isEmpty ? '' : 'From ${p[0]} to ${p[1]}',
  ),
  'Deleted their account': _saying(
    AuditKind.people,
    '(.*)',
    (p) => 'deleted their account',
    note: (p) => p[0],
  ),
  'Opened the shop': _saying(AuditKind.shop, '(.*)', (p) => 'opened the shop', note: (p) => p[0]),
  'Closed the shop': _saying(AuditKind.shop, '(.*)', (p) => 'closed the shop', note: (p) => p[0]),
  'Changed shop settings': _saying(
    AuditKind.shop,
    '(.*)',
    (p) => 'changed the shop settings',
    note: (p) => p[0],
  ),
};

/// Says in plain words what somebody did. An action nobody has thought of here is still
/// readable, because the log is written in words.
AuditLine describe(AuditEntry e) {
  const message = 'Sent a message to ';
  if (e.action.startsWith(message)) {
    final to = receivers(e.action.substring(message.length)).toLowerCase();
    return (kind: AuditKind.offers, did: 'wrote to $to', note: e.details, about: null);
  }
  final saying = _sayings[e.action], match = saying?.details.firstMatch(e.details);
  if (saying == null || match == null) {
    final did = e.action.isEmpty ? '' : e.action[0].toLowerCase() + e.action.substring(1);
    return (kind: saying?.kind ?? AuditKind.shop, did: did, note: e.details, about: null);
  }
  return saying.say([for (var i = 1; i <= match.groupCount; i++) match[i] ?? '']);
}
