import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/backend/local_backend.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/demo_restart.dart';

/// Whether somebody can sign in to the demo as [role], with the number [phone] if they have typed
/// one. People try everything there, so the account may be blocked or deleted. Then this says so,
/// and what helps.
Future<bool> mayEnter(BuildContext context, WidgetRef ref, Role role, {String phone = ''}) async {
  final AppFault fault;
  try {
    (ref.read(backendProvider) as LocalBackend).demoAccount(role, phone: phone);
    return true;
  } on AppFault catch (error) {
    fault = error;
  }
  final isBlocked = fault.code == 'blocked';
  if (isBlocked && role != Role.admin) {
    Haptics.error();
    Toast.show(
      context,
      fault.message,
      tone: Tone.warn,
      icon: Icons.lock_rounded,
      stay: const Duration(seconds: 5),
    );
  } else {
    // Nobody else can bring them back.
    await restartDemo(
      context,
      ref,
      title: isBlocked ? 'Account blocked' : 'Account deleted',
      body: 'Reset the demo to get it back.',
    );
  }
  return false;
}
