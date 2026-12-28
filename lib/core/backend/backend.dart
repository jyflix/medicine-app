import 'package:flutter/foundation.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

/// Whether the app can reach its data right now. Demo mode is always [online].
enum Link {
  /// What the app shows is up to date.
  online,

  /// On the way to the server: at the start, after a break, or right after a good link was lost.
  connecting,

  /// The last try failed. The app shows what it has and goes on trying.
  offline,

  /// The server is too new for this app, which shows what it has until somebody updates it.
  outdated,
}

/// Where the app's data lives: this phone in demo mode, or the pharmacy's server.
///
/// Screens never see the difference. They read [db], which holds only what the
/// signed-in person may see, and send commands through `PharmacyApi`.
abstract interface class Backend implements Rpc {
  /// Whether this is demo mode: a made-up pharmacy on this phone, with play money.
  bool get isDemo;

  /// The signed-in person's copy of the data.
  Db get db;

  /// The collections of [db] that changed, each time something did.
  Stream<Set<Col<Entity>>> get changes;

  /// Null when signed out. Also becomes null when the account is removed or expires.
  ValueListenable<Session?> get session;
  ValueListenable<Link> get link;

  /// Loads saved data and picks up the last session. Call once before anything else.
  Future<void> open();

  /// Lets somebody in by their phone number or email address. Throws an [AppFault] with words for
  /// the screen when that does not work, like all the commands.
  Future<Session> signIn(String login, String password);

  /// Opens an account and signs in to it. Shopkeepers and riders can only start once an admin has
  /// approved them.
  Future<Session> signUp(SignUp form);

  /// Also empties [db].
  Future<void> signOut();

  /// The shop's page about privacy, for somebody who has no account there yet and so nothing in
  /// [db]. Empty when it has none.
  Future<String> privacyUrl();

  /// Stores a photo and returns the id to put in a record.
  Future<String> putPhoto(Uint8List bytes);

  /// Null when the photo is gone or cannot be reached.
  Future<Uint8List?> photo(String id);

  /// The app moved to the foreground or background.
  void setActive(bool active);

  Future<void> dispose();
}

/// Whether [me] waits for something that can come in at any moment: the people at work while the
/// shop is open, a rider while they are online, a customer while an order is under way. They want
/// to hear of it out of sight too, for as long as the phone lets the app run.
bool awaitsNews(Db db, Session? me, DateTime now) => switch (me?.role) {
  null => false,
  Role.customer => db.all(Col.orders).any((o) => o.status.isOpen),
  Role.rider => db.find(Col.users, me!.userId)?.rider?.online ?? false,
  _ => db.find(Col.settings, 'shop')?.openOn(now) ?? false,
};
