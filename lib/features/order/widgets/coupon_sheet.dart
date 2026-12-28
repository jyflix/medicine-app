import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/cart.dart';
import '../../../core/state/reads.dart';
import '../../common/coupon_offers.dart';

/// Shows every coupon with what it would do for this basket, and takes a typed code.
Future<void> showCoupons(BuildContext context) =>
    showAppSheet<void>(context, title: 'Coupons', builder: (_) => const _Coupons());

/// Uses [coupon] on this basket.
void applyCoupon(WidgetRef ref, Coupon coupon) {
  Haptics.success();
  ref.read(cartProvider.notifier).change((c) => c.copyWith(couponCode: () => coupon.code));
}

class _Coupons extends ConsumerStatefulWidget {
  const _Coupons();

  @override
  ConsumerState<_Coupons> createState() => _CouponsState();
}

class _CouponsState extends ConsumerState<_Coupons> {
  final _code = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _use(Coupon coupon) {
    applyCoupon(ref, coupon);
    Navigator.pop(context);
  }

  void _tryCode() {
    final code = _code.text.trim().toUpperCase();
    if (code.isEmpty) return;
    final offer = ref.read(couponOffersProvider).where((o) => o.coupon.code == code).firstOrNull;
    if (offer != null && offer.problem == null) return _use(offer.coupon);
    setState(() => _error = offer?.problem ?? 'We do not know the code $code.');
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)();
    final offers = [...ref.watch(couponOffersProvider).where((o) => o.coupon.liveOn(now))];
    final best = ref.watch(bestCouponProvider)?.coupon.id;
    final used = ref.watch(cartProvider.select((c) => c.couponCode));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppField(
          controller: _code,
          hint: context.roomy ? 'Type a code' : 'Code',
          icon: Icons.local_offer_outlined,
          capitalization: TextCapitalization.characters,
          textInputAction: TextInputAction.done,
          error: _error,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: (_) => _tryCode(),
          suffix: Padding(
            padding: const EdgeInsets.only(right: 6),
            child: CapsuleButton(
              label: 'Apply',
              tone: ButtonTone.soft,
              small: true,
              expand: false,
              onPressed: _tryCode,
            ),
          ),
        ),
        const SizedBox(height: Gap.l),
        for (final offer in offers)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _Ticket(
              offer,
              isBest: offer.coupon.id == best,
              isUsed: offer.coupon.code == used && offer.problem == null,
              onTap: offer.problem == null ? () => _use(offer.coupon) : null,
            ),
          ),
        if (offers.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Gap.xl),
            child: Text(
              'No offers are running right now. If someone gave you a code, type it above.',
              textAlign: TextAlign.center,
              style: context.text.bodySmall,
            ),
          ),
      ],
    );
  }
}

/// A coupon you could tear off: what it is worth on the stub, the small print beside it.
class _Ticket extends StatelessWidget {
  const _Ticket(this.offer, {required this.isBest, required this.isUsed, required this.onTap});

  final CouponOffer offer;
  final bool isBest;
  final bool isUsed;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final coupon = offer.coupon;
    final open = offer.problem == null;
    final (big, small) = switch (coupon.kind) {
      CouponKind.percent => ('${coupon.value}%', 'off'),
      CouponKind.flat => ('${Money(coupon.value)}', 'off'),
      CouponKind.freeDelivery => ('Free', 'delivery'),
    };
    final (stub, stubInk) = isBest
        ? (pal.accent, pal.onAccent)
        : open
        ? (pal.soft, pal.onSoft)
        : (pal.sunken, pal.muted);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final worth = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(big, style: numberStyle(24, color: stubInk)),
        ),
        Text(small, style: context.text.labelSmall!.copyWith(color: stubInk)),
      ],
    );
    final print = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(coupon.code, style: context.text.titleMedium),
              if (isUsed)
                const Tag('In use', tone: Tone.good, icon: Icons.check_rounded)
              else if (isBest)
                const Tag('Best for you'),
            ],
          ),
        ),
        const SizedBox(height: 2),
        Text(coupon.details, style: context.text.bodySmall),
        const SizedBox(height: 6),
        Text(
          offer.problem ??
              (offer.saves.isPositive ? 'Saves you ${offer.saves} now' : 'Ready to use'),
          style: context.text.labelMedium!.copyWith(color: open ? pal.good : pal.muted),
        ),
      ],
    );
    final body = CustomPaint(
      painter: _TicketPainter(body: pal.bg, stub: stub, seam: scale > 1.5 ? null : 92),
      child: scale > 1.5
          ? Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$big $small', style: numberStyle(22, color: open ? pal.ink : pal.muted)),
                  const SizedBox(height: 6),
                  print,
                ],
              ),
            )
          : IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 92,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Center(child: worth),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
                      child: print,
                    ),
                  ),
                ],
              ),
            ),
    );
    return Pressable(
      onTap: onTap,
      depth: 0.98,
      label:
          '${coupon.code}. ${coupon.details} '
          '${offer.problem ?? (isUsed
                  ? 'In use.'
                  : offer.saves.isPositive
                  ? 'Saves you ${offer.saves}.'
                  : 'Ready to use.')}',
      shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
      child: body,
    );
  }
}

class _TicketPainter extends CustomPainter {
  const _TicketPainter({required this.body, required this.stub, required this.seam});

  final Color body;
  final Color stub;

  /// Where the stub tears off. Null for a ticket without one.
  final double? seam;

  @override
  void paint(Canvas canvas, Size size) {
    final whole = Path()
      ..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(Corner.m)));
    final at = seam;
    if (at == null) {
      canvas.drawPath(whole, Paint()..color = body);
      return;
    }
    final bites = Path()
      ..addOval(Rect.fromCircle(center: Offset(at, 0), radius: 8))
      ..addOval(Rect.fromCircle(center: Offset(at, size.height), radius: 8));
    canvas
      ..save()
      ..clipPath(Path.combine(PathOperation.difference, whole, bites))
      ..drawRect(Offset.zero & size, Paint()..color = body)
      ..drawRect(Rect.fromLTWH(0, 0, at, size.height), Paint()..color = stub);
    final dash = Paint()
      ..color = body
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var y = 14.0; y < size.height - 12; y += 9) {
      canvas.drawLine(Offset(at, y), Offset(at, y + 3), dash);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TicketPainter old) =>
      body != old.body || stub != old.stub || seam != old.seam;
}
