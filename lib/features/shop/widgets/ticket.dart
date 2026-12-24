import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/cart.dart';
import '../../../core/state/reads.dart';
import '../glance.dart';
import 'pack_flight.dart';

/// A coupon as a paper ticket. "Use" tears off the stub with the code on it and throws it
/// into the basket. Taken out again, the stub comes back and the ticket is whole.
class CouponTicket extends ConsumerStatefulWidget {
  const CouponTicket({super.key, required this.offer});

  final Offer offer;

  @override
  ConsumerState<CouponTicket> createState() => _CouponTicketState();
}

class _CouponTicketState extends ConsumerState<CouponTicket> with SingleTickerProviderStateMixin {
  /// Where the stub is: 0 on the ticket, 1 torn off and hanging by its corner, 2 gone.
  late final _off = AnimationController(vsync: this, upperBound: 2, value: _isIn ? 2 : 0)
    ..addListener(_rip);
  final _stub = GlobalKey();
  int _holes = 0;

  Coupon get _coupon => widget.offer.coupon;
  bool get _isIn => ref.read(cartProvider).couponCode == _coupon.code;

  static const _hang = 0.2;

  /// The holes give way one after another, and you feel each of them.
  void _rip() {
    final holes = (_off.value * 5).floor();
    if (holes > _holes && holes <= 5) Haptics.tick();
    _holes = holes;
  }

  Future<void> _use() async {
    if (_off.value > 0) return;
    final cart = ref.read(cartProvider.notifier);
    void put() => cart.change((c) => c.copyWith(couponCode: () => _coupon.code));
    if (Motion.reduced(context)) {
      _off.value = 2;
      return put();
    }
    await _off.animateTo(1, duration: const Duration(milliseconds: 280), curve: Curves.easeInOut);
    final stub = _stub.currentContext;
    if (!mounted || stub == null || !stub.mounted) return put();
    final size = stub.size!;
    final flies = PackFlight.toss(
      stub,
      // A stub under its ticket is much wider than one beside it.
      art: _StubFace(_coupon.code, edge: size.width > size.height * 1.6 ? _Edge.top : _Edge.left),
      size: size,
      grains: [context.pal.accent, context.pal.primary],
      turn: _hang,
    );
    put();
    if (flies) {
      _off.value = 2;
    } else {
      await _off.animateTo(2, duration: const Duration(milliseconds: 340), curve: Curves.easeIn);
    }
  }

  void _takeOut() =>
      ref.read(cartProvider.notifier).change((c) => c.copyWith(couponCode: () => null));

  /// The basket holds one code at a time, so another ticket may push this one out.
  void _follow(bool isIn) {
    if (isIn) {
      if (_off.value == 0) _off.value = 2;
    } else if (Motion.reduced(context)) {
      _off.value = 0;
    } else {
      _off
          .animateTo(0, duration: const Duration(milliseconds: 420), curve: Motion.pop)
          .whenComplete(Haptics.snap);
    }
  }

  @override
  void dispose() {
    _off.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      cartProvider.select((c) => c.couponCode == _coupon.code),
      (_, isIn) => _follow(isIn),
    );
    final isIn = ref.watch(cartProvider.select((c) => c.couponCode == _coupon.code));
    final pal = context.pal;
    final never = widget.offer.never != null;
    // Used now, it would only push a better code out of the basket.
    final quiet = never || (widget.offer.idle && !isIn);
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
        // With large words the stub goes under the ticket, over the whole width.
        final below = scale > 1.35 || box.maxWidth < 270;
        final wide = below
            ? box.maxWidth
            : math.min(112 * scale.clamp(1.0, 1.35), box.maxWidth * 0.34);
        final main = ClipPath(
          clipper: _PartClipper(below ? _Edge.bottom : _Edge.right),
          child: ColoredBox(
            color: never ? pal.sunken : pal.surface,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 18, 18),
              child: _Words(widget.offer, isIn: isIn),
            ),
          ),
        );
        final stub = SizedBox(
          width: wide,
          height: below ? 76 * scale.clamp(1.0, 1.5) : null,
          child: _Stub(
            key: _stub,
            code: _coupon.code,
            off: _off,
            edge: below ? _Edge.top : _Edge.left,
            isIn: isIn,
            quiet: quiet,
            onUse: quiet ? null : _use,
            onTakeOut: _takeOut,
          ),
        );
        return below
            ? Column(
                children: [
                  SizedBox(width: double.infinity, child: main),
                  stub,
                ],
              )
            : IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: main),
                    stub,
                  ],
                ),
              );
      },
    );
  }
}

/// What it gives, and in plain words what it still needs.
class _Words extends ConsumerWidget {
  const _Words(this.offer, {required this.isIn});

  final Offer offer;
  final bool isIn;

  /// The icon with the space after it, so that the line under it can start where the words do.
  static const double _icon = 23;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal;
    final now = ref.watch(clockProvider)();
    final (icon, words, tone) = _state(ref);
    final c = offer.coupon;
    final style = context.text.labelMedium!.copyWith(height: 1.35);
    final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          switch (c.kind) {
            CouponKind.percent => '${c.value}% off',
            CouponKind.flat => '${Money(c.value)} off',
            CouponKind.freeDelivery => 'Free delivery',
          },
          style: context.text.headlineMedium!.copyWith(
            color: offer.never == null ? null : pal.muted,
          ),
        ),
        const SizedBox(height: 2),
        Text(c.details, style: context.text.bodySmall),
        const SizedBox(height: 10),
        Swap(
          alignment: Alignment.centerLeft,
          child: Row(
            key: ValueKey(words),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: _icon,
                height: style.fontSize! * style.height! * scale,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Icon(icon, size: math.min(_icon - 6, 17 * scale), color: tone),
                ),
              ),
              Expanded(
                child: Text(words, style: style.copyWith(color: tone)),
              ),
            ],
          ),
        ),
        if (offer.never == null && !_isFar(now))
          Padding(
            padding: const EdgeInsets.only(left: _icon),
            child: Text(_ends(now), style: context.text.bodySmall),
          ),
      ],
    );
  }

  (IconData, String, Color) _state(WidgetRef ref) {
    final pal = ref.context.pal;
    final c = offer.coupon;
    if (offer.never case final never?) {
      return (
        Icons.block_rounded,
        c.firstOrderOnly ? 'First order only' : never.replaceAll('.', ''),
        pal.muted,
      );
    }
    if (ref.watch(cartProvider.select((cart) => cart.isEmpty))) {
      return (
        Icons.shopping_basket_outlined,
        c.minOrder.isZero ? 'For any basket' : 'For baskets from ${c.minOrder}',
        pal.ink,
      );
    }
    if (offer.short.isPositive) {
      return (
        Icons.add_circle_outline_rounded,
        'Add ${offer.short} more${isIn ? ' and it counts' : ''}',
        pal.ink,
      );
    }
    if (offer.idle) {
      return (Icons.check_circle_outline_rounded, 'Delivery is already free', pal.ink);
    }
    return (
      isIn ? Icons.check_circle_rounded : Icons.savings_rounded,
      '${isIn ? 'You save' : 'Saves you'} ${offer.saves}',
      pal.good,
    );
  }

  /// The last day only matters once it is close.
  bool _isFar(DateTime now) => offer.coupon.endsAt.difference(now).inDays > 13;

  String _ends(DateTime now) =>
      'Ends ${switch (dayLabel(offer.coupon.endsAt, now)) {
        'Today' => 'today',
        'Tomorrow' => 'tomorrow',
        final day => day,
      }}';
}

/// The end with the code. Under it lies what is there once it is torn off.
class _Stub extends StatelessWidget {
  const _Stub({
    super.key,
    required this.code,
    required this.off,
    required this.edge,
    required this.isIn,
    required this.quiet,
    required this.onUse,
    required this.onTakeOut,
  });

  final String code;
  final Animation<double> off;
  final _Edge edge;
  final bool isIn, quiet;
  final VoidCallback? onUse;
  final VoidCallback onTakeOut;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: off,
    builder: (context, stub) {
      final hang = off.value.clamp(0.0, 1.0), fall = (off.value - 1).clamp(0.0, 1.0);
      return Stack(
        clipBehavior: Clip.none,
        children: [
          if (isIn)
            Positioned.fill(
              child: Opacity(
                opacity: fall,
                child: _InBasket(code: code, onTakeOut: onTakeOut),
              ),
            ),
          if (fall < 1)
            Positioned.fill(
              child: Transform.translate(
                offset: Offset(8 * hang + 26 * fall, 5 * hang + 150 * fall * fall),
                child: Transform.rotate(
                  angle: _CouponTicketState._hang * hang + 0.5 * fall,
                  alignment: Alignment.topLeft,
                  child: Opacity(opacity: 1 - fall, child: stub),
                ),
              ),
            ),
        ],
      );
    },
    child: Pressable(
      onTap: onUse,
      label: quiet ? null : 'Use $code',
      depth: 0.96,
      child: _StubFace(code, edge: edge, quiet: quiet),
    ),
  );
}

class _StubFace extends StatelessWidget {
  const _StubFace(this.code, {required this.edge, this.quiet = false});

  final String code;
  final _Edge edge;
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final ink = quiet ? pal.muted : pal.onAccent;
    return ClipPath(
      clipper: _PartClipper(edge),
      child: AnimatedContainer(
        duration: Motion.reduced(context) ? Duration.zero : Motion.base,
        color: quiet ? pal.sunken : pal.accent,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!quiet) Text('Use', style: context.text.headlineSmall!.copyWith(color: ink)),
                  Text(
                    code,
                    style: numberStyle(
                      12.5,
                      weight: FontWeight.w600,
                      color: ink,
                    ).copyWith(letterSpacing: 0.4),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Where the stub was. A tap takes the code out of the basket again.
class _InBasket extends StatelessWidget {
  const _InBasket({required this.code, required this.onTakeOut});

  final String code;
  final VoidCallback onTakeOut;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTakeOut,
    label: '$code is in your basket. Take it out',
    child: Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.shopping_basket_rounded, size: 24, color: context.pal.good),
              const SizedBox(height: 3),
              Text(
                code,
                style: numberStyle(12.5, weight: FontWeight.w600, color: context.pal.ink),
              ),
              const SizedBox(height: 3),
              Text(
                'Take out',
                style: context.text.labelMedium!.copyWith(color: context.pal.primaryText),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

enum _Edge { left, top, right, bottom }

/// Round corners on three sides, and a row of half holes on the fourth, where the other
/// part was or is. Two of them side by side make the perforation.
class _PartClipper extends CustomClipper<Path> {
  const _PartClipper(this.edge);

  final _Edge edge;

  static const double _notch = 9, _hole = 2.2, _step = 9;

  @override
  Path getClip(Size size) {
    const round = Radius.circular(24);
    final down = edge == _Edge.left || edge == _Edge.right;
    Radius corner(_Edge a, _Edge b) => edge == a || edge == b ? Radius.zero : round;
    final sheet = Path()
      ..addRRect(
        RRect.fromRectAndCorners(
          Offset.zero & size,
          topLeft: corner(_Edge.left, _Edge.top),
          topRight: corner(_Edge.right, _Edge.top),
          bottomLeft: corner(_Edge.left, _Edge.bottom),
          bottomRight: corner(_Edge.right, _Edge.bottom),
        ),
      );
    final long = down ? size.height : size.width;
    final across = switch (edge) {
      _Edge.left || _Edge.top => 0.0,
      _Edge.right => size.width,
      _Edge.bottom => size.height,
    };
    Offset at(double along) => down ? Offset(across, along) : Offset(along, across);
    final holes = Path()
      ..addOval(Rect.fromCircle(center: at(0), radius: _notch))
      ..addOval(Rect.fromCircle(center: at(long), radius: _notch));
    final row = long - 2 * _notch - 6;
    final n = math.max(1, (row / _step).round());
    for (var i = 0; i <= n; i++) {
      holes.addOval(
        Rect.fromCircle(
          center: at(lerpDouble(_notch + 5, long - _notch - 5, i / n)!),
          radius: _hole,
        ),
      );
    }
    return Path.combine(PathOperation.difference, sheet, holes);
  }

  @override
  bool shouldReclip(_PartClipper old) => old.edge != edge;
}
