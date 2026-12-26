import 'enums.dart';
import 'geo.dart';
import 'json.dart';
import 'models/care.dart';
import 'models/catalog.dart';
import 'models/drawer.dart';
import 'models/orders.dart';
import 'models/people.dart';
import 'models/shop.dart';
import 'models/supply.dart';
import 'models/talk.dart';
import 'money.dart';
import 'rules.dart' show usualTimes;

/// Somewhere to send commands: the on-device engine in demo mode, or a server.
///
/// Every command either succeeds completely or throws an `AppFault` and changes nothing.
/// Results arrive in the local `Db` through sync, so screens rarely need the return value.
abstract interface class Rpc {
  Future<Object?> call(String method, [Json args]);
}

/// What the customer is asking for at checkout.
final class OrderDraft {
  const OrderDraft({
    required this.items,
    required this.addressId,
    required this.slot,
    required this.payMethod,
    this.couponCode,
    this.points = 0,
    this.useWallet = false,
    this.tip = Money.zero,
    this.prescriptionId,
    this.note = '',
    this.expectedTotal,
    this.payWith,
  });

  factory OrderDraft.fromJson(Json j) => OrderDraft(
    items: j.list('items', CartItem.fromJson),
    addressId: j.str('addressId'),
    slot: j.obj('slot', DeliverySlot.fromJson),
    payMethod: j.pick('payMethod', PayMethod.values),
    couponCode: j.strOrNull('couponCode'),
    points: j.integer('points', or: 0),
    useWallet: j.flag('useWallet', or: false),
    tip: j.money('tip', or: Money.zero),
    prescriptionId: j.strOrNull('prescriptionId'),
    note: j.str('note', or: ''),
    expectedTotal: j.moneyOrNull('expectedTotal'),
    payWith: j.moneyOrNull('payWith'),
  );

  final List<CartItem> items;
  final String addressId;
  final DeliverySlot slot;

  /// Cash, UPI and card are collected at the door. Wallet pays now and must cover the total.
  final PayMethod payMethod;
  final String? couponCode;
  final int points;
  final bool useWallet;
  final Money tip;

  /// Required when any item needs a prescription.
  final String? prescriptionId;
  final String note;

  /// The total on screen. If prices moved since, the order is refused with `price-changed`.
  final Money? expectedTotal;

  /// What the customer hands over at the door when they pay in cash, so that the rider can bring
  /// change. [notesFor] has what to choose from, and [cashProblem] what is wrong with an amount.
  /// Left alone for every other way to pay.
  final Money? payWith;

  Json toJson() => {
    'items': [for (final i in items) i.toJson()],
    'addressId': addressId,
    'slot': slot.toJson(),
    'payMethod': payMethod.name,
    if (couponCode != null) 'couponCode': couponCode,
    'points': points,
    'useWallet': useWallet,
    'tip': tip.minor,
    if (prescriptionId != null) 'prescriptionId': prescriptionId,
    'note': note,
    if (expectedTotal != null) 'expectedTotal': expectedTotal!.minor,
    if (payWith != null) 'payWith': payWith!.minor,
  };
}

extension PharmacyApi on Rpc {
  Future<T> _one<T>(String method, Json args, T Function(Json) read) async =>
      read(asJson(await call(method, args)));

  // ── Account (everyone) ────────────────────────────────────────────────────
  Future<void> updateProfile({String? name, String? phone, String? email}) =>
      call('updateProfile', {'name': ?name, 'phone': ?phone, 'email': ?email});
  Future<void> changePassword({required String current, required String next}) =>
      call('changePassword', {'current': current, 'next': next});

  /// Erases personal data. Refused while an order is still open.
  Future<void> deleteAccount(String password) => call('deleteAccount', {'password': password});

  /// Pass null to mark everything read.
  Future<void> readNotices([List<String>? ids]) => call('readNotices', {'ids': ?ids});
  Future<void> clearNotices() => call('clearNotices');

  // ── Customer ──────────────────────────────────────────────────────────────
  /// Creates when [Address.id] is empty, otherwise updates.
  Future<Address> saveAddress(Address address) =>
      _one('saveAddress', address.toJson(), Address.fromJson);
  Future<void> deleteAddress(String id) => call('deleteAddress', {'id': id});
  Future<void> savePatient(Patient patient) => call('savePatient', patient.toJson());
  Future<void> deletePatient(String id) => call('deletePatient', {'id': id});
  Future<void> toggleFavourite(String productId) => call('toggleFavourite', {'id': productId});

  Future<Order> placeOrder(OrderDraft draft) => _one('placeOrder', draft.toJson(), Order.fromJson);

  /// Customers may cancel until the bag is packed; the shop and admin until it is collected.
  Future<void> cancelOrder(String orderId, String reason) =>
      call('cancelOrder', {'id': orderId, 'reason': reason});

  /// Puts another prescription on an order that is still waiting, after the first one was
  /// turned down.
  Future<void> swapPrescription(String orderId, String prescriptionId) =>
      call('swapPrescription', {'id': orderId, 'prescriptionId': prescriptionId});
  Future<void> rateOrder(
    String orderId, {
    required int shopStars,
    required int riderStars,
    String comment = '',
  }) => call('rateOrder', {
    'id': orderId,
    'shopStars': shopStars,
    'riderStars': riderStars,
    'comment': comment,
  });

  /// Says whether something else will do for an item that the shop does not have ([Order.offer]).
  /// With yes it takes the place of that item, for the price that was offered. With no the item is
  /// left out.
  Future<void> answerOffer(String orderId, {required bool yes}) =>
      call('answerOffer', {'id': orderId, 'yes': yes});

  Future<void> reviewProduct(String productId, {required int stars, String text = ''}) =>
      call('reviewProduct', {'id': productId, 'stars': stars, 'text': text});

  Future<Prescription> addPrescription({
    required String patientName,
    required List<String> photos,
    String doctorName = '',
    String note = '',
  }) => _one('addPrescription', {
    'patientName': patientName,
    'photos': photos,
    'doctorName': doctorName,
    'note': note,
  }, Prescription.fromJson);
  Future<void> deletePrescription(String id) => call('deletePrescription', {'id': id});

  Future<Reminder> saveReminder(Reminder reminder) =>
      _one('saveReminder', reminder.toJson(), Reminder.fromJson);
  Future<void> deleteReminder(String id) => call('deleteReminder', {'id': id});

  /// Makes a reminder for everything on a prescription that has directions, or only for
  /// [productIds]. [times] are those for the morning, noon and night. Returns the ids, which
  /// [removeReminders] takes to undo it.
  Future<List<String>> startReminders(
    String prescriptionId, {
    String patientId = '',
    List<int> times = usualTimes,
    List<String>? productIds,
  }) => _one('startReminders', {
    'prescriptionId': prescriptionId,
    'patientId': patientId,
    'times': times,
    'productIds': ?productIds,
  }, (j) => j.strings('ids'));
  Future<void> removeReminders(List<String> ids) => call('removeReminders', {'ids': ids});

  /// Records a dose. Pass null for [state] to undo.
  Future<void> logDose(String reminderId, DateTime dueAt, DoseState? state) => call('logDose', {
    'id': reminderId,
    'dueAt': dueAt.millisecondsSinceEpoch,
    'state': ?state?.name,
  });
  Future<RefillPlan> saveRefill(RefillPlan plan) =>
      _one('saveRefill', plan.toJson(), RefillPlan.fromJson);
  Future<void> deleteRefill(String id) => call('deleteRefill', {'id': id});

  /// Adds test money. Works in demo mode only; a server refuses it.
  Future<void> addTestMoney(Money amount) => call('addTestMoney', {'amount': amount.minor});

  // ── Shopkeeper ────────────────────────────────────────────────────────────
  Future<void> setShopOpen(bool open) => call('setShopOpen', {'open': open});
  Future<void> acceptOrder(String orderId) => call('acceptOrder', {'id': orderId});
  Future<void> setLinePacked(String orderId, String productId, bool packed) =>
      call('setLinePacked', {'id': orderId, 'productId': productId, 'packed': packed});

  /// Takes an unavailable item off the order and adjusts the bill.
  Future<void> dropLine(String orderId, String productId) =>
      call('dropLine', {'id': orderId, 'productId': productId});

  /// Asks the customer whether [qty] of [insteadId] will do for an item that is not there. They
  /// have [offerOpenFor] to answer, and until then the bag cannot be closed. A new question about
  /// the same item replaces the first. [offerPreview] says what it would cost, and [offerProblem]
  /// why something cannot be offered.
  Future<void> offerInstead(String orderId, String productId, String insteadId, int qty) => call(
    'offerInstead',
    {'id': orderId, 'productId': productId, 'insteadId': insteadId, 'qty': qty},
  );

  /// Swaps the packs of an item that are recalled, or out of date before they arrive, for
  /// others from the shelf.
  Future<void> swapBatch(String orderId, String productId) =>
      call('swapBatch', {'id': orderId, 'productId': productId});
  Future<void> packOrder(String orderId) => call('packOrder', {'id': orderId});

  /// Opens a closed bag again, as long as it is in the shop. What was ticked stays ticked.
  Future<void> reopenBag(String orderId) => call('reopenBag', {'id': orderId});

  /// The bag of an order that could not be delivered is in the shop again. Everything in it goes
  /// back on the shelf, except the products in [waste], which are thrown away. [notForShelf] says
  /// which those should be.
  Future<void> bagIsBack(String orderId, {List<String> waste = const []}) =>
      call('bagIsBack', {'id': orderId, 'waste': waste});
  Future<void> assignRider(String orderId, String riderId) =>
      call('assignRider', {'id': orderId, 'riderId': riderId});
  Future<void> markPaid(String orderId, PayMethod method) =>
      call('markPaid', {'id': orderId, 'method': method.name});

  /// Writes to the customer on the order itself, and tells them.
  Future<void> setShopNote(String orderId, String note) =>
      call('setShopNote', {'id': orderId, 'note': note});

  /// Bills somebody at the counter. With the [customerId] of an account, the sale stands among
  /// their orders and earns points, and [patientId] is whom in their family it is for.
  ///
  /// [rxChecked] confirms the paper prescription was seen, and [doctorName] is who wrote it, for
  /// the prescription register. Ask `missingForRegister` what else it needs. [cancelOrder] takes
  /// a sale back for a day, and [refundOrder] gives money back at any time.
  Future<Order> counterSale({
    required List<CartItem> items,
    required PayMethod method,
    String customerId = '',
    String patientId = '',
    String customerName = '',
    String customerPhone = '',
    bool rxChecked = false,
    String doctorName = '',
    String doctorAddress = '',
  }) => _one('counterSale', {
    'items': [for (final i in items) i.toJson()],
    'method': method.name,
    'customerId': customerId,
    'patientId': patientId,
    'customerName': customerName,
    'customerPhone': customerPhone,
    'rxChecked': rxChecked,
    'doctorName': doctorName,
    'doctorAddress': doctorAddress,
  }, Order.fromJson);

  /// Takes an order for somebody who rang up, or who is at the counter and wants it brought home.
  /// It is accepted at once, and with [packed] the bag is closed already, so riders hear of it.
  ///
  /// It is for the account [customerId], or for the name and number on [address]. It goes to a
  /// place that the account has saved ([addressId], see [addressesOf]) or to [address]. The price
  /// is that of an order from the app, `quote(shop: ..., slot: slot.kind)`, without a smallest
  /// order. What is `counterOnly` cannot go. The reply has the code that the customer has to
  /// know at the door: tell them.
  Future<Order> phoneOrder({
    required List<CartItem> items,
    required PayMethod payMethod,
    required DeliverySlot slot,
    String customerId = '',
    String addressId = '',
    Address? address,
    bool rxChecked = false,
    String patientName = '',
    String doctorName = '',
    String note = '',
    Money? payWith,
    bool packed = false,
  }) => _one('phoneOrder', {
    'items': [for (final i in items) i.toJson()],
    'payMethod': payMethod.name,
    'payWith': ?payWith?.minor,
    'slot': slot.toJson(),
    'customerId': customerId,
    'addressId': addressId,
    'address': ?address?.toJson(),
    'rxChecked': rxChecked,
    'patientName': patientName,
    'doctorName': doctorName,
    'note': note,
    'packed': packed,
  }, Order.fromJson);

  /// Says that somebody has made sure that the account [customerId] is of whoever is reached at
  /// [phone]. Until then `isConfirmed` is false: what they buy at the counter or by phone only
  /// gets their name and number, does not show up in the account, and [addressesOf] is empty.
  Future<void> confirmNumber(String customerId, String phone) =>
      call('confirmNumber', {'customerId': customerId, 'phone': phone});

  /// The places that a customer has saved, the usual one first.
  Future<List<Address>> addressesOf(String customerId) async {
    final found = await call('addressesOf', {'customerId': customerId});
    return {'found': found}.list('found', Address.fromJson);
  }

  /// The orders that were finished from [from] until just before [to], a month at most. The
  /// phones of staff only have those of the last hundred days. With [onlyRx] it is only the
  /// ones for the prescription register, and with [refunds] also older ones that money went back
  /// for in that time.
  Future<List<Order>> pastOrders({
    required DateTime from,
    required DateTime to,
    bool onlyRx = false,
    bool refunds = false,
  }) async {
    final found = await call('pastOrders', {
      'from': from.millisecondsSinceEpoch,
      'to': to.millisecondsSinceEpoch,
      'onlyRx': onlyRx,
      'refunds': refunds,
    });
    return {'found': found}.list('found', Order.fromJson);
  }

  /// Whoever approves one that was approved before leaves out what stays as it is. A new one is
  /// good for 90 days unless [validDays] says something else, or for one order if it is [onceOnly].
  /// An order with a medicine on Schedule H1 is only packed once the prescription has both
  /// [doctorName] and [doctorAddress].
  ///
  /// [found] says for each product, by id, whether it is on the paper. Without it the answer is
  /// for everything on prescription in the order that waits, see [orderWaitingOn]. If something on
  /// that order is new to an approved paper, `approve: false` only says that this is not on it, and
  /// the paper stays good for the rest. An empty [found] turns the whole paper down.
  Future<void> reviewPrescription(
    String id, {
    required bool approve,
    String? note,
    String? doctorName,
    String? doctorAddress,
    List<CartItem>? suggested,
    int? validDays,
    bool? onceOnly,
    Map<String, bool>? found,
    Map<String, Directions>? directions,
  }) => call('reviewPrescription', {
    'id': id,
    'approve': approve,
    'note': ?note,
    'doctorName': ?doctorName,
    'doctorAddress': ?doctorAddress,
    if (suggested != null) 'suggested': [for (final i in suggested) i.toJson()],
    'validDays': ?validDays,
    'onceOnly': ?onceOnly,
    'found': ?found,
    if (directions != null)
      'directions': {for (final e in directions.entries) e.key: e.value.toJson()},
  });

  /// Creates when [Product.id] is empty, otherwise updates everything except stock.
  Future<Product> saveProduct(Product product) => _one('saveProduct', {
    ...product.toJson(),
    // A record leaves these out when there is nothing to say.
    'schedule': product.schedule.name,
    'cold': product.cold,
    'fromYears': product.fromYears,
    'alsoKnownAs': product.alsoKnownAs,
  }, Product.fromJson);
  Future<void> setProductActive(String id, bool active) =>
      call('setProductActive', {'id': id, 'active': active});
  Future<void> addStock(String productId, StockBatch batch) =>
      call('addStock', {'id': productId, 'batch': batch.toJson()});

  /// Sets a batch to a counted quantity. Zero removes it.
  Future<void> adjustStock(String productId, String batchNo, int qty, String reason) =>
      call('adjustStock', {'id': productId, 'batchNo': batchNo, 'qty': qty, 'reason': reason});

  /// Puts right what a pack of a batch cost, without GST. Null when nobody knows. Orders with packs
  /// for the wrong price get the right one too, so that [earnedOn] is right afterwards.
  Future<void> setCost(String productId, String batchNo, Money? cost) =>
      call('setCost', {'id': productId, 'batchNo': batchNo, 'cost': cost?.minor});

  /// Keeps what was ordered from a wholesaler, packs by product, so that a colleague can unpack
  /// it. With an [id] it changes an order that has not come yet.
  Future<Purchase> savePurchase(Map<String, int> packs, {String supplier = '', String? id}) =>
      _one('savePurchase', {
        'id': ?id,
        'supplier': supplier,
        'lines': [for (final e in packs.entries) CartItem(productId: e.key, qty: e.value).toJson()],
      }, Purchase.fromJson);

  /// For an order that is not coming. One that has arrived stays.
  Future<void> deletePurchase(String id) => call('deletePurchase', {'id': id});

  /// Puts everything that was in a box on the shelves, or nothing when something is wrong with
  /// one of the [items]. A product can come in several batches. [purchaseId] is the order it
  /// belongs to: what is missing is no longer on its way then. Ask [batchFault] about each batch
  /// first.
  Future<void> receiveStock(
    List<(String productId, StockBatch batch)> items, {
    String? purchaseId,
  }) => call('receiveStock', {
    'purchaseId': ?purchaseId,
    'items': [
      for (final (id, batch) in items) {'productId': id, 'batch': batch.toJson()},
    ],
  });

  /// Takes a batch out of the sale for good, also one that is sold out. Everybody with an account
  /// who got packs of it is told [reason] as it stands here.
  Future<void> recallBatch(String productId, String batchNo, String reason) =>
      call('recallBatch', {'id': productId, 'batchNo': batchNo, 'reason': reason});

  /// For a recall of the wrong batch. Everybody who was told hears that it was a mistake.
  Future<void> undoRecall(String productId, String batchNo) =>
      call('undoRecall', {'id': productId, 'batchNo': batchNo});

  /// Everybody who was handed packs of a batch, recalled or not, newest first and however long
  /// ago.
  Future<List<BatchBuyer>> whoGotBatch(String productId, String batchNo) async {
    final found = await call('whoGotBatch', {'id': productId, 'batchNo': batchNo});
    return {'found': found}.list('found', BatchBuyer.fromJson);
  }

  /// Notes that the shop has spoken to the customer of [orderId] about a recall, or takes that
  /// back.
  Future<void> setTold(String productId, String batchNo, String orderId, bool told) =>
      call('setTold', {'id': productId, 'batchNo': batchNo, 'orderId': orderId, 'told': told});
  Future<void> saveCategory(Category category) => call('saveCategory', category.toJson());
  Future<void> deleteCategory(String id) => call('deleteCategory', {'id': id});

  /// The rider handed over cash they collected.
  Future<void> settleCash(String riderId, Money amount) =>
      call('settleCash', {'riderId': riderId, 'amount': amount.minor});

  /// The shop paid a rider what it owed, [by] cash from the drawer or UPI.
  Future<void> payRider(String riderId, Money amount, {PayMethod by = PayMethod.cash}) =>
      call('payRider', {'riderId': riderId, 'amount': amount.minor, 'by': by.name});

  /// Keeps a count of the cash in the drawer, one for each day. Show what [drawerSince] says first
  /// and send it as [expected]: a sale in the meantime is refused with `changed`. [opening] is what
  /// was in it before the first sale, if that is not what the last count found.
  Future<DayClose> closeDay({
    required Money counted,
    Money? opening,
    Money? expected,
    String note = '',
  }) => _one('closeDay', {
    'counted': counted.minor,
    'opening': ?opening?.minor,
    'expected': ?expected?.minor,
    'note': note,
  }, DayClose.fromJson);

  /// Both in one go: the rider hands in all the [cash] they have, and is paid all the [pay] they
  /// earned. Refused as `changed` when these are no longer the right sums. [settleWords] says
  /// what changes hands.
  Future<void> settleRider(
    String riderId, {
    required Money cash,
    required Money pay,
    PayMethod by = PayMethod.cash,
  }) => call('settleRider', {
    'riderId': riderId,
    'cash': cash.minor,
    'pay': pay.minor,
    'by': by.name,
  });

  // ── Rider ─────────────────────────────────────────────────────────────────
  Future<void> setOnline(bool online) => call('setOnline', {'online': online});
  Future<void> takeJob(String orderId) => call('takeJob', {'id': orderId});
  Future<void> passJob(String orderId) => call('passJob', {'id': orderId});

  /// Tells the shop that the rider is there for everything they have to collect.
  Future<void> atCounter() => call('atCounter');

  /// [code] is on the shopkeeper's screen.
  Future<void> pickUp(String orderId, String code) => call('pickUp', {'id': orderId, 'code': code});
  Future<void> moveRider(GeoPoint at, {double heading = 0}) =>
      call('moveRider', {'at': at.toJson(), 'heading': heading});
  Future<void> arrive(String orderId) => call('arrive', {'id': orderId});

  /// [code] is on the customer's screen. [paidBy] is how they paid at the door, if anything was
  /// due. [given] is what they handed over in cash when the rider had no change: the rest goes
  /// into their wallet. The shop can do this without a code, but only for a bag that the customer
  /// got just when something in it was recalled.
  Future<void> deliver(String orderId, String code, {PayMethod? paidBy, Money? given}) => call(
    'deliver',
    {'id': orderId, 'code': code, 'paidBy': ?paidBy?.name, 'given': ?given?.minor},
  );

  /// Brings an order back to the shop. The shop can do this too, when a rider is out of reach.
  /// Its packs are out of stock until [bagIsBack].
  Future<void> failDelivery(String orderId, String reason) =>
      call('failDelivery', {'id': orderId, 'reason': reason});
  Future<void> updateVehicle(VehicleType vehicle, {String plate = '', String licenceNo = ''}) =>
      call('updateVehicle', {'vehicle': vehicle.name, 'plate': plate, 'licenceNo': licenceNo});

  // ── Admin ─────────────────────────────────────────────────────────────────
  Future<void> saveSettings(ShopSettings settings) => call('saveSettings', settings.toJson());
  Future<void> saveCoupon(Coupon coupon) => call('saveCoupon', coupon.toJson());
  Future<void> deleteCoupon(String id) => call('deleteCoupon', {'id': id});
  Future<void> savePromo(Promo promo) => call('savePromo', promo.toJson());
  Future<void> deletePromo(String id) => call('deletePromo', {'id': id});
  Future<void> setUserStatus(String userId, UserStatus status) =>
      call('setUserStatus', {'id': userId, 'status': status.name});
  Future<void> createStaff({
    required String name,
    required String phone,
    required Role role,
    required String password,
  }) =>
      call('createStaff', {'name': name, 'phone': phone, 'role': role.name, 'password': password});
  Future<void> resetPassword(String userId, String next) =>
      call('resetPassword', {'id': userId, 'next': next});
  Future<void> setReviewHidden(String reviewId, bool hidden) =>
      call('setReviewHidden', {'id': reviewId, 'hidden': hidden});
  Future<void> broadcast({
    required String title,
    required String body,
    required Set<Role> roles,
    String route = '',
  }) => call('broadcast', {
    'title': title,
    'body': body,
    'roles': [for (final r in roles) r.name],
    'route': route,
  });

  // ── Admin and support ─────────────────────────────────────────────────────
  /// Puts money in a customer's wallet as goodwill.
  Future<void> creditWallet(String userId, Money amount, String reason) =>
      call('creditWallet', {'userId': userId, 'amount': amount.minor, 'reason': reason});

  /// Gives [amount] back for a finished order, which can be for some of its [items]. Ask
  /// `Order.refundWays` how, and `refundFor` how much. The shop itself hands over what does not go
  /// to the wallet. [restock] puts packs that were sold over the counter back on the shelf.
  Future<void> refundOrder(
    String orderId,
    Money amount,
    String reason, {
    RefundWay how = RefundWay.wallet,
    List<CartItem> items = const [],
    bool restock = false,
  }) => call('refundOrder', {
    'id': orderId,
    'amount': amount.minor,
    'reason': reason,
    'how': how.name,
    'items': [for (final i in items) i.toJson()],
    'restock': restock,
  });

  /// With [pharmacistTopic] as its [topic] a ticket goes to the shop, with any other one to
  /// support. [release] gives it back to the whole team.
  Future<void> updateTicket(
    String threadId, {
    TicketStatus? status,
    TicketPriority? priority,
    String? topic,
    bool assignToMe = false,
    bool release = false,
  }) => call('updateTicket', {
    'id': threadId,
    'status': ?status?.name,
    'priority': ?priority?.name,
    'topic': ?topic,
    'assignToMe': assignToMe,
    if (release) 'release': true,
  });

  // ── Conversations ─────────────────────────────────────────────────────────
  /// Opens the chat for an order, or returns the one that already exists.
  Future<ChatThread> orderChat(String orderId) =>
      _one('orderChat', {'id': orderId}, ChatThread.fromJson);

  /// Asks support, or the pharmacist when the [topic] is [pharmacistTopic].
  Future<ChatThread> openTicket({
    required String subject,
    required String text,
    String topic = '',
    String? orderId,
    String? productId,
    String? photo,
  }) => _one('openTicket', {
    'subject': subject,
    'text': text,
    'topic': topic,
    'orderId': ?orderId,
    'productId': ?productId,
    'photo': ?photo,
  }, ChatThread.fromJson);

  /// [productId] is shown as a card. Without a [text] the message says the product's name.
  Future<void> sendMessage(String threadId, {String text = '', String? photo, String? productId}) =>
      call('sendMessage', {'id': threadId, 'text': text, 'photo': ?photo, 'productId': ?productId});
  Future<void> readThread(String threadId) => call('readThread', {'id': threadId});
}
