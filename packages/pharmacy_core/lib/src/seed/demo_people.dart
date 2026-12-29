// The people in the demo: who has an account, where they live and which road leads there, the
// doctors, and what the others buy, write and ask.

import '../engine/engine.dart';
import '../enums.dart';
import '../geo.dart';
import '../models/orders.dart';
import '../models/people.dart';
import '../rules.dart';

/// Password of every demo account.
const demoPassword = 'demo123';

/// The phone number behind each one-tap demo button.
const demoLogins = <Role, String>{
  Role.customer: '55500 00001',
  Role.shopkeeper: '55500 00002',
  Role.rider: '55500 00003',
  Role.admin: '55500 00004',
  Role.support: '55500 00005',
};

/// Whose account that is, also after somebody changed its phone number or password.
const demoIds = <Role, String>{
  Role.customer: demoCustomerId,
  Role.shopkeeper: demoShopkeeperId,
  Role.rider: demoRiderId,
  Role.admin: demoAdminId,
  Role.support: demoSupportId,
};

/// Whether [phone] belongs to somebody in the demo. Indian mobile numbers never start with a
/// five, so nobody real is behind these, and the app does not offer to call them.
bool isDemoPhone(String phone) => phoneKey(phone).startsWith('55500');

/// Ananya Rao, the customer whom most of the demo is about.
const demoCustomerId = 'usr_ananya';

/// Ravi Shenoy, the pharmacist behind the counter.
const demoShopkeeperId = 'usr_ravi';

/// Santhosh Naik, one of the three riders.
const demoRiderId = 'usr_santhosh';

/// Nandini Bhat, who runs the pharmacy.
const demoAdminId = 'usr_nandini';

/// Farah Sheikh, who answers the tickets.
const demoSupportId = 'usr_farah';

/// Riders without a demo button, in the order the autopilot gives them work. The last one
/// still waits for an admin's approval.
const demoOtherRiders = ['usr_faizan', 'usr_kiran', 'usr_mohit'];

/// Accounts an admin has not approved yet.
const demoApplicants = ['usr_mohit', 'usr_divya'];

/// The other customers, whom the autopilot shops for.
final List<String> demoNeighbours = [
  for (final d in _doors)
    if (d.userId != demoCustomerId) d.userId,
];

/// Neighbours who pay with a big note, for which the rider does not always have change.
const demoBigNotes = {'usr_meenakshi', 'usr_sunita'};

/// Where the shop buys. No such firm exists.
const demoWholesaler = 'Peepul Tree Distributors';

/// Where the shop is: on 100 Feet Road in Indiranagar, Bengaluru.
const demoShopAt = GeoPoint(12.9719, 77.6412);

/// Where the doctors in the demo work. Names and houses are invented.
const demoDoctors = <String, String>{
  'Dr. S. Hegde': '18, 12th Main, Indiranagar, Bengaluru 560038',
  'Dr. Anita Paul': '7, Domlur Layout, Bengaluru 560071',
  'Dr. Rekha Menon': '52, 80 Feet Road, Koramangala, Bengaluru 560034',
  'Dr. K. Srinivas': '3, Old Airport Road, Murugeshpalya, Bengaluru 560017',
};

/// What the doctor wrote on each built-in sample prescription, as packs to dispense, how to take
/// it, and whether that is bought once and not again. The artwork should show the same: the shop
/// fills baskets from this.
const samplePrescriptions =
    <String, ({String doctor, Map<String, int> packs, Map<String, Directions> how, bool once})>{
      'sample:1': (
        doctor: 'Dr. S. Hegde',
        packs: {'metformin-500': 4, 'telmisartan-40': 2, 'atorvastatin-10': 2},
        how: {
          'metformin-500': Directions(morning: 1, night: 1, days: 30),
          'telmisartan-40': Directions(morning: 1, days: 30),
          'atorvastatin-10': Directions(night: 1, days: 30),
        },
        once: false,
      ),
      'sample:2': (
        doctor: 'Dr. Anita Paul',
        packs: {'azithromycin-500': 1, 'cetirizine-10': 1},
        how: {
          'azithromycin-500': Directions(morning: 1, days: 5),
          'cetirizine-10': Directions(night: 1, days: 10),
        },
        once: true,
      ),
      'sample:3': (
        doctor: 'Dr. K. Srinivas',
        packs: {'salbutamol-inhaler': 1},
        how: {'salbutamol-inhaler': Directions(note: '2 puffs when needed')},
        once: false,
      ),
    };

/// Who wrote [rx] and where they work, the way the demo's pharmacist reads it off the paper.
({String name, String address}) demoDoctorOn(Prescription rx) {
  final printed = samplePrescriptions[rx.photos.firstOrNull]?.doctor ?? demoDoctors.keys.first;
  final name = rx.doctorName.isEmpty ? printed : rx.doctorName;
  return (name: name, address: demoDoctors[name] ?? demoDoctors.values.first);
}

/// A photo reference that spells out what is on the paper, for the app to paint: the doctor,
/// for how long, then each medicine and how to take it.
String demoPaper(String doctor, String days, List<(String medicine, String dose)> lines) =>
    'sample:${[
      doctor,
      days,
      for (final (medicine, dose) in lines) ...[medicine, dose],
    ].join('|')}';

/// What people like to add to an order on prescription, whether the doctor wrote it down or not.
const demoExtras = ['cetirizine-10', 'pantoprazole-40', 'azithromycin-500'];

/// Things people buy together without a prescription, in packs.
const demoBaskets = <Map<String, int>>[
  {'paracetamol-650': 2, 'ors-orange': 4},
  {'throat-lozenges-8': 2, 'nasal-spray-10': 1, 'vitamin-c-500': 1},
  {'cough-syrup-100': 1, 'paracetamol-650': 1},
  {'baby-wipes-72': 2, 'moisturiser-lotion-200': 1},
  {'antacid-gel-170': 1, 'ors-orange': 2},
  {'bandage-roll': 2, 'antiseptic-liquid-100': 1},
  {'multivitamin-30': 1, 'vitamin-c-500': 2},
  {'digital-thermometer': 1, 'paracetamol-650': 1, 'ors-orange': 6},
  {'glucometer-strips-50': 1},
  {'eye-drops-10': 1, 'saline-nasal-drops-10': 1},
  {'zinc-20': 1, 'ors-orange': 5},
  {'clotrimazole-cream-15': 1, 'antiseptic-liquid-100': 1},
  {'moisturiser-lotion-200': 2},
  {'antacid-gel-170': 1, 'paracetamol-650': 1},
  {'vitamin-d3-60k': 1, 'multivitamin-30': 1},
  {'baby-wipes-72': 3, 'zinc-20': 1},
  {'paracetamol-650': 1, 'bandage-roll': 1},
  {'nasal-spray-10': 1, 'cough-syrup-100': 1},
  {'bp-monitor': 1},
];

/// Notes customers leave for the shop and the rider.
const demoOrderNotes = [
  'Please ring the bell once.',
  'Call me when you reach the gate.',
  'Leave it with the security guard if I am out.',
  'The entrance is on the side street.',
  'The lift is slow, the stairs are quicker.',
  'Please send the bill as well.',
];

/// What customers write under their stars.
const demoComments = <int, List<String>>{
  5: [
    'Reached before I expected.',
    'Polite rider and neat packing.',
    'Everything was sealed and in date.',
    'Called before coming up, very considerate.',
    'Saved me a trip in the rain.',
    'Quick and no fuss, as always.',
    'Found my flat without a single call.',
    'Much easier than standing in a queue.',
    'Good prices and a proper bill.',
    'My parents can order on their own now.',
  ],
  4: [
    'Good overall, the bag was a little crushed.',
    'Came on time, but the bill was missing from the bag.',
    'Nice service. More brands would help.',
    'Smooth delivery. A smaller bag would do.',
    'All good, though I had to come down to the gate.',
  ],
  3: [
    'He went to the wrong floor first.',
    'Had to explain the address twice.',
    'The medicines were fine, but one strip was bent.',
  ],
  2: ['The bag was wet from the rain.', 'Two calls to find a gate that is on the map.'],
};

/// Questions that customers bring to support or to the pharmacist, and what each of them says once
/// it is answered.
const demoQuestions = <({String topic, String subject, String text, String then})>[
  (
    topic: 'Payment',
    subject: 'Bill with my shop name',
    text: 'I buy these for my staff. Can the bill have my shop name on it?',
    then: 'Joshi Stationers, New Thippasandra. Thank you.',
  ),
  (
    topic: 'Payment',
    subject: 'Credit not showing',
    text: 'You promised me ₹200 for the late delivery, but I do not see it in the app.',
    then: 'It is there now. Can I use it for half of an order?',
  ),
  (
    topic: 'Delivery',
    subject: 'Moving house next week',
    text: 'We are moving to the next lane. Do I need a new account?',
    then: 'I have added the new address. Thank you.',
  ),
  (
    topic: 'Delivery',
    subject: 'Orders late at night',
    text: 'My father sometimes needs something after eleven. Do you still deliver then?',
    then: 'That is good to know. Thank you.',
  ),
  (
    topic: 'Payment',
    subject: 'Two codes on one order',
    text: 'Can I use two coupon codes together?',
    then: 'Alright, one at a time then.',
  ),
  (
    topic: 'Delivery',
    subject: 'Map pin is across the road',
    text: 'The pin for my flat is on the wrong side of the road. Can I move it?',
    then: 'Done, the pin is at my gate now.',
  ),
  (
    topic: 'Payment',
    subject: 'When do points arrive',
    text: 'My last order was yesterday. When do I get the points for it?',
    then: 'I can see them now. Thank you.',
  ),
  (
    topic: 'Order',
    subject: 'Bigger bottle',
    text: 'Could you stock the larger bottle of antacid gel?',
    then: 'Thank you. I will look out for it.',
  ),
  (
    topic: pharmacistTopic,
    subject: 'Walking stick',
    text: 'Do you have a walking stick for my father? He is 1.7 metres tall.',
    then: 'Yes please, and tell me when it is here.',
  ),
  (
    topic: pharmacistTopic,
    subject: 'Digital thermometer',
    text: 'I have a question about Digital thermometer. Does it come with a battery?',
    then: 'Thank you, that helps.',
  ),
  (
    topic: pharmacistTopic,
    subject: 'Paracetamol syrup 250',
    text: 'I have a question about Paracetamol syrup 250. How much for my son, 4 years old, 15 kg?',
    then: 'Thank you. I am waiting for the call.',
  ),
  (
    topic: 'Account',
    subject: 'New phone number',
    text: 'I have a new number. How do I change it without losing my orders?',
    then: 'That worked, and everything is still there.',
  ),
];

/// An address in the demo, together with the road to it.
typedef _Door = ({
  String id,
  String userId,
  String label,
  String recipient,
  String phone,
  String line1,
  String line2,
  String landmark,
  String pincode,

  /// The way there from the shop, as an encoded polyline with five decimals.
  String road,
});

/// Every address in the demo. Names and house numbers are invented; the roads are real.
///
/// Road geometry © OpenStreetMap contributors, https://www.openstreetmap.org/copyright, available
/// under the Open Database License (ODbL), https://opendatacommons.org/licenses/odbl/1-0/. It keeps
/// that licence. Worked out once with the OSRM demo server and simplified to within 3 metres.
const _doors = <_Door>[
  (
    id: 'adr_home',
    userId: 'usr_ananya',
    label: 'Home',
    recipient: 'Ananya Rao',
    phone: '55500 00001',
    line1: 'Flat 3B, Jasmine Court, 10th Main',
    line2: 'Jeevan Bima Nagar',
    landmark: 'Opposite the playground',
    pincode: '560075',
    road: r'kqdnAoh{xM?GhIQOiJBIYqYzHy@@cAz@uJl@mDn@aFpBgWn@eKxAJGnAJ@',
  ),
  (
    id: 'adr_work',
    userId: 'usr_ananya',
    label: 'Work',
    recipient: 'Ananya Rao',
    phone: '55500 00001',
    line1: '4th Floor, Prism House',
    line2: 'Church Street',
    landmark: 'Lift is behind the bookshop',
    pincode: '560001',
    road:
        r'kqdnAoh{xM?GpIQ@P{q@rAn@pp@GbD}@jRBNHTb@f@`@\VZ~@`CXd@t@p@~BlAbErCrAzAlFvJpCxFtAhFZv'
        r'C@`A{@^aJ?MpBUjBuGdYnE`AuJjb@zKpCRV|Bd@cAdHSEYA',
  ),
  (
    id: 'adr_amma',
    userId: 'usr_ananya',
    label: 'Amma',
    recipient: 'Lakshmi Rao',
    phone: '55500 00031',
    line1: '14, Ramakrishna Road',
    line2: 'Cox Town',
    landmark: 'Next to the flower shop',
    pincode: '560005',
    road:
        r'kqdnAoh{xM?GpIQ@P_vAnCiCeKsNqAq@@gWmBUFGFq@hGuAjOcAxGc@jFcBpMC~@cBpM_BbPv@jCVrAFh@J|'
        r'Dm@rC{BbH_AbBq@v@}A|BWU',
  ),
  (
    id: 'adr_rohan',
    userId: 'usr_rohan',
    label: 'Home',
    recipient: 'Rohan Shetty',
    phone: '55500 00011',
    line1: '21, 2nd Cross, Domlur Layout',
    line2: 'Domlur',
    landmark: 'Near the water tank',
    pincode: '560071',
    road: r'kqdnAoh{xM?GtSc@|@xXnGb@pIzKfVuSrAaA^BOfC_@zEEA',
  ),
  (
    id: 'adr_zoya',
    userId: 'usr_zoya',
    label: 'Home',
    recipient: 'Zoya Ansari',
    phone: '55500 00012',
    line1: '8, Robertson Road',
    line2: 'Frazer Town',
    landmark: 'Blue gate',
    pincode: '560005',
    road:
        r'kqdnAoh{xM?GpIQ@PouAlCfFbRb@xBRfBV`Ir@`LZrAdBbDIJT`ED~AE~@oBnPDfCn@bMD`@p@pBUZQFyC\y'
        r'Ev@qBNoEAoKU]@m@LGH?n@p@bJLj@r@bA^P@TAROX_@ZYK}@?oFa@oGAgGZcANsMfF}DlBm@f@qA|BZh@zAz'
        r'@CHcAe@g@c@Sd@WbBK`@oHxINL',
  ),
  (
    id: 'adr_thomas',
    userId: 'usr_thomas',
    label: 'Home',
    recipient: 'Thomas Mathew',
    phone: '55500 00013',
    line1: 'Tamarind Villa, Milton Street',
    line2: 'Cooke Town',
    landmark: 'Beside the park',
    pincode: '560005',
    road:
        r'kqdnAoh{xM?GpIQ@P_vAnCiCeKsP{A}RwAwBYyEoAqAc@gAQ_CGgA@c@Vc@LiBnAs@TKPc@|Ak@`AcBdA{Jz'
        r'FoCrAwJfEkEtCcA\u@NICYJmFbMpDrE@PvAnBb@fAd@lBvCpUP~BP~Dd@hFHTUFoA]QFoBdHiBg@_AJwBq@@'
        r'C',
  ),
  (
    id: 'adr_sunita',
    userId: 'usr_sunita',
    label: 'Home',
    recipient: 'Sunita Reddy',
    phone: '55500 00014',
    line1: '32, 3rd Main, Nagavarapalya',
    line2: 'CV Raman Nagar',
    landmark: 'Second floor, no lift',
    pincode: '560093',
    road:
        r'kqdnAoh{xM?GpIQ@P_vAnCiCeKyJm]oDoKiFsNsN}_@NGH_@PqBvAyRP}C@mBVq@rAaBP[`AcCbELdC@rM@J'
        r'KTDKbCX@',
  ),
  (
    id: 'adr_harish',
    userId: 'usr_harish',
    label: 'Home',
    recipient: 'Harish Murthy',
    phone: '55500 00015',
    line1: '47, 1st Main Road',
    line2: 'Murugeshpalya',
    landmark: 'Above the tailor shop',
    pincode: '560017',
    road:
        r'kqdnAoh{xM?GhIQOiJBIYqYzHy@XMfC_@hDw@R?xAi@zAcAp@s@HGT?ZGl@g@b@F~BU~BARBvA^rAD|DYzLj'
        r'@f@eJ|@qd@VeFNuF?qAc@eEG}AJ?p@~HK`FUrE~@NdBv@nBn@lEz@D`AZB?B',
  ),
  (
    id: 'adr_meenakshi',
    userId: 'usr_meenakshi',
    label: 'Home',
    recipient: 'Meenakshi Iyer',
    phone: '55500 00016',
    line1: '9, Yellamma Koil Street',
    line2: 'Halasuru',
    landmark: 'Behind the temple',
    pincode: '560008',
    road: r'kqdnAoh{xM?GpIQ@P{q@rAn@pp@GbD}@jRLd@|A`B~@`CXd@ONwAmDwAsAq@pFDLQvAIvAB|@^A',
  ),
  (
    id: 'adr_gurpreet',
    userId: 'usr_gurpreet',
    label: 'Home',
    recipient: 'Gurpreet Singh',
    phone: '55500 00017',
    line1: 'Flat 402, Silver Oak Heights, 80 Feet Road',
    line2: 'Koramangala',
    landmark: 'Next to the petrol bunk',
    pincode: '560034',
    road:
        r'kqdnAoh{xM?G`dAmBnAFvBZxALdFTpABfEK`E@fHPf@Ff@PnP`I`C|@x@N^@d@EXKv@c@nBoBt@eAz@y@j@W'
        r'`AQt@?n@Dx@X`Bx@xe@|VrChB`BjBl@bAf@xA`@tBFx@EbLFlFCzDB`Ad@~Bn@dBlAlCfA|AnF}EpBwBvGqG'
        r'CC',
  ),
  (
    id: 'adr_pooja',
    userId: 'usr_pooja',
    label: 'Home',
    recipient: 'Pooja Patil',
    phone: '55500 00018',
    line1: '63, 12th A Cross',
    line2: 'Kaggadasapura',
    landmark: 'Lane after the bakery',
    pincode: '560093',
    road:
        r'kqdnAoh{xM?GpIQ@P_vAnCiCeKyJm]oDoKiFsNsN}_@NGH_@PqBvAyRP}C@mBVq@rAaBP[`AcCbELdC@rM@J'
        r'KPwGNoBb@aD@s@Ew@Qk@iCsE]_B[qBAeAF}AXeCZy@pAqGhAuGfBsH\yClAXCJ',
  ),
  (
    id: 'adr_maria',
    userId: 'usr_maria',
    label: 'Home',
    recipient: 'Maria Fernandes',
    phone: '55500 00019',
    line1: '5, Serpentine Street',
    line2: 'Richmond Town',
    landmark: 'Opposite the school',
    pincode: '560025',
    road:
        r'kqdnAoh{xM?GpIQ@P{q@rAn@pp@GbD}@jRLd@|A`BtAdDx@r@~BlAbErCrAzAlFvJpCxFtAhFVtBLrD\`@\L'
        r'`CCZPnQx]Xt@b@lJRhATf@j@n@hBxAf@p@rAxL~ArL~@|JxE@pAHrC^r@kALJ',
  ),
  (
    id: 'adr_vikram',
    userId: 'usr_vikram',
    label: 'Shop',
    recipient: 'Vikram Joshi',
    phone: '55500 00020',
    line1: '118, 8th Main Road',
    line2: 'New Thippasandra',
    landmark: 'Ground floor, stationery shop',
    pincode: '560075',
    road: r'kqdnAoh{xM?GhIQOiJBIYqYgH|@MHwARiCL@wBZoA|AqDN}@LaBOkCOoAAaAl@aFNgDuGQ?A',
  ),
  (
    id: 'adr_lalitha',
    userId: 'usr_lalitha',
    label: 'Home',
    recipient: 'Lalitha Subramaniam',
    phone: '55500 00021',
    line1: 'Flat 101, Copper Beech, 80 Feet Road',
    line2: 'Indiranagar',
    landmark: 'Ramp at the side entrance',
    pincode: '560038',
    road: r'kqdnAoh{xM?GpIQ@PyUf@GaLQyOG[GsCB]kIR?H',
  ),
  (
    id: 'adr_aditya',
    userId: 'usr_aditya',
    label: 'Home',
    recipient: 'Aditya Bose',
    phone: '55500 00022',
    line1: '26, 3rd Main Road',
    line2: 'Ejipura',
    landmark: 'Behind the bus stop',
    pincode: '560047',
    road:
        r'kqdnAoh{xM?G`dAmBnAFvBZxALdFTpABfEK`E@fHPf@Ff@PnP`I`C|@x@N^@d@EXKv@c@nBoBt@eAz@y@j@W'
        r'`AQnA@f@JhCjAxe@|VrChBt@t@`ArAVd@f@xA`@tBFx@EbLFlFCzDB`Ap@|Cz@tBlAbCx@dAOL{@gAq@mAwA'
        r'qDk@cCiDx@s@J?B',
  ),
];

/// Road points from the shop to each door, by address id.
final Map<String, List<GeoPoint>> _roads = {for (final d in _doors) d.id: _decode(d.road)};

/// Reads a road that is written as an encoded polyline, the format that most routing services
/// speak. Each number is the change from the one before, in steps of 0.00001 degrees and with five
/// bits to a character.
List<GeoPoint> _decode(String road) {
  final points = <GeoPoint>[];
  var at = 0, lat = 0, lng = 0;
  int change() {
    var value = 0, shift = 0, chunk = 0;
    do {
      chunk = road.codeUnitAt(at++) - 63;
      value |= (chunk & 0x1f) << shift;
      shift += 5;
    } while (chunk >= 0x20);
    return value.isOdd ? -(value >> 1) - 1 : value >> 1;
  }

  while (at < road.length) {
    lat += change();
    lng += change();
    points.add(GeoPoint(lat / 1e5, lng / 1e5));
  }
  return points;
}

/// Follows real roads from the shop to the demo addresses, and makes up a believable way
/// to anywhere else.
List<GeoPoint> demoPlanner(GeoPoint from, GeoPoint to) {
  const nearKm = 0.06;
  if (from.kmTo(demoShopAt) <= nearKm) {
    for (final road in _roads.values) {
      if (road.last.kmTo(to) <= nearKm) return road.last == to ? road : [...road, to];
    }
  }
  return streetPath(from, to);
}

/// Every address in the demo as a record. Ananya has three, and each of the neighbours has one.
List<Address> demoAddresses() => [
  for (final d in _doors)
    Address(
      id: d.id,
      userId: d.userId,
      label: d.label,
      recipient: d.recipient,
      phone: d.phone,
      line1: d.line1,
      line2: d.line2,
      landmark: d.landmark,
      city: 'Bengaluru',
      pincode: d.pincode,
      at: _roads[d.id]!.last,
      isDefault: d.id == 'adr_home' || d.userId != demoCustomerId,
    ),
];

/// Everyone with an account, the demo logins first. Riders' ratings are filled in from
/// their deliveries.
List<AppUser> demoPeople(DateTime now) {
  DateTime ago(int days) => DateTime(now.year, now.month, now.day - days, 10, 20);
  AppUser staff(String id, Role role, String name, String phone, {int days = 90}) => AppUser(
    id: id,
    role: role,
    name: name,
    phone: phone,
    email: '${name.split(' ').first.toLowerCase()}@example.com',
    createdAt: ago(days),
  );
  AppUser rider(String id, String name, String phone, RiderInfo info, {int days = 80}) =>
      staff(id, Role.rider, name, phone, days: days).copyWith(rider: () => info);

  return [
    AppUser(
      id: demoCustomerId,
      role: Role.customer,
      name: 'Ananya Rao',
      phone: demoLogins[Role.customer]!,
      email: 'ananya@example.com',
      favourites: const [
        'ors-orange',
        'paracetamol-650',
        'moisturiser-lotion-200',
        'vitamin-c-500',
        'baby-wipes-72',
      ],
      patients: [
        Patient(
          id: 'pat_lakshmi',
          name: 'Lakshmi Rao',
          relation: 'Mother',
          birthYear: now.year - 68,
          bloodGroup: 'B+',
          allergies: const ['Penicillin'],
          conditions: const ['Type 2 diabetes', 'High blood pressure'],
        ),
        Patient(
          id: 'pat_karthik',
          name: 'Karthik Rao',
          relation: 'Husband',
          birthYear: now.year - 38,
          bloodGroup: 'O+',
        ),
        Patient(
          id: 'pat_vihaan',
          name: 'Vihaan Rao',
          relation: 'Son',
          birthYear: now.year - 7,
          bloodGroup: 'B+',
          allergies: const ['Peanuts'],
          conditions: const ['Asthma'],
        ),
      ],
      referralCode: 'ANAN214',
      confirmedAt: ago(44),
      createdAt: ago(45),
    ),
    staff(demoShopkeeperId, Role.shopkeeper, 'Ravi Shenoy', demoLogins[Role.shopkeeper]!),
    rider(
      demoRiderId,
      'Santhosh Naik',
      demoLogins[Role.rider]!,
      const RiderInfo(
        vehicle: VehicleType.scooter,
        plate: 'KA 03 DEMO 1',
        licenceNo: 'KA03-DEMO-0001',
        online: true,
        at: GeoPoint(12.97212, 77.64127),
      ),
    ),
    staff(demoAdminId, Role.admin, 'Nandini Bhat', demoLogins[Role.admin]!, days: 91),
    staff(demoSupportId, Role.support, 'Farah Sheikh', demoLogins[Role.support]!),
    rider(
      demoOtherRiders[0],
      'Faizan Ahmed',
      '55500 00006',
      const RiderInfo(
        vehicle: VehicleType.motorbike,
        plate: 'KA 53 DEMO 2',
        licenceNo: 'KA53-DEMO-0002',
        online: true,
      ),
    ),
    rider(
      demoOtherRiders[1],
      'Kiran Gowda',
      '55500 00007',
      const RiderInfo(
        vehicle: VehicleType.scooter,
        plate: 'KA 01 DEMO 3',
        licenceNo: 'KA01-DEMO-0003',
        online: true,
      ),
    ),
    rider(
      demoOtherRiders[2],
      'Mohit Verma',
      '55500 00008',
      const RiderInfo(vehicle: VehicleType.bicycle),
      days: 1,
    ).copyWith(status: UserStatus.pending),
    staff(
      'usr_divya',
      Role.shopkeeper,
      'Divya Kulkarni',
      '55500 00009',
      days: 2,
    ).copyWith(status: UserStatus.pending),
    for (final (i, d) in _doors.where((d) => d.userId != demoCustomerId).indexed)
      AppUser(
        id: d.userId,
        role: Role.customer,
        name: d.recipient,
        phone: d.phone,
        patients: [?_family[d.userId]],
        referralCode: '${d.recipient.toUpperCase().substring(0, 4)}${310 + i * 47}',
        referredBy: d.userId == 'usr_rohan' ? demoCustomerId : null,
        // Nobody has checked the newest one yet.
        confirmedAt: d.userId == _newest ? null : ago((_joinedLately[d.userId] ?? 48 + i * 3) - 1),
        createdAt: ago(_joinedLately[d.userId] ?? 48 + i * 3),
      ),
  ];
}

/// Days since the newest customers joined. Everyone else was there from the start.
const _joinedLately = {'usr_rohan': 30, _newest: 18};

/// The customer who joined last.
const _newest = 'usr_aditya';

/// Whom some of the neighbours buy for besides themselves.
const _family = {
  'usr_sunita': Patient(
    id: 'pat_ishaan',
    name: 'Ishaan Reddy',
    relation: 'Son',
    allergies: ['Sulfa medicines'],
  ),
  'usr_lalitha': Patient(
    id: 'pat_mani',
    name: 'Mani Subramaniam',
    relation: 'Husband',
    conditions: ['High blood pressure', 'Type 2 diabetes'],
  ),
};
