import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show Role;

import '../../core/brand.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/policies.dart';
import 'widgets/role_card.dart';

/// What this app is, what it does for each role, and what it is not.
class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => AppPage(
    title: 'About',
    children: [
      Center(
        child: SizedBox.square(
          // Very large words need the room more than the capsule does.
          dimension: context.roomy ? _PullApartState._size : 130,
          child: const FittedBox(child: _PullApart()),
        ),
      ),
      Column(
        children: [
          Text(appName, style: context.text.displaySmall),
          Text(
            'Version $appVersion',
            style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
          ),
        ],
      ),
      if (ref.watch(backendProvider).isDemo) const DemoCard(),
      const SectionTitle('Features'),
      for (final role in Role.values) RoleCard(role),
      const _NoAdvice(),
      PanelGroup(
        children: [
          const PrivacyRow(),
          const TermsRow(),
          PanelRow(
            icon: Icons.description_rounded,
            title: 'Licences',
            onTap: () => showLicensePage(
              context: context,
              applicationName: appName,
              applicationVersion: appVersion,
              applicationIcon: const Padding(
                padding: EdgeInsets.all(Gap.l),
                child: CapsuleMark(size: 72),
              ),
              applicationLegalese: 'Map data ${MapStyle.credit}\n${MapStyle.licence}',
            ),
          ),
        ],
      ),
    ],
  );
}

/// Both stores want people to read this in the app, too.
class _NoAdvice extends StatelessWidget {
  const _NoAdvice();

  @override
  Widget build(BuildContext context) => Panel(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 14,
      children: [
        if (context.roomy) const IconWell(Icons.health_and_safety_rounded),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: Gap.xs,
            children: [
              Text('Not medical advice', style: context.text.titleMedium),
              Text(
                'Ask a pharmacist or doctor before you start, stop or change a medicine. $appName '
                'is not a medical device and does not diagnose, treat, cure, or prevent any '
                'medical condition.',
                style: context.text.bodySmall,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// The capsule of the logo, to play with: take a half, pull it away, let go.
class _PullApart extends StatefulWidget {
  const _PullApart();

  @override
  State<_PullApart> createState() => _PullApartState();
}

class _PullApartState extends State<_PullApart> with SingleTickerProviderStateMixin {
  static const _size = 210.0, _tilt = -math.pi / 4;

  /// From the middle to the middle of the upper half.
  static final _upper = Offset.fromDirection(_tilt, _size * 0.3);

  /// How far apart the halves are at a split of 1, when [CapsulePainter] keeps their size.
  static final _reach = _size / _span(0) * 2.3 * 0.42;

  /// How much of [_pull] is in it: 1 while it is held, then down to 0 and a little past.
  late final _held = AnimationController.unbounded(vsync: this)..addListener(_listen);
  Offset _pull = Offset.zero;
  bool _byUpper = true;
  bool _shut = true;

  /// Room the capsule takes at 45 degrees, in thicknesses.
  static double _span(double split) => (2.3 * (1 + 0.42 * split) - 1) * math.sqrt1_2 + 1;

  @override
  void dispose() {
    _held.dispose();
    super.dispose();
  }

  void _listen() {
    if (_held.value < 0.03 && !_shut) Haptics.snap();
    _shut = _held.value < 0.03;
  }

  void _take(DragStartDetails at) {
    final from = at.localPosition - const Offset(_size / 2, _size / 2);
    _byUpper = from.dx * _upper.dx + from.dy * _upper.dy >= 0;
    _pull = Offset.zero;
    _held.value = 1;
  }

  void _drop(DragEndDetails _) {
    // Hardly moved, so it was a tap.
    if (_pull.distance < 6) {
      _held.value = 0;
      _pop();
    } else {
      _letGo();
    }
  }

  void _letGo() {
    if (Motion.reduced(context)) {
      _held.value = 0;
    } else {
      _held.animateWith(SpringSimulation(Motion.bouncy, _held.value, 0, 0)).ignore();
    }
  }

  Future<void> _pop() async {
    if (Motion.reduced(context)) return;
    _byUpper = true;
    _pull = _upper * 0.75;
    await _held.animateTo(1, duration: Motion.quick, curve: Motion.out);
    if (mounted) _letGo();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'The $appName capsule',
    button: true,
    onTap: _pop,
    child: RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      gestures: {
        _Grab: GestureRecognizerFactoryWithHandlers<_Grab>(
          _Grab.new,
          (grab) => grab
            ..onStart = _take
            ..onUpdate = ((d) => setState(() => _pull += d.delta))
            ..onEnd = _drop
            ..onCancel = _letGo,
        ),
      },
      child: AnimatedBuilder(
        animation: _held,
        builder: (context, _) {
          final half = (_byUpper ? _upper : -_upper) + _pull * _held.value;
          final away = math.max(0, half.distance - _upper.distance) * 2 / _reach;
          // It gives easily at first and then holds.
          final split = 1.5 * (1 - math.exp(-away / 1.5));
          return Transform.scale(
            scale: _span(split) / _span(0),
            child: CapsuleMark(
              size: _size,
              split: split,
              angle: (_byUpper ? half : -half).direction,
            ),
          );
        },
      ),
    ),
  );
}

/// Has the finger from the moment it lands, or the page would scroll instead.
class _Grab extends PanGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}
