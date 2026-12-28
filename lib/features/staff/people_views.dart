import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import 'quiet.dart';

/// The tabs of the people screen.
enum PeopleView {
  customers('Customers'),
  riders('Riders'),
  staff('Staff');

  const PeopleView(this.label);

  final String label;

  static PeopleView of(AppUser user) => switch (user.role) {
    Role.customer => customers,
    Role.rider => riders,
    Role.shopkeeper || Role.support || Role.admin => staff,
  };
}

/// The tab that is open. The overview picks one before it goes there.
final peopleViewProvider = NotifierProvider<PeopleViewChoice, PeopleView>(PeopleViewChoice.new);

/// Remembers the open tab.
final class PeopleViewChoice extends Notifier<PeopleView> {
  @override
  PeopleView build() => PeopleView.customers;

  void show(PeopleView view) => state = view;
}

/// People who match what was typed: a name, a phone number or an email address.
bool matchesPerson(AppUser u, String typed) {
  final words = typed.trim().toLowerCase();
  if (words.isEmpty) return true;
  final digits = words.replaceAll(RegExp(r'\D'), '');
  return u.name.toLowerCase().contains(words) ||
      (u.email?.toLowerCase().contains(words) ?? false) ||
      digits.length > 2 && u.phone.replaceAll(RegExp(r'\D'), '').contains(digits);
}

/// People who may use the app or were blocked, by name. Those who wait for approval are in
/// [askingProvider].
final peopleProvider = Provider<List<AppUser>>(
  (ref) =>
      ref.watch(quietPeopleProvider).where((u) => u.status != UserStatus.pending).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())),
);

/// People who asked to join, the longest wait first.
final askingProvider = Provider<List<AppUser>>(
  (ref) =>
      ref.watch(quietPeopleProvider).where((u) => u.status == UserStatus.pending).toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt)),
);
