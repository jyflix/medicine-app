/// In-app paths that notifications link to. The app's router uses the same ones.
abstract final class Paths {
  // Customer
  static const customerHome = '/c/home';
  static const customerOrders = '/c/orders';
  static const customerPrescriptions = '/c/prescriptions';
  static const customerCare = '/c/care';
  static const customerWallet = '/c/wallet';
  static String customerOrder(String id) => '/c/order/$id';
  static String customerPrescription(String id) => '/c/prescription/$id';
  static String product(String id) => '/c/product/$id';

  // Shopkeeper
  static const shopHome = '/s/home';
  static const shopOrders = '/s/orders';
  static const shopStock = '/s/stock';
  static const shopPrescriptions = '/s/prescriptions';
  static String shopOrder(String id) => '/s/order/$id';
  static String shopPrescription(String id) => '/s/prescription/$id';
  static String shopProduct(String id) => '/s/product/$id';

  // Delivery partner
  static const riderHome = '/r/home';
  static const riderEarnings = '/r/earnings';
  static String riderJob(String id) => '/r/job/$id';

  // Admin
  static const adminHome = '/a/home';
  static const adminPeople = '/a/people';
  static const adminOrders = '/a/orders';
  static String adminPerson(String id) => '/a/person/$id';
  static String adminOrder(String id) => '/a/order/$id';

  // Support
  static const supportHome = '/h/home';
  static String supportTicket(String id) => '/h/ticket/$id';

  // Shared
  static const notices = '/notices';
  static String chat(String threadId) => '/chat/$threadId';
}
