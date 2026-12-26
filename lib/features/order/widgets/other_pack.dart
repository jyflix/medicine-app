import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/layout.dart';
import 'safety_block.dart';

/// Something else for an item that the shop does not have: both packs as the two halves of a
/// capsule, and a yes or a no. Nothing while there is no such question.
///
/// It goes by the order and not by its own buttons, so it ends in the same way when the time is
/// up or the shop finds the item after all.
class OtherPack extends ConsumerStatefulWidget {
  const OtherPack(this.order, {super.key});

  final Order order;

  @override
  ConsumerState<OtherPack> createState() => _OtherPackState();
}

class _OtherPackState extends ConsumerState<OtherPack> with SingleTickerProviderStateMixin {
  /// How the answer looks, once there is one.
  late final _end = AnimationController(vsync: this)..addListener(_onEnd);

  /// The order as it was when the shop asked. Stays until the answer has been seen.
  Order? _asked;

  /// Whether the other pack goes into the bag. Null as long as nobody has said so.
  bool? _yes;
  bool _hasClicked = false;

  @override
  void initState() {
    super.initState();
    if (widget.order.offer != null) _asked = widget.order;
  }

  @override
  void didUpdateWidget(OtherPack old) {
    super.didUpdateWidget(old);
    final order = widget.order;
    if (order.offer != null) {
      _end.value = 0;
      _asked = order;
      _yes = null;
      _hasClicked = false;
    } else if (_asked?.offer case final offer? when _yes == null) {
      final yes = order.lineOf(offer.insteadId) != null;
      // The shop has found it after all, or calls. The bag is as it was, so nothing moves in it.
      final same = !yes && order.lineOf(offer.productId) != null;
      same || Motion.reduced(context) ? _asked = null : _finish(yes: yes);
    }
  }

  @override
  void dispose() {
    _end.dispose();
    super.dispose();
  }

  void _finish({required bool yes}) {
    _yes = yes;
    _end.duration = Duration(milliseconds: yes ? 1300 : 700);
    _end.forward(from: 0).then((_) {
      if (mounted && _yes != null) setState(() => _asked = null);
    }).ignore();
  }

  void _onEnd() {
    if (_yes != true || _hasClicked || _end.value < _Halves.click) return;
    _hasClicked = true;
    Haptics.snap();
  }

  Future<void> _answer({required bool yes}) =>
      ref.read(apiProvider).answerOffer(widget.order.id, yes: yes);

  @override
  Widget build(BuildContext context) {
    final asked = _asked;
    final line = asked?.lineOf(asked.offer!.productId);
    return Part(line == null ? null : _card(context, asked!, line));
  }

  Widget _card(BuildContext context, Order order, OrderLine line) {
    final pal = context.pal, text = context.text, roomy = context.roomy, offer = order.offer!;
    final find = ref.watch(findProductProvider), shop = ref.watch(shopProvider);
    final clock = ref.watch(clockProvider);
    final other = find(offer.insteadId), isAll = order.lines.length == 1;
    final notes = other == null ? const <SafetyNote>[] : _notes(order, line, other, find);
    final after = other == null
        ? null
        : offerPreview(order, line, other, offer.qty, price: offer.price, shop: shop);
    final ring = CountdownRing(
      endsAt: offer.until,
      total: offerOpenFor,
      clock: clock,
      size: 58,
      child: Countdown(endsAt: offer.until, clock: clock),
    );
    final until = clockLabel(offer.until);
    final name = other == null ? '' : nameBeside(other, line);
    return Panel(
      child: IgnorePointer(
        ignoring: _yes != null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (other == null) ...[
              Text('${line.name} is out of stock', style: text.titleMedium),
              const SizedBox(height: 4),
              Text('What we had in mind instead has gone too.', style: text.bodySmall),
            ] else ...[
              Semantics(
                container: true,
                label:
                    '${line.name} is out of stock. Instead of it '
                    '${count(offer.qty, 'pack')} of $name, ${other.pack}',
                excludeSemantics: true,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: _Halves.widest),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AnimatedBuilder(
                          animation: _end,
                          builder: (context, _) =>
                              _Halves(line: line, other: other, yes: _yes, t: _end.value),
                        ),
                        const SizedBox(height: 10),
                        AnimatedBuilder(
                          animation: _end,
                          builder: (context, names) =>
                              _Answered(yes: _yes, t: _end.value, now: name, child: names!),
                          child: _Names(
                            gone: line.name,
                            goneDetail: 'Out of stock',
                            other: name,
                            otherDetail: packWords(offer.qty, other.pack),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: Gap.l),
              Row(
                children: [
                  Expanded(
                    child: AnimatedOpacity(
                      opacity: _yes == false ? 0 : 1,
                      duration: Motion.quick,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_change(after!.more), style: text.titleMedium),
                          Text('${after.bill.total} in all', style: text.bodySmall),
                        ],
                      ),
                    ),
                  ),
                  if (roomy)
                    AnimatedOpacity(
                      opacity: _yes == null ? 1 : 0,
                      duration: Motion.quick,
                      child: ring,
                    ),
                ],
              ),
              if (notes.isNotEmpty) ...[const SizedBox(height: Gap.l), SafetyBlock(notes)],
              const SizedBox(height: Gap.l),
              CapsuleButton(label: 'Yes, take it', onPressed: () => _answer(yes: true)),
            ],
            const SizedBox(height: Gap.s),
            CapsuleButton(
              label: isAll ? 'No, thank you' : 'No, leave it out',
              tone: ButtonTone.soft,
              celebrate: false,
              onPressed: () => _answer(yes: false),
            ),
            if (other == null) ...[
              const SizedBox(height: Gap.s),
              CapsuleButton(
                label: 'Call the pharmacy',
                icon: Icons.call_outlined,
                tone: ButtonTone.soft,
                celebrate: false,
                onPressed: () => Launch.call(context, shop.phone),
              ),
            ],
            const SizedBox(height: 10),
            Text(
              isAll
                  ? 'With a no, or without an answer by $until, we call you.'
                  : 'Without an answer by $until we leave it out.',
              textAlign: TextAlign.center,
              style: text.bodySmall!.copyWith(color: pal.muted),
            ),
          ],
        ),
      ),
    );
  }

  /// What a pharmacist would point out about [other] for the people this account orders for, next
  /// to the rest of the bag.
  List<SafetyNote> _notes(Order order, OrderLine line, Product other, FindProduct find) {
    final all = safetyNotes(
      [
        other,
        for (final l in order.lines)
          if (l.productId != line.productId) ?find(l.productId),
      ],
      patients: ref.watch(meProvider.select((me) => me?.patients ?? const [])),
      catalogue: ref.watch(productsProvider),
    );
    return [...all.where((n) => n.productIds.contains(other.id))];
  }

  static String _change(Money more) => more.isZero
      ? 'Same price'
      : more.isNegative
      ? '${-more} less'
      : '$more more';
}

/// The pack that is missing pale on the left, the other one in colour on the right.
///
/// With a yes the capsule turns over, so that the other pack comes to where the missing one was,
/// and clicks shut around it. With a no the pale half drops out.
class _Halves extends StatelessWidget {
  const _Halves({required this.line, required this.other, required this.yes, required this.t});

  final OrderLine line;
  final Product other;
  final bool? yes;

  /// 0 as long as nobody has answered, 1 when the answer has been seen.
  final double t;

  /// Where in [t] the halves meet.
  static const click = 0.62;

  /// As far as it grows on a wide page.
  static const widest = 330.0;

  static const _gap = 8.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = math.min(box.maxWidth, widest), high = wide / 2.75, r = high / 2;
      final pal = context.pal;
      double part(double from, double to, [Curve curve = Curves.easeInOutCubic]) =>
          curve.transform(((t - from) / (to - from)).clamp(0, 1));
      final isYes = yes == true, isNo = yes == false;
      final turn = isYes ? part(0, click) : 0.0;
      final shut = isYes ? part(click - 0.1, click, Curves.easeIn) : 0.0;
      final gone = isYes ? part(click - 0.12, click + 0.12) : 0.0;
      final drop = isNo ? part(0, 0.8, Curves.easeIn) : 0.0;
      final pale = isNo ? part(0.3, 1) : 0.0;
      final gap = _gap * (1 + 2.2 * math.sin(turn * math.pi)) * (1 - shut);
      // It shrinks on its way round, or it would sweep over the words. Then it gives a little
      // where the halves meet.
      final knock = isYes ? math.sin(part(click, click + 0.2, Curves.easeOut) * math.pi) : 0.0;
      final scale = 1 - 0.45 * math.sin(turn * math.pi) + 0.05 * knock;
      final angle = turn * math.pi, art = high * 0.74;

      Widget half({
        required bool left,
        required Color color,
        required Widget pack,
        double slide = 0,
      }) {
        const flat = Radius.circular(7);
        final round = Radius.circular(r), seam = Radius.lerp(flat, Radius.zero, shut)!;
        return Positioned(
          left: left ? 0 : wide / 2 + gap / 2,
          width: wide / 2 - gap / 2,
          top: 0,
          bottom: 0,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.horizontal(
                left: left ? round : seam,
                right: left ? seam : round,
              ),
            ),
            child: Transform.translate(
              offset: Offset(slide, 0),
              // The packs stay upright while the capsule turns.
              child: Transform.rotate(
                angle: -angle,
                child: Center(child: pack),
              ),
            ),
          ),
        );
      }

      final missing = half(
        left: true,
        color: Color.lerp(pal.sunken, pal.soft, gone)!,
        pack: Opacity(
          opacity: 0.38 * (1 - gone),
          child: MedicineArt.line(line, size: art),
        ),
      );
      final found = half(
        left: false,
        color: Color.lerp(pal.soft, pal.sunken, pale)!,
        // Into the middle of the capsule once that is shut. Its own left is to the right by then.
        slide: isYes ? -wide / 4 * part(click, 0.95) : 0,
        pack: Opacity(
          opacity: 1 - 0.5 * pale,
          child: MedicineArt.product(other, size: art),
        ),
      );
      return Center(
        child: Transform.rotate(
          angle: angle,
          child: Transform.scale(
            scale: scale,
            child: SizedBox(
              width: wide,
              height: high,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: Transform.translate(
                      offset: Offset(-r * 0.3 * drop, high * 1.1 * drop),
                      child: Transform.rotate(
                        angle: -0.5 * drop,
                        child: Opacity(
                          opacity: 1 - (isNo ? part(0.45, 0.8, Curves.easeOut) : 0),
                          child: Stack(clipBehavior: Clip.none, children: [missing]),
                        ),
                      ),
                    ),
                  ),
                  found,
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// The names go when the halves begin to move. After a yes, what is in the bag now takes their
/// place.
class _Answered extends StatelessWidget {
  const _Answered({required this.yes, required this.t, required this.now, required this.child});

  final bool? yes;
  final double t;
  final String now;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (yes == null) return child;
    final text = context.text;
    return Stack(
      children: [
        Opacity(opacity: 1 - const Interval(0, 0.16).transform(t), child: child),
        if (yes!)
          Positioned.fill(
            child: Opacity(
              opacity: const Interval(_Halves.click, 0.8).transform(t),
              child: Column(
                children: [
                  Text(now, textAlign: TextAlign.center, style: text.titleSmall),
                  Text('It goes into your bag', style: text.bodySmall),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// What the two packs are called, each below its half, or one after the other when letters are
/// large.
class _Names extends StatelessWidget {
  const _Names({
    required this.gone,
    required this.goneDetail,
    required this.other,
    required this.otherDetail,
  });

  final String gone, goneDetail, other, otherDetail;

  @override
  Widget build(BuildContext context) {
    final text = context.text, muted = context.pal.muted, roomy = context.roomy;
    final align = roomy ? TextAlign.center : TextAlign.start;
    Widget name(String name, String detail, {Color? color}) => Column(
      crossAxisAlignment: roomy ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        Text(
          name,
          textAlign: align,
          style: text.titleSmall!.copyWith(color: color),
        ),
        Text(detail, textAlign: align, style: text.bodySmall),
      ],
    );
    final both = [name(gone, goneDetail, color: muted), name(other, otherDetail)];
    return roomy
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [for (final one in both) Expanded(child: one)],
          )
        : Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 10, children: both);
  }
}
