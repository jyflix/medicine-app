import 'dart:math';

import 'package:pharmacy_core/pharmacy_core.dart';

import 'books.dart';
import 'config.dart';
import 'passwords.dart';

/// What a server without any data begins with: a shop that is still closed, the usual kinds of
/// medicines, and one admin who can do the rest in the app.
Future<Books> newShop(Config config, DateTime now, Hasher hasher, void Function(String) say) async {
  if (config.adminPhone.isEmpty) {
    throw const StartProblem(
      'There is no shop yet. Set PHARMACY_ADMIN_PHONE to the phone number of the first admin, '
      'and start again.',
    );
  }
  final password = config.adminPassword.isEmpty ? _makeUpPassword() : config.adminPassword;
  final books = Books();
  final db = books.db;
  db.put(
    Col.settings,
    ShopSettings(
      id: 'shop',
      name: config.shopName,
      phone: config.adminPhone,
      // Nobody lives near this place, so nobody can order before the admin sets the real one.
      addressLine: '',
      at: const GeoPoint(0, 0),
      open: false,
      deliveryFee: Money.of(30),
      freeDeliveryAbove: Money.of(500),
      riderBase: Money.of(25),
      riderPerKm: Money.of(8),
      updatedAt: now,
    ),
  );
  buildDemoWorld(now).db.all(Col.categories).forEach((c) => db.put(Col.categories, c));

  // The engine checks the number and the password, but it takes an admin to add an admin. So
  // there is one for a moment who has never existed.
  const nobody = 'nobody';
  db.put(Col.users, AppUser(id: nobody, role: Role.admin, name: '', phone: '', createdAt: now));
  final engine = Engine(db: db, vault: books.vault, clock: () => now, passwords: quickPasswords);
  try {
    engine.run(nobody, 'createStaff', {
      'name': 'Admin',
      'phone': config.adminPhone,
      'role': Role.admin.name,
      'password': password,
    });
  } on AppFault catch (e) {
    throw StartProblem('The admin account could not be created. ${e.message}');
  }
  db.remove(Col.users, nobody);
  db.all(Col.audit).toList().forEach((entry) => db.remove(Col.audit, entry.id));

  final hash = await hasher.hash(password);
  books.vault.updateAll((_, _) => hash);
  if (config.adminPassword.isEmpty) {
    say(
      'A new shop was created. Sign in with the number in PHARMACY_ADMIN_PHONE and this '
      'password, and then change it in the app. It is not shown again.\n\n    $password\n',
    );
  }
  return books;
}

/// The pharmacy that the app shows in demo mode. Everybody has the same password, and unless
/// [config] names another, it is the well-known one.
Future<Books> demoShop(Config config, DateTime now, Hasher hasher) async {
  final password = config.demoPassword.isEmpty ? demoPassword : config.demoPassword;
  if (password.length < Passwords.minLength || password.length > Passwords.maxLength) {
    throw const StartProblem(
      'PHARMACY_DEMO_PASSWORD must have from ${Passwords.minLength} to ${Passwords.maxLength} '
      'characters.',
    );
  }
  final demo = buildDemoWorld(now);
  final hash = await hasher.hash(password);
  return Books(db: demo.db, vault: demo.vault.map((id, _) => MapEntry(id, hash)));
}

/// Twelve characters that cannot be mistaken for each other, in groups that are easy to copy.
String _makeUpPassword() {
  const letters = 'abcdefghjkmnpqrstuvwxyz23456789';
  final random = Random.secure();
  String group() => List.generate(4, (_) => letters[random.nextInt(letters.length)]).join();
  return '${group()}-${group()}-${group()}';
}
