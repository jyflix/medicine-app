import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/cart.dart';
import '../../../core/state/reads.dart';
import '../glance.dart';
import 'pack_flight.dart';
import 'ticket_stub.dart';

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
      art: StubFace(
        _coupon.code,
        edge: size.width > size.height * 1.6 ? TicketEdge.top : TicketEdge.left,
      ),
      size: size,
      grains: [context.pal.accent, context.pal.primary],
      turn: TicketStub.hang,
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
          clipper: TicketClipper(below ? TicketEdge.bottom : TicketEdge.right),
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
          child: TicketStub(
            key: _stub,
            code: _coupon.code,
            off: _off,
            edge: below ? TicketEdge.top : TicketEdge.left,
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
      return c.kind == CouponKind.freeDelivery
          ? (Icons.check_circle_outline_rounded, 'Delivery is already free', pal.ink)
          : (Icons.schedule_rounded, 'Better for another basket', pal.ink);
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
