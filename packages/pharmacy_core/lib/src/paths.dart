import 'enums.dart';

/// The address of nearly every screen. The app's router uses these, and so do notices, so a tap on
/// "Your order is on the way" always lands on the right screen.
///
/// The first letter says whose screens they are: `c` for customers, `s` for the shop, `r` for
/// riders, `a` for admins and `h` for support. See [allowed].
abstract final class Paths {
  // Before signing in
  static const welcome = '/welcome';
  static const signIn = '/signin';

  /// Where somebody signs in to the demo, which lets everybody choose their role.
  static String signInAs(Role role) => '$signIn/${role.name}';
  static const signUp = '/signup';

  /// Shown to accounts that are waiting for approval or blocked.
  static const waiting = '/waiting';

  // Customer: tabs
  static const customerHome = '/c/home';
  static const customerOrders = '/c/orders';
  static const customerCare = '/c/care';
  static const customerAccount = '/c/account';
  // Customer: shopping
  static const search = '/c/search';

  /// The search with [words] filled in.
  static String searchFor(String words) =>
      Uri(path: search, queryParameters: {'q': words}).toString();
  static const favourites = '/c/favourites';
  static const offers = '/c/offers';
  static const cart = '/c/cart';
  static const checkout = '/c/checkout';
  static String category(String id) => '/c/category/$id';
  static String product(String id) => '/c/product/$id';
  static String customerOrder(String id) => '/c/order/$id';

  /// The "order placed" moment, straight after checkout.
  static String orderPlaced(String id) => '/c/placed/$id';
  // Customer: care
  static const customerPrescriptions = '/c/prescriptions';
  static const newPrescription = '/c/prescription-new';
  static String customerPrescription(String id) => '/c/prescription/$id';
  static const reminders = '/c/reminders';
  static const newReminder = '/c/reminder-new';
  static String reminder(String id) => '/c/reminder/$id';
  static const newRefill = '/c/refill-new';
  static String refill(String id) => '/c/refill/$id';
  // Customer: account
  static const customerWallet = '/c/wallet';
  static const addresses = '/c/addresses';
  static const newAddress = '/c/address-new';
  static String address(String id) => '/c/address/$id';
  static const family = '/c/family';
  static const invite = '/c/invite';
  static const help = '/c/help';

  // Shopkeeper: tabs
  static const shopHome = '/s/home';
  static const shopOrders = '/s/orders';
  static const shopCounter = '/s/counter';
  static const shopStock = '/s/stock';
  static const shopMore = '/s/more';
  // Shopkeeper
  static String shopOrder(String id) => '/s/order/$id';
  static const shopPrescriptions = '/s/prescriptions';
  static String shopPrescription(String id) => '/s/prescription/$id';
  static String shopProduct(String id) => '/s/product/$id';
  static String editProduct(String id) => '/s/product/$id/edit';
  static const newProduct = '/s/product-new';
  static const shopCategories = '/s/categories';
  static const shopRiders = '/s/riders';
  static const shopReports = '/s/reports';

  /// Which prescription medicines left the shop, month by month.
  static const rxRegister = '/s/register';

  // Rider: tabs
  static const riderHome = '/r/home';
  static const riderEarnings = '/r/earnings';
  static const riderTrips = '/r/trips';
  static const riderAccount = '/r/account';
  static String riderJob(String id) => '/r/job/$id';

  // Admin: tabs
  static const adminHome = '/a/home';
  static const adminOrders = '/a/orders';
  static const adminPeople = '/a/people';
  static const adminMore = '/a/more';
  // Admin
  static String adminOrder(String id) => '/a/order/$id';
  static String adminPerson(String id) => '/a/person/$id';
  static const newStaff = '/a/staff-new';
  static const adminCoupons = '/a/coupons';
  static const newCoupon = '/a/coupon-new';
  static String coupon(String id) => '/a/coupon/$id';
  static const adminPromos = '/a/promos';
  static const adminSettings = '/a/settings';
  static const adminBroadcast = '/a/broadcast';
  static const adminReviews = '/a/reviews';
  static const adminAudit = '/a/audit';

  // Support: tabs
  static const supportHome = '/h/home';
  static const supportOrders = '/h/orders';
  static const supportPeople = '/h/people';
  static const supportAccount = '/h/account';
  static String supportTicket(String id) => '/h/ticket/$id';
  static String supportOrder(String id) => '/h/order/$id';
  static String supportPerson(String id) => '/h/person/$id';

  // Everyone who is signed in
  static const notices = '/notices';
  static const profile = '/me/profile';
  static const password = '/me/password';
  static const settings = '/me/settings';
  static const about = '/me/about';
  static String chat(String threadId) => '/chat/$threadId';

  // Everyone, also without an account
  /// What happens to the details of people, for a pharmacy that has no page about it on the web.
  static const privacy = '/privacy';

  /// What everybody agrees to who has an account.
  static const terms = '/terms';

  /// Where somebody of this role starts.
  static String homeOf(Role role) => switch (role) {
    Role.customer => customerHome,
    Role.shopkeeper => shopHome,
    Role.rider => riderHome,
    Role.admin => adminHome,
    Role.support => supportHome,
  };

  /// Where each role reads about one order.
  static String orderFor(Role role, String id) => switch (role) {
    Role.customer => customerOrder(id),
    Role.shopkeeper => shopOrder(id),
    Role.rider => riderJob(id),
    Role.admin => adminOrder(id),
    Role.support => supportOrder(id),
  };

  /// Whether [role] may open [path]. Admins can also open the shop's screens.
  static bool allowed(Role role, String path) {
    final area = path.split('/').elementAtOrNull(1);
    return switch (area) {
      'c' => role == Role.customer,
      's' => role == Role.shopkeeper || role == Role.admin,
      'r' => role == Role.rider,
      'a' => role == Role.admin,
      'h' => role == Role.support,
      'notices' || 'chat' || 'me' || 'privacy' || 'terms' => true,
      _ => false,
    };
  }
}
