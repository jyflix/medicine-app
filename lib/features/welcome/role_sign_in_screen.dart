import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../app/reveal.dart';
import '../../core/kit.dart';
import '../common/role_switch.dart';
import 'widgets/closed_account.dart';
import 'widgets/role_stage.dart';
import 'widgets/sign_in_frame.dart';

/// Signing in to the demo as [role], in the two colours of that role. Every number gets in, and
/// becomes the number of the person whom the demo has for the role.
class RoleSignInScreen extends ConsumerStatefulWidget {
  const RoleSignInScreen(this.role, {super.key});

  final Role role;

  @override
  ConsumerState<RoleSignInScreen> createState() => _RoleSignInScreenState();
}

class _RoleSignInScreenState extends ConsumerState<RoleSignInScreen> with TickerProviderStateMixin {
  final _form = GlobalKey<FormState>();
  final _stage = GlobalKey(), _button = GlobalKey();
  final _phone = TextEditingController();

  /// Plays once as the capsule arrives, and again when it is about to open.
  late final _scene = AnimationController(vsync: this, duration: Motion.scene);
  late final _melt = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));

  /// Somebody is on their way in.
  bool _leaving = false;

  /// How long the scene plays before the emblem closes. Enough to see the door open or the scooter
  /// rear up, and for the keyboard to go.
  static const _waking = Duration(milliseconds: 380);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_scene.isDismissed && !Motion.reduced(context)) unawaited(_scene.forward());
  }

  @override
  void dispose() {
    _phone.dispose();
    _scene.dispose();
    _melt.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    final role = widget.role, phone = _phone.text;
    if (_leaving || !checkForm(_form)) return;
    FocusManager.instance.primaryFocus?.unfocus();
    if (!await mayEnter(context, ref, role, phone: phone) || !mounted) return;
    setState(() => _leaving = true);
    if (!Motion.reduced(context)) {
      unawaited(_scene.forward(from: 0));
      await Future<void>.delayed(_waking);
      if (!mounted) return;
      await _melt.forward();
      if (!mounted) return;
    }
    await enterRole(
      context,
      ref,
      role,
      phone: phone,
      // With very large letters there may be no room for the capsule.
      from: globalRect(_stage.currentContext ?? _button.currentContext!),
      accentFirst: true,
    );
    TextInput.finishAutofillContext();
    if (!mounted) return;
    _melt.value = 0;
    setState(() => _leaving = false);
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: buildTheme(widget.role, Theme.of(context).brightness),
    child: Form(
      key: _form,
      child: AutofillGroup(
        child: SignInFrame(
          art: (context, room) => SizedBox(
            // Any taller, and it would no longer look like a capsule.
            height: math.min(room.height, room.width * 0.68),
            child: RoleFlight(
              role: widget.role,
              child: RoleStage(key: _stage, role: widget.role, scene: _scene, melt: _melt),
            ),
          ),
          beside: Tag(widget.role.label),
          children: [
            MobileField(
              controller: _phone,
              helper: 'Any 10-digit number works in\u00A0this\u00A0demo',
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => unawaited(_signIn()),
            ),
            const SizedBox(height: Gap.l),
            CapsuleButton(
              key: _button,
              label: 'Continue',
              celebrate: false,
              // The capsule at the top shows what is going on.
              onPressed: () => unawaited(_signIn()),
            ),
          ],
        ),
      ),
    ),
  );
}
