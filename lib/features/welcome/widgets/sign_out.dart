import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/role_switch.dart';

/// What signing out means for somebody who relies on this phone to ring for their medicines,
/// or null when nobody does. In the demo nobody does.
String? silencedReminders(WidgetRef ref) {
  final backend = ref.read(backendProvider);
  final rings = !backend.isDemo && backend.db.all(Col.reminders).any((r) => r.active);
  return rings
      ? 'Your medicine reminders will not ring on this phone until you sign in again.'
      : null;
}

/// Signs out. It can be undone by signing in again, so it only asks first when reminders would
/// fall silent without anyone noticing.
Future<void> signOut(BuildContext context, WidgetRef ref) async {
  if (silencedReminders(ref) case final warning?) {
    final sure = await askFirst(
      context,
      title: 'Sign out?',
      body: warning,
      confirm: 'Sign out',
      cancel: 'Stay',
    );
    if (!sure || !context.mounted) return;
  }
  await leaveRole(context, ref);
}
