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

/// How many people of each role a notification would reach: everybody who may use the app, except
/// the person who writes it. Roles with nobody in them are left out.
final audienceProvider = Provider.autoDispose<Map<Role, int>>((ref) {
  final me = ref.watch(sessionProvider.select((s) => s?.userId));
  final people = ref.rows(Col.users).where((u) => u.isActive && u.id != me);
  return {
    for (final role in Role.values)
      if (people.where((u) => u.role == role).length case final n when n > 0) role: n,
  };
});

/// A notification that was sent, as far as the log remembers it. `only` is the role that got it,
/// or null when there was more than one.
typedef SentMessage = ({String id, String title, String to, Role? only, DateTime at});

const _sent = 'Sent a message to ';

/// Notifications that went out, newest first.
final sentMessagesProvider = Provider.autoDispose<List<SentMessage>>((ref) {
  final all = ref.watch(audienceProvider).keys;
  SentMessage read(AuditEntry e) {
    final logged = e.action.substring(_sent.length);
    final roles = {for (final name in logged.split(', ')) ?roleCalled(name)};
    // Everyone, when none of the roles that have people in them was left out.
    final isAll = roles.length > 1 && roles.containsAll(all);
    return (
      id: e.id,
      title: e.details,
      to: isAll ? 'Everyone' : receivers(logged),
      only: roles.length == 1 ? roles.single : null,
      at: e.at,
    );
  }

  return [
    for (final e in ref.rows(Col.audit))
      if (e.action.startsWith(_sent)) read(e),
  ]..sort((a, b) => b.at.compareTo(a.at));
});

/// The role that the log calls [name], such as "customer".
Role? roleCalled(String name) =>
    Role.values.where((r) => r.label.toLowerCase() == name.toLowerCase()).firstOrNull;

/// "Customers and riders" for the roles as the log writes them: "customer, rider".
String receivers(String logged) {
  final names = [for (final name in logged.split(', ')) roleCalled(name)?.people ?? name];
  final words = joinWords([for (final name in names) name.toLowerCase()]);
  return words.isEmpty ? words : words[0].toUpperCase() + words.substring(1);
}
