import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/state/reads.dart';
import 'audit_words.dart';

/// An entry of the log with the words for it.
typedef Activity = ({AuditEntry entry, AuditLine line, String who});

/// Everything in the log, newest first.
final activityProvider = Provider.autoDispose<List<Activity>>(
  (ref) => _told(ref, ref.rows(Col.audit)),
);

/// What the log has about a person or an order: what was done to them, and what they did.
final activityAboutProvider = Provider.autoDispose.family<List<Activity>, String>(
  (ref, id) => _told(ref, ref.rows(Col.audit).where((e) => e.actorId == id || e.subjectId == id)),
);

List<Activity> _told(Ref ref, Iterable<AuditEntry> entries) {
  final me = ref.watch(sessionProvider.select((s) => s?.userId));
  return [
    for (final e in entries)
      (entry: e, line: describe(e), who: e.actorId == me ? 'You' : e.actorName),
  ]..sort((a, b) => b.entry.at.compareTo(a.entry.at));
}

/// Which part of the log is on show. Null means everybody, or everything.
typedef ActivityFilter = ({String? by, AuditKind? kind, String typed});

/// Everybody and everything: what the page shows before anybody chooses.
const wholeLog = (by: null, kind: null, typed: '');

/// A day of the log, newest entries first.
typedef ActivityDay = ({DateTime day, List<Activity> entries});

/// The part of the log that fits a filter, the latest day first. An entry fits when it has all
/// the typed words in it, in any order.
final activityDaysProvider = Provider.autoDispose.family<List<ActivityDay>, ActivityFilter>((
  ref,
  filter,
) {
  final words = filter.typed.toLowerCase().split(' ')..removeWhere((w) => w.isEmpty);
  final days = <DateTime, List<Activity>>{};
  for (final a in ref.watch(activityProvider)) {
    if (filter.by != null && a.entry.actorId != filter.by) continue;
    if (filter.kind != null && a.line.kind != filter.kind) continue;
    if (words.isNotEmpty) {
      final text = '${a.who} ${a.entry.actorName} ${a.line.did} ${a.line.note}'.toLowerCase();
      if (!words.every(text.contains)) continue;
    }
    (days[dayOf(a.entry.at)] ??= []).add(a);
  }
  return [for (final MapEntry(:key, :value) in days.entries) (day: key, entries: value)];
});

/// Whoever is in the log, those with the latest entries first.
final activeOnesProvider = Provider.autoDispose<List<({String id, String who})>>((ref) {
  final seen = <String>{};
  return [
    for (final a in ref.watch(activityProvider))
      if (seen.add(a.entry.actorId)) (id: a.entry.actorId, who: a.who),
  ];
});

/// The page of what an entry is about, if that still exists.
String? pageOf(WidgetRef ref, (AuditSubject, String)? about) {
  if (about == null) return null;
  final (subject, name) = about;
  final db = ref.read(backendProvider).db;
  switch (subject) {
    case AuditSubject.order:
      final order = db.all(Col.orders).where((o) => o.number == name).firstOrNull;
      return order == null ? null : Paths.adminOrder(order.id);
    case AuditSubject.product:
      final product = db.all(Col.products).where((p) => p.name == name).firstOrNull;
      return product == null ? null : Paths.shopProduct(product.id);
    case AuditSubject.coupon:
      final coupon = db.all(Col.coupons).where((c) => c.code == name).firstOrNull;
      return coupon == null ? null : Paths.coupon(coupon.id);
    case AuditSubject.person:
      final people = db.all(Col.users).where((u) => u.name == name);
      // Two people with the same name: the log cannot say which one it was.
      return people.length == 1 ? Paths.adminPerson(people.first.id) : null;
  }
}
