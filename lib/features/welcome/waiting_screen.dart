import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../app/reveal.dart';
import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../../core/state/settings.dart';
import '../common/role_switch.dart';

/// For people who have an account but may not use the pharmacy: an admin still has to approve
/// them, or has blocked them. The router moves them on the moment that changes.
class WaitingScreen extends ConsumerStatefulWidget {
  const WaitingScreen({super.key});

  @override
  ConsumerState<WaitingScreen> createState() => _WaitingScreenState();
}

class _WaitingScreenState extends ConsumerState<WaitingScreen> {
  /// Whoever was here last. While they leave there is nobody, but the page is still in view.
  AppUser? _last;

  @override
  Widget build(BuildContext context) {
    final me = _last = ref.watch(meProvider) ?? _last;
    final status = me?.status ?? UserStatus.pending;
    final shop = ref.row(Col.settings, 'shop');
    final isDemo = ref.watch(backendProvider).isDemo;
    final large = MediaQuery.textScalerOf(context).scale(1) >= 1.4;
    return AppPage(
      title: switch (status) {
        UserStatus.pending => 'Almost there',
        UserStatus.blocked => 'Account blocked',
        UserStatus.active => 'You are approved',
      },
      bottom: switch (status) {
        UserStatus.blocked when shop != null => CapsuleButton(
          label: 'Call the pharmacy',
          icon: Icons.call_rounded,
          celebrate: false,
          onPressed: () => Launch.call(context, shop.phone),
        ),
        // In the demo there is nobody else to say yes.
        UserStatus.pending when isDemo => Builder(
          builder: (context) => CapsuleButton(
            label: 'Step in as the admin',
            celebrate: false,
            onPressed: () => enterRole(context, ref, Role.admin, from: globalRect(context)),
          ),
        ),
        _ => null,
      },
      children: [
        Center(
          child: Swap(
            child: Spot(key: ValueKey(status), switch (status) {
              UserStatus.pending => SpotKind.waiting,
              UserStatus.blocked => SpotKind.messages,
              UserStatus.active => SpotKind.allDone,
            }, size: large ? 120 : 180),
          ),
        ),
        if (status == UserStatus.blocked)
          _Blocked(isDemo: isDemo, isCustomer: me?.role == Role.customer)
        else if (me != null)
          _NextSteps(me, isDemo: isDemo),
        if (shop != null) _Contacts(shop, withCall: status != UserStatus.blocked),
        PanelGroup(
          children: [
            PanelRow(
              title: 'Sign out',
              icon: Icons.logout_rounded,
              tone: Tone.bad,
              onTap: () => leaveRole(context, ref),
            ),
          ],
        ),
      ],
    );
  }
}

/// What being blocked means, and what to do about it.
class _Blocked extends StatelessWidget {
  const _Blocked({required this.isDemo, required this.isCustomer});

  final bool isDemo;
  final bool isCustomer;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        [
          'The pharmacy has blocked this account for now. If you think that is a mistake, call or '
              'write to them.',
          // A server also ends the session, so there the way back is to sign in.
          isDemo
              ? 'This page moves on by itself once they let you back in.'
              : 'Once they let you back in, sign in again.',
        ].join(' '),
        style: context.text.bodyLarge,
      ),
      // Blocking takes the reminders off the phone, and nothing else would say so.
      if (isCustomer) ...[
        const SizedBox(height: Gap.l),
        Panel(
          color: context.pal.warnSoft,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.alarm_off_rounded, size: 22, color: context.pal.warn),
              const SizedBox(width: Gap.m),
              Expanded(
                child: Text(
                  'Until then your medicine reminders do not ring. Set an alarm so that you do '
                  'not miss a dose.',
                  style: context.text.bodyMedium,
                ),
              ),
            ],
          ),
        ),
      ],
    ],
  );
}

/// What has happened, what is happening and what comes after.
class _NextSteps extends ConsumerWidget {
  const _NextSteps(this.me, {required this.isDemo});

  final AppUser me;
  final bool isDemo;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Panel(
    child: Column(
      children: [
        _Step(
          _Stage.done,
          title: me.role == Role.rider ? 'You signed up as a rider' : 'You signed up as shop staff',
          body: dayTimeLabel(me.createdAt, ref.watch(clockProvider)()),
        ),
        _Step(
          _Stage.now,
          title: 'An admin looks at your details',
          body: !isDemo
              ? 'They may call you on ${phoneLabel(me.phone)}.'
              : ref.watch(settingsProvider.select((s) => s.lively))
              ? 'In the demo one says yes within a few seconds. You can also step in and do it '
                    'yourself.'
              : 'In the demo that can be you. Step in and say yes.',
        ),
        const _Step(
          _Stage.ahead,
          title: 'You can start',
          body: 'This page moves on by itself as soon as they say yes.',
        ),
      ],
    ),
  );
}

enum _Stage {
  done('Done'),
  now('Now'),
  ahead('Next');

  const _Stage(this.word);
  final String word;
}

class _Step extends StatelessWidget {
  const _Step(this.stage, {required this.title, required this.body});

  final _Stage stage;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final last = stage == _Stage.ahead;
    CustomPaint mark(double seconds) => CustomPaint(
      painter: _StepPainter(stage, seconds: seconds, pal: pal),
    );
    return MergeSemantics(
      child: Semantics(
        label: stage.word,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 28,
                child: stage == _Stage.now
                    ? Ambient(builder: (context, seconds, _) => mark(seconds))
                    : mark(0),
              ),
              const SizedBox(width: Gap.l),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(top: 3, bottom: last ? 0 : 22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: context.text.titleMedium!.copyWith(color: last ? pal.muted : null),
                      ),
                      const SizedBox(height: 2),
                      Text(body, style: context.text.bodySmall),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A dot for one step and the line down to the next one.
class _StepPainter extends CustomPainter {
  const _StepPainter(this.stage, {required this.seconds, required this.pal});

  final _Stage stage;
  final double seconds;
  final Pal pal;

  @override
  void paint(Canvas canvas, Size size) {
    const r = 14.0;
    const at = Offset(r, r);
    if (stage != _Stage.ahead) {
      canvas.drawLine(
        const Offset(r, r * 2 + 4),
        Offset(r, size.height - 4),
        Paint()
          ..color = stage == _Stage.done ? pal.primary : pal.line
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );
    }
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = stage == _Stage.now ? pal.primary : pal.line;
    switch (stage) {
      case _Stage.done:
        canvas
          ..drawCircle(at, r, Paint()..color = pal.primary)
          ..drawPath(
            Path()
              ..moveTo(8.5, 14.5)
              ..lineTo(12.5, 18.5)
              ..lineTo(19.5, 10.5),
            ring
              ..color = pal.onPrimary
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round,
          );
      case _Stage.now:
        // One slow breath every two seconds.
        final breath = 0.5 - 0.5 * math.cos(seconds * math.pi);
        canvas
          ..drawCircle(at, r, Paint()..color = pal.soft)
          ..drawCircle(at, r - 1.5, ring)
          ..drawCircle(at, 4 + 2.5 * breath, Paint()..color = pal.primary);
      case _Stage.ahead:
        canvas.drawCircle(at, r - 1.5, ring);
    }
  }

  @override
  bool shouldRepaint(_StepPainter old) =>
      stage != old.stage || seconds != old.seconds || pal != old.pal;
}

/// Every way to reach the pharmacy. [withCall] is false where a button does that.
class _Contacts extends StatelessWidget {
  const _Contacts(this.shop, {required this.withCall});

  final ShopSettings shop;
  final bool withCall;

  @override
  Widget build(BuildContext context) {
    final rows = [
      if (withCall)
        PanelRow(
          title: 'Call',
          subtitle: phoneLabel(shop.phone),
          icon: Icons.call_rounded,
          onTap: () => Launch.call(context, shop.phone),
        ),
      if (shop.whatsapp.isNotEmpty)
        PanelRow(
          title: 'WhatsApp',
          subtitle: phoneLabel(shop.whatsapp),
          icon: Icons.chat_rounded,
          onTap: () => Launch.whatsapp(context, shop.whatsapp),
        ),
      if (shop.email.isNotEmpty)
        PanelRow(
          title: 'Email',
          subtitle: shop.email,
          icon: Icons.mail_rounded,
          onTap: () => Launch.email(context, shop.email),
        ),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle('Ask ${shop.name}'),
        const SizedBox(height: Gap.m),
        PanelGroup(children: rows),
      ],
    );
  }
}
