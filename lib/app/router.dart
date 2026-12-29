import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../core/state/reads.dart';
import '../core/state/settings.dart';
import '../features/account/about_screen.dart';
import '../features/account/account_screen.dart';
import '../features/account/address_edit_screen.dart';
import '../features/account/addresses_screen.dart';
import '../features/account/family_screen.dart';
import '../features/account/help_screen.dart';
import '../features/account/invite_screen.dart';
import '../features/account/notices_screen.dart';
import '../features/account/password_screen.dart';
import '../features/account/privacy_screen.dart';
import '../features/account/profile_screen.dart';
import '../features/account/settings_screen.dart';
import '../features/account/terms_screen.dart';
import '../features/account/wallet_screen.dart';
import '../features/admin/admin_home_screen.dart';
import '../features/admin/admin_more_screen.dart';
import '../features/admin/admin_order_screen.dart';
import '../features/admin/admin_orders_screen.dart';
import '../features/admin/admin_paths.dart';
import '../features/admin/audit_screen.dart';
import '../features/admin/broadcast_screen.dart';
import '../features/admin/coupon_edit_screen.dart';
import '../features/admin/coupons_screen.dart';
import '../features/admin/new_staff_screen.dart';
import '../features/admin/people_screen.dart';
import '../features/admin/person_screen.dart';
import '../features/admin/promos_screen.dart';
import '../features/admin/reviews_screen.dart';
import '../features/admin/shop_settings_screen.dart';
import '../features/admin/wallets_screen.dart';
import '../features/care/care_screen.dart';
import '../features/care/new_prescription_screen.dart';
import '../features/care/prescription_screen.dart';
import '../features/care/prescriptions_screen.dart';
import '../features/care/refill_edit_screen.dart';
import '../features/care/reminder_edit_screen.dart';
import '../features/care/reminders_screen.dart';
import '../features/care/start_reminders_screen.dart';
import '../features/common/on_paper.dart' show startRemindersPath;
import '../features/counter/drawer_screen.dart';
import '../features/counter/reports_screen.dart';
import '../features/counter/riders_screen.dart';
import '../features/counter/rx_queue_screen.dart';
import '../features/counter/rx_review_screen.dart';
import '../features/counter/shop_home_screen.dart';
import '../features/counter/shop_more_screen.dart';
import '../features/counter/shop_order_screen.dart';
import '../features/counter/shop_orders_screen.dart';
import '../features/order/cart_screen.dart';
import '../features/order/checkout_screen.dart';
import '../features/order/order_placed_screen.dart';
import '../features/order/order_screen.dart';
import '../features/order/orders_screen.dart';
import '../features/ride/earnings_screen.dart';
import '../features/ride/job_screen.dart';
import '../features/ride/rider_account_screen.dart';
import '../features/ride/rider_home_screen.dart';
import '../features/ride/trips_screen.dart';
import '../features/shop/category_screen.dart';
import '../features/shop/favourites_screen.dart';
import '../features/shop/home_screen.dart';
import '../features/shop/offers_screen.dart';
import '../features/shop/product_screen.dart';
import '../features/shop/search_screen.dart';
import '../features/staff/rx_register.dart';
import '../features/stock/categories_screen.dart';
import '../features/stock/counter_screen.dart';
import '../features/stock/product_edit_screen.dart';
import '../features/stock/stock_product_screen.dart';
import '../features/stock/stock_screen.dart';
import '../features/support/chat_screen.dart';
import '../features/support/support_account_screen.dart';
import '../features/support/support_order_screen.dart';
import '../features/support/support_orders_screen.dart';
import '../features/support/support_people_screen.dart';
import '../features/support/support_person_screen.dart';
import '../features/support/ticket_inbox_screen.dart';
import '../features/support/ticket_screen.dart';
import '../features/welcome/role_sign_in_screen.dart';
import '../features/welcome/sign_in_screen.dart';
import '../features/welcome/sign_up_screen.dart';
import '../features/welcome/waiting_screen.dart';
import '../features/welcome/welcome_screen.dart';
import 'shell.dart';

/// The navigator that covers everything, for toasts and dialogs from outside a screen.
final rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');

/// All pages and tabs of the app, with the guard that keeps everybody in the part of their role.
final routerProvider = Provider<GoRouter>((ref) {
  // Re-check where the person may be whenever their session or approval changes.
  final gate = ValueNotifier(0);
  ref
    ..listen(sessionProvider, (_, _) => gate.value++)
    ..listen(meProvider.select((u) => u?.status), (_, _) => gate.value++);
  final router = GoRouter(
    navigatorKey: rootKey,
    initialLocation: _outside(ref),
    refreshListenable: gate,
    debugLogDiagnostics: false,
    redirect: (context, state) => _guard(ref, state.uri),
    onException: (context, state, router) => router.go(_outside(ref)),
    routes: _routes,
  );
  ref
    ..onDispose(router.dispose)
    ..onDispose(gate.dispose);
  return router;
});

/// The pages for whoever is not signed in.
const _public = {Paths.welcome, Paths.signIn, Paths.signUp, ..._toRead};

/// Those of the demo, in which people choose their role. A real pharmacy knows it by the number.
final _publicInDemo = {for (final role in Role.values) Paths.signInAs(role)};

/// The pages that nobody is kept from.
const _toRead = {Paths.privacy, Paths.terms};

/// The first page for whoever is not signed in. Nobody has to take the tour twice.
String _outside(Ref ref) => ref.read(settingsProvider).welcomed ? Paths.signIn : Paths.welcome;

/// Where a link to one of the shopkeeper's tabs takes an admin. Admins have tabs of their own: with
/// a second set on top, one tap on a tab would lead out of their part of the app for good. Their
/// shelves and their till are pages over "Manage" instead.
const _ownersWay = {
  Paths.shopHome: Paths.adminHome,
  Paths.shopOrders: Paths.adminOrders,
  Paths.shopCounter: '${Paths.adminMore}/counter',
  Paths.shopStock: '${Paths.adminMore}/stock',
  Paths.shopMore: Paths.adminMore,
};

/// Keeps everyone in the part of the app that belongs to their role, and accounts that wait for
/// approval or are blocked on the page that says so. Returns where to go instead of [to], or null
/// when they may go there.
String? _guard(Ref ref, Uri to) {
  final session = ref.read(sessionProvider);
  if (session == null) {
    final isOpen =
        _public.contains(to.path) ||
        ref.read(backendProvider).isDemo && _publicInDemo.contains(to.path);
    return isOpen ? null : _outside(ref);
  }
  if (_toRead.contains(to.path)) return null;
  final status = ref.read(meProvider)?.status ?? UserStatus.active;
  if (status != UserStatus.active) return to.path == Paths.waiting ? null : Paths.waiting;
  if (!Paths.allowed(session.role, to.path)) return Paths.homeOf(session.role);
  return session.role == Role.admin ? _ownersWay[to.path] : null;
}

/// A page that covers the tabs. [build] gets the id in the address, which is empty when [path] has
/// none, and the whole address. A page with [sheet] makes something, such as a reminder or a
/// coupon. It rises from the bottom edge instead of taking the place of the page before it. The
/// pages [over] it have addresses that go on from its own, and always lead back to it.
GoRoute _page(
  String path,
  Widget Function(String id, Uri uri) build, {
  bool sheet = false,
  List<RouteBase> over = const [],
}) => GoRoute(
  path: path,
  parentNavigatorKey: rootKey,
  pageBuilder: (context, state) => MaterialPage(
    key: state.pageKey,
    fullscreenDialog: sheet,
    child: build(state.pathParameters['id'] ?? '', state.uri),
  ),
  routes: over,
);

/// Every page, role by role. The addresses are in [Paths], because notices lead to them as well.
final List<RouteBase> _routes = [
  _page(Paths.welcome, (_, _) => const WelcomeScreen()),
  _page(
    Paths.signIn,
    (_, _) => const SignInScreen(),
    over: [_page(':id', (role, _) => RoleSignInScreen(Role.values.byName(role)))],
  ),
  _page(Paths.signUp, (_, _) => const SignUpScreen()),
  _page(Paths.waiting, (_, _) => const WaitingScreen()),

  // ── Customer ──────────────────────────────────────────────────────────────
  roleShell([
    (
      path: Paths.customerHome,
      screen: const HomeScreen(),
      icon: Icons.storefront_outlined,
      active: Icons.storefront_rounded,
      label: 'Shop',
      badge: null,
    ),
    (
      path: Paths.customerOrders,
      screen: const OrdersScreen(),
      icon: Icons.receipt_long_outlined,
      active: Icons.receipt_long_rounded,
      label: 'Orders',
      badge: activeOrdersBadge,
    ),
    (
      path: Paths.customerCare,
      screen: const CareScreen(),
      icon: Icons.medication_outlined,
      active: Icons.medication_rounded,
      label: 'Care',
      badge: dosesBadge,
    ),
    (
      path: Paths.customerAccount,
      screen: const AccountScreen(),
      icon: Icons.person_outline_rounded,
      active: Icons.person_rounded,
      label: 'Account',
      badge: null,
    ),
  ]),
  _page(Paths.search, (_, uri) => SearchScreen(query: uri.queryParameters['q'] ?? '')),
  _page(Paths.favourites, (_, _) => const FavouritesScreen()),
  _page(Paths.offers, (_, _) => const OffersScreen()),
  _page(Paths.category(':id'), (id, _) => CategoryScreen(id: id)),
  _page(Paths.product(':id'), (id, _) => ProductScreen(id: id)),
  _page(Paths.cart, (_, _) => const CartScreen()),
  _page(Paths.checkout, (_, _) => const CheckoutScreen()),
  _page(Paths.orderPlaced(':id'), (id, _) => OrderPlacedScreen(id: id)),
  _page(Paths.customerOrder(':id'), (id, _) => OrderScreen(id: id)),
  _page(Paths.customerPrescriptions, (_, _) => const PrescriptionsScreen()),
  _page(Paths.newPrescription, (_, _) => const NewPrescriptionScreen(), sheet: true),
  _page(Paths.customerPrescription(':id'), (id, _) => PrescriptionScreen(id: id)),
  _page(startRemindersPath(':id'), (id, _) => StartRemindersScreen(id: id), sheet: true),
  _page(Paths.reminders, (_, _) => const RemindersScreen()),
  _page(Paths.newReminder, (_, _) => const ReminderEditScreen(), sheet: true),
  _page(Paths.reminder(':id'), (id, _) => ReminderEditScreen(id: id)),
  _page(Paths.newRefill, (_, _) => const RefillEditScreen(), sheet: true),
  _page(Paths.refill(':id'), (id, _) => RefillEditScreen(id: id)),
  _page(Paths.customerWallet, (_, _) => const WalletScreen()),
  _page(Paths.addresses, (_, _) => const AddressesScreen()),
  _page(Paths.newAddress, (_, _) => const AddressEditScreen(), sheet: true),
  _page(Paths.address(':id'), (id, _) => AddressEditScreen(id: id)),
  _page(Paths.family, (_, _) => const FamilyScreen()),
  _page(Paths.invite, (_, _) => const InviteScreen()),
  _page(Paths.help, (_, _) => const HelpScreen()),

  // ── Shopkeeper ────────────────────────────────────────────────────────────
  roleShell([
    (
      path: Paths.shopHome,
      screen: const ShopHomeScreen(),
      icon: Icons.storefront_outlined,
      active: Icons.storefront_rounded,
      label: 'Today',
      badge: null,
    ),
    (
      path: Paths.shopOrders,
      screen: const ShopOrdersScreen(),
      icon: Icons.receipt_long_outlined,
      active: Icons.receipt_long_rounded,
      label: 'Orders',
      badge: shopQueueBadge,
    ),
    (
      path: Paths.shopCounter,
      screen: const CounterScreen(),
      icon: Icons.point_of_sale_outlined,
      active: Icons.point_of_sale_rounded,
      label: 'Counter',
      badge: null,
    ),
    (
      path: Paths.shopStock,
      screen: const StockScreen(),
      icon: Icons.inventory_2_outlined,
      active: Icons.inventory_2_rounded,
      label: 'Stock',
      badge: lowStockBadge,
    ),
    (
      path: Paths.shopMore,
      screen: const ShopMoreScreen(),
      icon: Icons.grid_view_outlined,
      active: Icons.grid_view_rounded,
      label: 'More',
      badge: null,
    ),
  ]),
  _page(Paths.shopOrder(':id'), (id, _) => ShopOrderScreen(id: id)),
  _page(Paths.shopPrescriptions, (_, _) => const RxQueueScreen()),
  _page(Paths.shopPrescription(':id'), (id, _) => RxReviewScreen(id: id)),
  _page(Paths.shopProduct(':id'), (id, _) => StockProductScreen(id: id)),
  _page(Paths.editProduct(':id'), (id, _) => ProductEditScreen(id: id)),
  _page(Paths.newProduct, (_, _) => const ProductEditScreen(), sheet: true),
  _page(Paths.shopCategories, (_, _) => const CategoriesScreen()),
  _page(Paths.shopRiders, (_, _) => const RidersScreen()),
  _page(Paths.shopReports, (_, _) => const ReportsScreen()),
  _page(DrawerScreen.path, (_, _) => const DrawerScreen()),
  _page(Paths.rxRegister, (_, _) => const RxRegisterScreen()),

  // ── Rider ─────────────────────────────────────────────────────────────────
  roleShell([
    (
      path: Paths.riderHome,
      screen: const RiderHomeScreen(),
      icon: Icons.two_wheeler_outlined,
      active: Icons.two_wheeler_rounded,
      label: 'Drive',
      badge: null,
    ),
    (
      path: Paths.riderTrips,
      screen: const TripsScreen(),
      icon: Icons.route_outlined,
      active: Icons.route_rounded,
      label: 'Trips',
      badge: null,
    ),
    (
      path: Paths.riderEarnings,
      screen: const EarningsScreen(),
      icon: Icons.payments_outlined,
      active: Icons.payments_rounded,
      label: 'Earnings',
      badge: null,
    ),
    (
      path: Paths.riderAccount,
      screen: const RiderAccountScreen(),
      icon: Icons.person_outline_rounded,
      active: Icons.person_rounded,
      label: 'Account',
      badge: null,
    ),
  ]),
  _page(Paths.riderJob(':id'), (id, _) => JobScreen(id: id)),

  // ── Admin ─────────────────────────────────────────────────────────────────
  roleShell(
    [
      (
        path: Paths.adminHome,
        screen: const AdminHomeScreen(),
        icon: Icons.insights_outlined,
        active: Icons.insights_rounded,
        label: 'Overview',
        badge: null,
      ),
      (
        path: Paths.adminOrders,
        screen: const AdminOrdersScreen(),
        icon: Icons.receipt_long_outlined,
        active: Icons.receipt_long_rounded,
        label: 'Orders',
        badge: null,
      ),
      (
        path: Paths.adminPeople,
        screen: const PeopleScreen(),
        icon: Icons.group_outlined,
        active: Icons.group_rounded,
        label: 'People',
        badge: approvalsBadge,
      ),
      (
        path: Paths.adminMore,
        screen: const AdminMoreScreen(),
        icon: Icons.tune_outlined,
        active: Icons.tune_rounded,
        label: 'Manage',
        badge: null,
      ),
    ],
    over: {
      Paths.adminMore: [
        _page('counter', (_, _) => const CounterScreen()),
        _page('stock', (_, _) => const StockScreen()),
      ],
    },
  ),
  _page(Paths.adminOrder(':id'), (id, _) => AdminOrderScreen(id: id)),
  _page(Paths.adminPerson(':id'), (id, _) => PersonScreen(id: id)),
  _page(Paths.newStaff, (_, _) => const NewStaffScreen(), sheet: true),
  _page(Paths.adminCoupons, (_, _) => const CouponsScreen()),
  _page(Paths.newCoupon, (_, _) => const CouponEditScreen(), sheet: true),
  _page(Paths.coupon(':id'), (id, _) => CouponEditScreen(id: id)),
  _page(Paths.adminPromos, (_, _) => const PromosScreen()),
  _page(
    Paths.adminSettings,
    (_, uri) => ShopSettingsScreen(open: uri.queryParameters['open'] ?? ''),
  ),
  _page(
    Paths.adminBroadcast,
    (_, uri) => BroadcastScreen(closedOn: DateTime.tryParse(uri.queryParameters['closed'] ?? '')),
  ),
  _page(Paths.adminReviews, (_, _) => const ReviewsScreen()),
  _page(Paths.adminAudit, (_, _) => const AuditScreen()),
  _page(AdminPaths.tickets, (_, _) => const TicketInboxScreen()),
  _page(AdminPaths.wallets, (_, _) => const WalletsScreen()),

  // ── Support ───────────────────────────────────────────────────────────────
  roleShell([
    (
      path: Paths.supportHome,
      screen: const TicketInboxScreen(),
      icon: Icons.forum_outlined,
      active: Icons.forum_rounded,
      label: 'Tickets',
      badge: ticketsBadge,
    ),
    (
      path: Paths.supportOrders,
      screen: const SupportOrdersScreen(),
      icon: Icons.receipt_long_outlined,
      active: Icons.receipt_long_rounded,
      label: 'Orders',
      badge: null,
    ),
    (
      path: Paths.supportPeople,
      screen: const SupportPeopleScreen(),
      icon: Icons.group_outlined,
      active: Icons.group_rounded,
      label: 'Customers',
      badge: null,
    ),
    (
      path: Paths.supportAccount,
      screen: const SupportAccountScreen(),
      icon: Icons.person_outline_rounded,
      active: Icons.person_rounded,
      label: 'Account',
      badge: null,
    ),
  ]),
  _page(Paths.supportTicket(':id'), (id, _) => TicketScreen(id: id)),
  _page(Paths.supportOrder(':id'), (id, _) => SupportOrderScreen(id: id)),
  _page(Paths.supportPerson(':id'), (id, _) => SupportPersonScreen(id: id)),

  // ── Everyone ──────────────────────────────────────────────────────────────
  _page(Paths.notices, (_, _) => const NoticesScreen()),
  _page(Paths.chat(':id'), (id, _) => ChatScreen(id: id)),
  _page(Paths.profile, (_, _) => const ProfileScreen()),
  _page(Paths.password, (_, _) => const PasswordScreen()),
  _page(Paths.settings, (_, _) => const SettingsScreen()),
  _page(Paths.about, (_, _) => const AboutScreen()),
  _page(Paths.privacy, (_, _) => const PrivacyScreen()),
  _page(Paths.terms, (_, _) => const TermsScreen()),
];
