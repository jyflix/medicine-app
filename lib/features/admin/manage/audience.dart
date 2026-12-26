import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/state/reads.dart';

/// The people of a role, in the words of the people screen.
extension RolePlural on Role {
  String get people => switch (this) {
    Role.customer => 'Customers',
    Role.shopkeeper => 'Shopkeepers',
    Role.rider => 'Riders',
    Role.admin => 'Admins',
    Role.support => 'Support',
  };
}

/// How many people of each role a message would reach: everybody who may use the app, except
/// the person who writes it. Roles with nobody in them are left out.
final audienceProvider = Provider.autoDispose<Map<Role, int>>((ref) {
  final me = ref.watch(sessionProvider.select((s) => s?.userId));
  final people = ref.rows(Col.users).where((u) => u.isActive && u.id != me);
  return {
    for (final role in Role.values)
      if (people.where((u) => u.role == role).length case final n when n > 0) role: n,
  };
});

/// A message that was sent, as far as the log remembers it.
typedef SentMessage = ({String id, String title, String to, String by, DateTime at});

const _sent = 'Sent a message to ';

/// Messages that went out, newest first.
final sentMessagesProvider = Provider.autoDispose<List<SentMessage>>((ref) {
  final me = ref.watch(sessionProvider.select((s) => s?.userId));
  return [
    for (final e in ref.rows(Col.audit))
      if (e.action.startsWith(_sent))
        (
          id: e.id,
          title: e.details,
          to: receivers(e.action.substring(_sent.length)),
          by: e.actorId == me ? 'you' : e.actorName,
          at: e.at,
        ),
  ]..sort((a, b) => b.at.compareTo(a.at));
});

/// The role that the log calls [name]. Riders are "delivery partners" in older entries.
Role? roleCalled(String name) => switch (name.toLowerCase()) {
  'rider' || 'delivery partner' => Role.rider,
  final name => Role.values.where((r) => r.label.toLowerCase() == name).firstOrNull,
};

/// "Customers and riders" for the roles as the log writes them: "customer, rider".
String receivers(String logged) {
  final names = [for (final name in logged.split(', ')) roleCalled(name)?.people ?? name];
  final words = joinWords([for (final name in names) name.toLowerCase()]);
  return words.isEmpty ? words : words[0].toUpperCase() + words.substring(1);
}
