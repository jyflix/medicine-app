/// Who is using the app. Each role gets its own home, colours and permissions.
enum Role {
  customer('Customer'),
  shopkeeper('Shopkeeper'),
  rider('Delivery partner'),
  admin('Admin'),
  support('Support');

  const Role(this.label);
  final String label;
}

enum UserStatus {
  active('Active'),

  /// Signed up as shopkeeper or rider and waiting for an admin to approve.
  pending('Waiting for approval'),
  blocked('Blocked');

  const UserStatus(this.label);
  final String label;
}

/// How a medicine comes. Drives the pack artwork.
enum DosageForm {
  tablet('Tablet'),
  capsule('Capsule'),
  syrup('Syrup'),
  cream('Cream'),
  drops('Drops'),
  injection('Injection'),
  inhaler('Inhaler'),
  sachet('Sachet'),
  spray('Spray'),
  device('Device'),
  care('Care');

  const DosageForm(this.label);
  final String label;
}

/// Languages a dose can be written in besides English.
enum DoseLanguage {
  hindi('हिन्दी', 'Hindi'),
  kannada('ಕನ್ನಡ', 'Kannada'),
  tamil('தமிழ்', 'Tamil'),
  telugu('తెలుగు', 'Telugu');

  const DoseLanguage(this.label, this.english);

  /// What it is called by the people who speak it.
  final String label;
  final String english;
}

/// Which list of the Drugs Rules, 1945 a medicine is on. It decides what the pharmacy has to see
/// and to write down before it hands one over.
enum Schedule {
  none('Without prescription'),
  h('Schedule H'),

  /// Some antibiotics, medicines for tuberculosis and ones that people can come to depend on.
  /// They have a register of their own, which also says where the doctor is.
  h1('Schedule H1'),

  /// Strong stimulants, sedatives and others that are easily misused.
  x('Schedule X');

  const Schedule(this.label);
  final String label;

  bool get needsRx => this != none;

  /// Whether the register needs the patient, the doctor and the doctor's address for it.
  bool get namesDoctor => this == h1 || this == x;

  /// Handed over in the shop only, never by a rider. G.S.R. 220(E) of 26 March 2020 lets
  /// pharmacies in India bring medicines to the door, and leaves out these two. Where the rules
  /// are different, this is the line to change.
  bool get counterOnly => this == h1 || this == x;
}

/// The life of an order, in the order it happens.
enum OrderStatus {
  placed('Order placed'),
  accepted('Accepted'),
  packed('Packed'),
  pickedUp('On the way'),
  arrived('At your door'),
  delivered('Delivered'),
  cancelled('Cancelled'),

  /// The rider could not hand it over and brought it back.
  returned('Returned');

  const OrderStatus(this.label);
  final String label;

  bool get isOpen => index < delivered.index;
  bool get isDone => !isOpen;
  bool get isFailed => this == cancelled || this == returned;
}

enum OrderChannel {
  app('App'),

  /// Billed over the counter to a walk-in customer.
  counter('Counter'),

  /// Somebody rang up, or stood at the counter and wanted it brought home.
  phone('Phone');

  const OrderChannel(this.label);
  final String label;
}

enum PayMethod {
  cash('Cash'),
  upi('UPI'),
  card('Card'),
  wallet('Wallet');

  const PayMethod(this.label);
  final String label;
}

enum PayStatus {
  due('To pay'),
  paid('Paid'),
  refunded('Refunded');

  const PayStatus(this.label);
  final String label;
}

/// How money goes back to whoever paid it.
enum RefundWay {
  wallet('Wallet', 'to the wallet'),
  cash('Cash', 'in cash'),
  upi('UPI', 'by UPI'),
  card('Card', 'to the card');

  const RefundWay(this.label, this.phrase);

  /// The way back for money that came in by [method].
  factory RefundWay.of(PayMethod method) => values.byName(method.name);

  final String label;

  /// After an amount, as in "₹40 in cash".
  final String phrase;
}

enum SlotKind {
  express('Express'),
  scheduled('Scheduled');

  const SlotKind(this.label);
  final String label;
}

/// Whether somebody who got packs of a recalled batch knows about it.
enum Told {
  no('Not told yet'),

  /// A message went to their app. They have not opened it, as far as we know.
  sent('Message sent'),

  /// They opened the message, or the shop spoke to them.
  yes('Told');

  const Told(this.label);
  final String label;
}

enum RxStatus {
  pending('Being checked'),
  approved('Approved'),
  rejected('Not accepted');

  const RxStatus(this.label);
  final String label;
}

enum CouponKind {
  percent('Percent off'),
  flat('Amount off'),
  freeDelivery('Free delivery');

  const CouponKind(this.label);
  final String label;
}

/// Which running balance a [LedgerEntry] belongs to.
enum LedgerKind {
  /// Customer wallet, in minor units.
  wallet,

  /// Loyalty points, as a count.
  points,

  /// What the shop owes a rider, in minor units.
  earning,

  /// Cash a rider collected and has not handed over yet, in minor units.
  cash,
}

enum ThreadKind { order, support }

enum TicketStatus {
  open('Open'),
  waiting('Waiting for customer'),
  resolved('Resolved');

  const TicketStatus(this.label);
  final String label;
}

enum TicketPriority {
  low('Low'),
  normal('Normal'),
  high('High');

  const TicketPriority(this.label);
  final String label;
}

enum DoseState {
  taken('Taken'),
  skipped('Skipped');

  const DoseState(this.label);
  final String label;
}

enum MealTiming {
  any('Any time'),
  before('Before food'),
  after('After food'),
  withFood('With food');

  const MealTiming(this.label);
  final String label;
}

enum VehicleType {
  scooter('Scooter'),
  motorbike('Motorbike'),
  bicycle('Bicycle');

  const VehicleType(this.label);
  final String label;
}

enum NoticeKind { order, prescription, offer, reminder, wallet, chat, stock, account, system }
