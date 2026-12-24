import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' show BuildContext;
import 'package:pillion_core/pillion_core.dart';

import '../../core/state/reads.dart';

/// Which prescriptions wait for a pharmacist, and what each of them is about.

/// Opens a prescription. After the decision the next one that waits slides in, except for
/// whoever came [fromOrder]: they go back to it, because it can go on now.
void openPrescription(BuildContext context, String id, {bool fromOrder = false}) =>
    context.push<void>(Paths.shopPrescription(id), extra: fromOrder ? _fromOrder : null).ignore();

const _fromOrder = 'order';

bool cameFromOrder(BuildContext context) => GoRouterState.of(context).extra == _fromOrder;

/// Waiting for an answer, the longest wait first.
final rxWaitingProvider = Provider<List<Prescription>>(
  (ref) =>
      [...ref.watch(prescriptionsProvider).where((rx) => rx.status == RxStatus.pending)]
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt)),
);

/// Approved or not accepted, the latest decision first.
final rxDecidedProvider = Provider<List<Prescription>>((ref) {
  DateTime at(Prescription rx) => rx.reviewedAt ?? rx.createdAt;
  return [...ref.watch(prescriptionsProvider).where((rx) => rx.status != RxStatus.pending)]
    ..sort((a, b) => at(b).compareTo(at(a)));
});

/// The new order that cannot be accepted before this prescription is checked.
final orderHeldUpByProvider = Provider.family<Order?, String>(
  (ref, id) => ref
      .watch(openOrdersProvider)
      .where((o) => o.prescriptionId == id && o.status == OrderStatus.placed)
      .firstOrNull,
);

/// Prescriptions that match what was typed: a patient, a customer, a doctor or a phone number.
Iterable<Prescription> findPrescriptions(Iterable<Prescription> all, String typed) {
  final words = typed.trim().toLowerCase();
  if (words.isEmpty) return all;
  final digits = words.replaceAll(RegExp(r'\D'), '');
  return all.where(
    (rx) =>
        '${rx.patientName}\n${rx.customerName}\n${rx.doctorName}'.toLowerCase().contains(words) ||
        // Three digits of a phone number are too common to mean anything on their own.
        (digits.length > 3 && rx.customerPhone.replaceAll(RegExp(r'\D'), '').contains(digits)),
  );
}

/// Who it is for, as the customer's family has them on record. Null for a name that is not
/// among them.
Patient? patientOf(Prescription rx, AppUser? customer) {
  final name = rx.patientName.trim().toLowerCase();
  return customer?.patients.where((p) => p.name.trim().toLowerCase() == name).firstOrNull;
}
