// How screens read the app's data. When a command has changed a record, whatever was worked out
// from it here is worked out again, and the widgets that watch it follow. The providers that most
// screens need are in the second half.

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../backend/backend.dart';

export 'package:pharmacy_core/pharmacy_core.dart' show PharmacyApi;

/// The clock. The app makes a new one after every midnight, so whatever watches it and says
/// "Today" looks again. Tests replace it to stand still.
final clockProvider = Provider<DateTime Function()>((ref) => _Clock().now);

final class _Clock {
  DateTime now() => DateTime.now();
}

/// The backend the app starts with. Set in `main` and in tests, already open.
final firstBackendProvider = Provider<Backend>(
  (ref) => throw UnimplementedError('firstBackendProvider'),
);

/// Where the data comes from: the demo on this phone, or a pharmacy's server.
final backendProvider = NotifierProvider<BackendHost, Backend>(BackendHost.new);

/// Holds the backend in use. Screens change it through `Backends` in lib/app/backends.dart, which
/// also signs out of a server that is left and remembers the choice.
final class BackendHost extends Notifier<Backend> {
  @override
  Backend build() => ref.watch(firstBackendProvider);

  /// Moves to another backend, for example from demo mode to a server.
  Future<void> use(Backend next) async {
    await next.open();
    final old = state;
    state = next;
    await old.dispose();
  }
}

/// Send commands through this: `ref.read(apiProvider).placeOrder(draft)`.
final apiProvider = Provider<Rpc>((ref) => ref.watch(backendProvider));

/// Turns a [ValueListenable] on the backend into provider state.
abstract base class _Mirror<T> extends Notifier<T> {
  ValueListenable<T> source(Backend backend);

  @override
  T build() {
    final from = source(ref.watch(backendProvider));
    void copy() => state = from.value;
    from.addListener(copy);
    ref.onDispose(() => from.removeListener(copy));
    return from.value;
  }
}

/// Who is signed in. Null when nobody is.
final sessionProvider = NotifierProvider<SessionMirror, Session?>(SessionMirror.new);

/// Follows [Backend.session].
final class SessionMirror extends _Mirror<Session?> {
  @override
  ValueListenable<Session?> source(Backend backend) => backend.session;
}

/// Whether the data can be reached, see [Link].
final linkProvider = NotifierProvider<LinkMirror, Link>(LinkMirror.new);

/// Follows [Backend.link].
final class LinkMirror extends _Mirror<Link> {
  @override
  ValueListenable<Link> source(Backend backend) => backend.link;
}

/// Counts changes to one collection, so readers rebuild only for what they use.
final tickProvider = NotifierProvider.family<CollectionTick, int, Col<Entity>>(CollectionTick.new);

/// A number that changes whenever a record in [col] does. It means nothing by itself. All
/// collections count on together, so another backend never begins with a number that was there
/// before.
final class CollectionTick extends Notifier<int> {
  CollectionTick(this.col);

  final Col<Entity> col;
  static int _count = 0;

  @override
  int build() {
    final feed = ref.watch(backendProvider).changes.listen((cols) {
      if (cols.contains(col)) state = ++_count;
    });
    ref.onDispose(feed.cancel);
    return ++_count;
  }
}

/// One record, by its collection and its id. Null when it is gone. `ref.row(col, id)` is the short
/// way to it.
final rowProvider = Provider.family<Entity?, (Col<Entity>, String)>((ref, key) {
  ref.watch(tickProvider(key.$1));
  return ref.watch(backendProvider).db.find<Entity>(key.$1, key.$2);
});

/// Live reads for widgets.
extension WidgetReads on WidgetRef {
  /// Every visible record of a kind. Rebuilds when any of them changes.
  List<T> rows<T extends Entity>(Col<T> col) {
    watch(tickProvider(col));
    return watch(backendProvider).db.all(col).toList();
  }

  /// One record. Rebuilds only when that record changes. Null when it is gone.
  T? row<T extends Entity>(Col<T> col, String? id) =>
      id == null ? null : watch(rowProvider((col, id))) as T?;
}

/// Live reads for providers.
extension ProviderReads on Ref {
  List<T> rows<T extends Entity>(Col<T> col) {
    watch(tickProvider(col));
    return watch(backendProvider).db.all(col).toList();
  }

  T? row<T extends Entity>(Col<T> col, String? id) =>
      id == null ? null : watch(rowProvider((col, id))) as T?;
}

// ── Facts most screens need ─────────────────────────────────────────────────

/// The role of whoever is signed in. Null when nobody is.
final roleProvider = Provider<Role?>((ref) => ref.watch(sessionProvider.select((s) => s?.role)));

/// The signed-in person's own record.
final meProvider = Provider<AppUser?>(
  (ref) => ref.row(Col.users, ref.watch(sessionProvider.select((s) => s?.userId))),
);

/// Only read this below the sign-in screens, where the shop's settings are always loaded.
final shopProvider = NotifierProvider<ShopDetails, ShopSettings>(ShopDetails.new);

/// Holds the shop's settings for [shopProvider].
final class ShopDetails extends Notifier<ShopSettings> {
  /// Signing out empties the store while the last pages are still on their way off the
  /// screen, so those go on showing the shop as it was.
  @override
  ShopSettings build() => ref.row(Col.settings, 'shop') ?? stateOrNull!;
}

/// The pharmacy's page about privacy, also for somebody who has no account there yet. Empty when
/// it has none, and while nobody can say.
final privacyUrlProvider = FutureProvider.autoDispose<String>((ref) async {
  if (ref.row(Col.settings, 'shop') case final shop?) return shop.privacyUrl;
  try {
    return await ref.watch(backendProvider).privacyUrl();
  } on Object {
    return '';
  }
});

/// The sign that goes before an amount. The rupee sign until the shop's settings are here.
final currencyProvider = Provider<String>((ref) => ref.row(Col.settings, 'shop')?.currency ?? '₹');

/// Looks a product up for the rules that compare medicines. Those do not change once they are
/// for sale, so nothing is worked out again because of a price or a pack that was sold.
final findProductProvider = Provider<FindProduct>((ref) {
  final db = ref.watch(backendProvider).db;
  return (id) => db.find(Col.products, id);
});

/// What has to happen with the prescription of an order before the shop can go on with it.
/// Nothing, as far as this phone knows, while the prescription is not here.
final rxNeedProvider = Provider.family<RxNeed, String>((ref, orderId) {
  final order = ref.row(Col.orders, orderId);
  final rx = ref.row(Col.prescriptions, order?.prescriptionId);
  return order == null || rx == null
      ? RxNeed.nothing
      : rxNeedOf(order, rx, ref.watch(findProductProvider));
});

/// Everything the signed-in person may see, newest first.
final ordersProvider = Provider<List<Order>>(
  (ref) => ref.rows(Col.orders)..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
);

/// Those of [ordersProvider] that are not over yet, newest first.
final openOrdersProvider = Provider<List<Order>>(
  (ref) => [...ref.watch(ordersProvider).where((o) => o.status.isOpen)],
);

/// Products on sale, by name.
final productsProvider = Provider<List<Product>>(
  (ref) =>
      ref.rows(Col.products).where((p) => p.active).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())),
);

/// The categories of the shop, in the order that the shop gave them.
final categoriesProvider = Provider<List<Category>>(
  (ref) => ref.rows(Col.categories)..sort((a, b) => a.sort.compareTo(b.sort)),
);

/// The signed-in person's own addresses: the default one first, the others by name.
final addressesProvider = Provider<List<Address>>(
  (ref) => ref.rows(Col.addresses)
    ..sort(
      (a, b) => a.isDefault == b.isDefault ? a.label.compareTo(b.label) : (a.isDefault ? -1 : 1),
    ),
);

/// Every prescription the signed-in person may see, newest first.
final prescriptionsProvider = Provider<List<Prescription>>(
  (ref) => ref.rows(Col.prescriptions)..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
);

/// The news for the signed-in person, read and unread, newest first.
final noticesProvider = Provider<List<Notice>>(
  (ref) => ref.rows(Col.notices)..sort((a, b) => b.at.compareTo(a.at)),
);

/// How many of [noticesProvider] are unread.
final unreadNoticesProvider = Provider<int>(
  (ref) => ref.watch(noticesProvider).where((n) => !n.read).length,
);

/// Conversations, most recent first.
final threadsProvider = Provider<List<ChatThread>>(
  (ref) => ref.rows(Col.threads)..sort((a, b) => b.updatedAt.compareTo(a.updatedAt)),
);

/// The signed-in person's balance: minor units, or a count for points.
final balanceProvider = Provider.family<int, LedgerKind>((ref, kind) {
  ref.watch(tickProvider(Col.ledger));
  final me = ref.watch(sessionProvider)?.userId;
  return me == null ? 0 : balanceOf(ref.watch(backendProvider).db, me, kind);
});

/// Any person's balance, for staff.
final balanceOfProvider = Provider.family<int, (String, LedgerKind)>((ref, key) {
  ref.watch(tickProvider(Col.ledger));
  return balanceOf(ref.watch(backendProvider).db, key.$1, key.$2);
});
