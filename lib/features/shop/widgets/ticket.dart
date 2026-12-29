import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/cart.dart';
import '../../../core/state/reads.dart';
import '../../common/layout.dart' show tied;
import '../glance.dart';
import 'pack_flight.dart';
import 'shelf_parts.dart' show nameScaler;
import 'ticket_stub.dart';

/// A coupon as a paper ticket. "Apply" tears off the stub with the code on it and throws it
/// into the basket. Removed again, the stub comes back and the ticket is whole.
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
        final scale = context.letters;
        // With the very large words of some phones the stub goes under the ticket, over the whole
        // width.
        final below = scale > 1.42 || box.maxWidth < 270;
        final wide = below
            ? box.maxWidth
            : math.min(104 * math.max(1, scale).toDouble(), box.maxWidth * 0.32);
        const pad = EdgeInsets.fromLTRB(18, 16, 12, 16);
        final main = ClipPath(
          clipper: TicketClipper(below ? TicketEdge.bottom : TicketEdge.right),
          child: ColoredBox(
            color: never ? pal.sunken : pal.surface,
            child: Padding(
              padding: pad,
              child: _Words(
                widget.offer,
                isIn: isIn,
                room: box.maxWidth - (below ? 0 : wide) - pad.horizontal,
              ),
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

/// What it gives and for which orders, and one line for what matters most about it now.
class _Words extends ConsumerWidget {
  const _Words(this.offer, {required this.isIn, required this.room});

  final Offer offer;
  final bool isIn;

  /// How wide a line may be.
  final double room;

  static const double _icon = 17, _gap = 6;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal;
    final c = offer.coupon;
    // How often it can be used goes into the line with the last day.
    final (terms, often) = switch (c.details.split('. ')) {
      [final terms, final often] when often.startsWith('Valid ') => (terms, often),
      _ => (c.details, null),
    };
    final note = _note(ref, often);
    final gives = switch (c.kind) {
      CouponKind.percent => '${c.value}% off',
      CouponKind.flat => '${Money(c.value)} off',
      CouponKind.freeDelivery => 'Free delivery',
    };
    final title = context.text.headlineMedium!;
    final style = context.text.labelMedium!.copyWith(height: 1.35);
    final line = MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height!;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          gives,
          textScaler: nameScaler(context, gives, style: title, room: room),
          style: title.copyWith(color: offer.never == null ? null : pal.muted),
        ),
        const SizedBox(height: 2),
        Text(
          // Goes on below after a comma rather than in the middle of a condition.
          tied(context, terms, context.text.bodySmall!, room),
          style: context.text.bodySmall,
        ),
        Unfold(
          child: note == null
              ? null
              : Padding(
                  key: ValueKey(note.words),
                  padding: const EdgeInsets.only(top: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: _gap,
                    children: [
                      SizedBox(
                        height: line,
                        child: Icon(note.icon, size: _icon, color: note.tone),
                      ),
                      Expanded(
                        child: Text(
                          tied(context, note.words, style, room - _icon - _gap),
                          style: style.copyWith(color: note.tone),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  /// Why it cannot be used, what it saves, what is still missing, or how [often] it can be used. Only
  /// the first of them that is true. The last two also name the last day once it is close.
  ({IconData icon, String words, Color tone})? _note(WidgetRef ref, String? often) {
    final pal = ref.context.pal;
    final c = offer.coupon;
    if (offer.never case final never?) {
      return (
        icon: Icons.block_rounded,
        words: c.firstOrderOnly ? 'First order only' : never.replaceAll('.', ''),
        tone: pal.muted,
      );
    }
    final empty = ref.watch(cartProvider.select((cart) => cart.isEmpty));
    if (!empty && offer.saves.isPositive) {
      return (
        icon: isIn ? Icons.check_circle_rounded : Icons.savings_rounded,
        words: '${isIn ? 'You save' : 'Save'} ${offer.saves}',
        tone: pal.good,
      );
    }
    if (!empty && offer.idle) {
      return (
        icon: Icons.info_outline_rounded,
        words: c.kind == CouponKind.freeDelivery
            ? 'Delivery is already free'
            : 'No extra savings on this order',
        tone: pal.ink,
      );
    }
    final now = ref.watch(clockProvider)();
    // The last day only matters once it is close.
    final day = c.endsAt.difference(now).inDays > 13 ? null : midSentence(dayLabel(c.endsAt, now));
    if (!empty && offer.short.isPositive) {
      return (
        icon: Icons.add_circle_outline_rounded,
        words: ['Add ${offer.short} more', if (day != null) 'ends $day'].join(', '),
        tone: pal.ink,
      );
    }
    if (day == null) {
      return often == null ? null : (icon: Icons.repeat_rounded, words: often, tone: pal.muted);
    }
    return (
      icon: Icons.schedule_rounded,
      words: often == null ? 'Ends $day' : '$often, ends $day',
      tone: pal.warn,
    );
  }
}
