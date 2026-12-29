// The fixed choices in the models. JSON holds the name of a value, such as `pickedUp`, so a value
// has to keep its name. People read the `label`.

/// Who is using the app. Each role gets its own home, colours and permissions.
enum Role {
  /// Orders medicines, keeps prescriptions and sets reminders.
  customer('Customer'),

  /// The pharmacist, and whoever else stands behind the counter. Besides the customer, only this
  /// role sees prescriptions.
  shopkeeper('Shopkeeper'),

  /// Collects packed orders and brings them to the door.
  rider('Rider'),

  /// The owner: settings, coupons, money and accounts. Can also do a shopkeeper's work, except
  /// check prescriptions.
  admin('Admin'),

  /// Answers tickets and can give money back.
  support('Support');

  const Role(this.label);
  final String label;
}

/// Whether an account may be used. After somebody has signed up, only an admin changes this.
enum UserStatus {
  active('Active'),

  /// Signed up as shopkeeper or rider and waiting for an admin to approve.
  pending('Waiting for approval'),

  /// Shut out by an admin, who also does this to turn an application down. They cannot sign in,
  /// and every command is refused.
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

  /// No medicine at all, such as a thermometer.
  device('Device'),

  /// Everything else for the body, such as a lotion, a bandage or baby wipes.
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

  /// Most medicines that need a prescription.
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
  /// Waits for the shop to say yes.
  placed('Order placed'),

  /// The shop has said yes and fills the bag.
  accepted('Accepted'),

  /// The bag is closed and waits for the rider.
  packed('Packed'),

  /// The rider has the bag.
  pickedUp('On the way'),

  /// The rider is at the door and asks for the delivery code.
  arrived('At your door'),

  /// The customer has it. A sale over the counter starts here.
  delivered('Delivered'),

  /// Ended before it left the shop. An undone sale over the counter ends here too.
  cancelled('Cancelled'),

  /// The rider could not hand it over. The bag goes back to the shop, see `Order.comingBack`.
  returned('Returned');

  const OrderStatus(this.label);
  final String label;

  /// Whether it is still on its way to the customer, from [placed] to [arrived].
  bool get isOpen => index < delivered.index;

  /// Whether it is over, however it ended: delivered, cancelled or returned.
  bool get isDone => !isOpen;

  /// Whether it is over without a sale.
  bool get isFailed => this == cancelled || this == returned;
}

/// How an order reached the shop.
enum OrderChannel {
  app('App'),

  /// Billed over the counter to a walk-in customer.
  counter('Counter'),

  /// Somebody rang up, or stood at the counter and wanted it brought home.
  phone('Phone');

  const OrderChannel(this.label);
  final String label;
}

/// How an order is paid. Only the wallet pays inside the app, at the moment of ordering. With the
/// others the money goes to the rider at the door or straight to the shop.
enum PayMethod {
  cash('Cash'),
  upi('UPI'),
  card('Card'),
  wallet('Wallet');

  const PayMethod(this.label);
  final String label;
}

/// Whether the customer has paid for an order.
enum PayStatus {
  due('To pay'),
  paid('Paid'),

  /// All that was paid has gone back. After a refund of a part it stays [paid].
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

/// When somebody wants a delivery.
enum SlotKind {
  /// As soon as possible, for `ShopSettings.expressFee` on top. In the app only while the shop is
  /// open.
  express('Express'),

  /// In one of the windows that `slotsFrom` offers.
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

/// What a pharmacist has said about a prescription.
enum RxStatus {
  pending('Being checked'),
  approved('Approved'),

  /// The paper is no good. One that only lacks some medicines is still [approved], see
  /// `Prescription.lacks`.
  rejected('Not accepted');

  const RxStatus(this.label);
  final String label;
}

/// What a coupon takes off the bill. `Coupon.value` says how much.
enum CouponKind {
  percent('Percent off'),
  flat('Amount off'),
  freeDelivery('Free delivery');

  const CouponKind(this.label);
  final String label;
}

/// Which running balance a `LedgerEntry` belongs to.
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

/// What a conversation is about: one order, with the customer, the rider and the shop in it, or a
/// ticket for support or the pharmacist.
enum ThreadKind { order, support }

/// Whose turn it is in a ticket.
enum TicketStatus {
  /// Somebody of the team has to answer.
  open('Open'),

  /// Answered. It waits for whoever opened it, who can also be a rider or a shopkeeper.
  waiting('Waiting for customer'),

  /// Closed. A reply opens it again.
  resolved('Resolved');

  const TicketStatus(this.label);
  final String label;
}

/// How urgent a ticket is. The team sets it, and whoever opened the ticket never sees it.
enum TicketPriority {
  low('Low'),
  normal('Normal'),
  high('High');

  const TicketPriority(this.label);
  final String label;
}

/// Why somebody reports what another person wrote.
enum ReportReason {
  rude('Rude or hurtful'),
  medicine('Wrong about a medicine'),
  advertising('Advertising'),
  privateDetails('Private details'),

  /// Whoever chooses this has to say in their own words what it is.
  other('Something else');

  const ReportReason(this.label);
  final String label;
}

/// What somebody answered about a dose. A dose without an answer has no `DoseLog`.
enum DoseState {
  taken('Taken'),
  skipped('Skipped');

  const DoseState(this.label);
  final String label;
}

/// When to take a medicine, seen from the meals.
enum MealTiming {
  any('Any time'),
  before('Before food'),
  after('After food'),
  withFood('With food');

  const MealTiming(this.label);
  final String label;
}

/// What a rider rides.
enum VehicleType {
  scooter('Scooter'),
  motorbike('Motorbike'),
  bicycle('Bicycle');

  const VehicleType(this.label);
  final String label;
}

/// What a notice is about. It decides the icon beside it, and whether a pending or blocked account
/// can read it, see `seenBy`.
enum NoticeKind { order, prescription, offer, reminder, wallet, chat, stock, account, system }
