import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import '../../common/order_parts.dart';
import '../rides.dart';

/// What people hand over for [due]: the round sums above it that a few notes make.
List<Money> likelyCash(Money due) {
  final sums = {
    for (final note in const [10, 50, 100, 500]) (due.minor / (note * 100)).ceil() * note * 100,
  }..remove(due.minor);
  return [for (final sum in sums.toList()..sort()) Money(sum)];
}

/// How the customer can pay at the door. Without a UPI ID there is nothing to scan.
List<PayMethod> waysToPay(ShopSettings? shop) => [
  PayMethod.cash,
  if (shop != null && isUpiId(shop.upiId)) PayMethod.upi,
  PayMethod.card,
];

/// Collecting what is still due: cash with the change worked out, a code to scan, or the
/// amount to type into the card machine.
class PayStep extends StatelessWidget {
  const PayStep({
    super.key,
    required this.order,
    required this.shop,
    required this.method,
    required this.onMethod,
  });

  final Order order;
  final ShopSettings? shop;
  final PayMethod method;
  final ValueChanged<PayMethod> onMethod;

  @override
  Widget build(BuildContext context) {
    final due = order.dueAtDoor, shop = this.shop;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CapsuleTabs(
          options: [for (final m in waysToPay(shop)) Choice(m, m.label, icon: m.icon)],
          value: method,
          onChanged: onMethod,
        ),
        const SizedBox(height: Gap.l),
        Panel(
          child: AnimatedSize(
            duration: Motion.reduced(context) ? Duration.zero : Motion.base,
            curve: Motion.out,
            alignment: Alignment.topCenter,
            child: Swap(
              alignment: Alignment.topCenter,
              child: switch (method) {
                PayMethod.upi when shop != null => _Upi(
                  upiUri(upiId: shop.upiId, name: shop.name, amount: due, note: order.number),
                  due: due,
                ),
                PayMethod.card => _Card(due),
                _ => _Cash(due),
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// The amount, as large as it gets.
class _Amount extends StatelessWidget {
  const _Amount(this.words, this.due);

  final String words;
  final Money due;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(words, style: context.text.titleMedium!.copyWith(color: context.pal.muted)),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text('$due', style: numberStyle(56, color: context.pal.ink)),
      ),
    ],
  );
}

class _Cash extends StatefulWidget {
  const _Cash(this.due);

  final Money due;

  @override
  State<_Cash> createState() => _CashState();
}

class _CashState extends State<_Cash> {
  Money? _given;

  /// Typing an amount that none of the notes has.
  bool _other = false;

  @override
  Widget build(BuildContext context) {
    final given = _given;
    return SizedBox(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Amount('Collect in cash', widget.due),
          const SizedBox(height: Gap.l),
          Text('What do they give you?', style: context.text.titleMedium),
          const SizedBox(height: Gap.m),
          _Fan(
            children: [
              for (final sum in likelyCash(widget.due))
                _Note(
                  '$sum',
                  chosen: !_other && given == sum,
                  onTap: () => setState(() {
                    _other = false;
                    _given = sum;
                  }),
                ),
              _Note(
                'Other',
                chosen: _other,
                onTap: () => setState(() {
                  if (!_other) _given = null;
                  _other = true;
                }),
              ),
            ],
          ),
          Unfold(
            child: !_other
                ? null
                : Padding(
                    key: const ValueKey('other'),
                    padding: const EdgeInsets.only(top: Gap.m),
                    child: MoneyField(
                      label: 'They give you',
                      autofocus: true,
                      onChanged: (sum) => setState(() => _given = sum),
                    ),
                  ),
          ),
          Unfold(
            child: given == null
                ? null
                : Padding(
                    key: const ValueKey('back'),
                    padding: const EdgeInsets.only(top: Gap.l),
                    child: _Back(given - widget.due),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Notes side by side, all as wide as each other. Large letters give them two rows.
class _Fan extends StatelessWidget {
  const _Fan({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final least = MediaQuery.textScalerOf(context).scale(52) + 8;
      final fit = ((box.maxWidth + Gap.s) / (least + Gap.s)).floor().clamp(1, children.length);
      // Two rows of two rather than three and a lonely one.
      final row = fit < children.length ? math.min(fit, (children.length / 2).ceil()) : fit;
      final width = (box.maxWidth - (row - 1) * Gap.s) / row;
      return Wrap(
        spacing: Gap.s,
        runSpacing: Gap.s,
        children: [for (final child in children) SizedBox(width: width, child: child)],
      );
    },
  );
}

/// What to give back, or what is missing.
class _Back extends StatefulWidget {
  const _Back(this.change);

  final Money change;

  @override
  State<_Back> createState() => _BackState();
}

class _BackState extends State<_Back> {
  @override
  void initState() {
    super.initState();
    _show().ignore();
  }

  /// On a small phone the answer unfolds behind the button, so the page moves up for it. It
  /// stays where it is when there is nothing to move for.
  Future<void> _show() async {
    await Future<void>.delayed(Motion.base);
    if (!mounted) return;
    final box = context.findRenderObject()!, page = Scrollable.of(context).position;
    final button = MediaQuery.paddingOf(context).bottom;
    final needed = RenderAbstractViewport.of(box).getOffsetToReveal(box, 1).offset + button;
    final to = math.min(needed + Gap.l, page.maxScrollExtent);
    if (to <= page.pixels) return;
    Motion.reduced(context)
        ? page.jumpTo(to)
        : await page.animateTo(to, duration: Motion.base, curve: Motion.out);
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, change = widget.change;
    final short = change.isNegative;
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            short ? 'Still missing' : 'Give back',
            style: context.text.titleMedium!.copyWith(color: short ? pal.bad : pal.good),
          ),
          if (change.isZero)
            Text('Nothing', style: numberStyle(44, color: pal.good))
          else
            RollingMoney(
              value: short ? -change : change,
              style: numberStyle(44, color: short ? pal.bad : pal.good),
            ),
        ],
      ),
    );
  }
}

/// Money on the hand. It lifts when it is the one they gave.
class _Note extends StatelessWidget {
  const _Note(this.words, {required this.chosen, required this.onTap});

  final String words;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final ink = chosen ? pal.onPrimary : pal.onSoft;
    return Pressable(
      onTap: onTap,
      selected: chosen,
      depth: 0.93,
      shape: const RoundedRectangleBorder(borderRadius: Corner.small),
      child: Springy(
        target: chosen ? 1 : 0,
        spring: Motion.bouncy,
        builder: (context, t, child) => Transform.translate(
          offset: Offset(0, -4 * t),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Color.lerp(pal.soft, pal.primary, t.clamp(0, 1)),
              borderRadius: Corner.small,
              boxShadow: [
                if (t > 0.02)
                  BoxShadow(
                    color: pal.shadow.withValues(alpha: 0.22 * t.clamp(0, 1)),
                    blurRadius: 12,
                    offset: const Offset(0, 6),
                  ),
              ],
            ),
            child: child,
          ),
        ),
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
          // The frame that runs around a banknote.
          foregroundDecoration: BoxDecoration(
            borderRadius: Corner.small,
            border: Border.all(
              color: ink.withValues(alpha: 0.22),
              width: 4,
              strokeAlign: BorderSide.strokeAlignInside,
            ),
          ),
          child: Center(
            heightFactor: 1,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(words, style: numberStyle(20, color: ink)),
            ),
          ),
        ),
      ),
    );
  }
}

class _Upi extends StatelessWidget {
  const _Upi(this.uri, {required this.due});

  final Uri uri;
  final Money due;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SizedBox(
      width: double.infinity,
      child: Column(
        children: [
          UpiQr(uri, size: box.maxWidth.clamp(200, 248)),
          const SizedBox(height: Gap.m),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('$due', style: numberStyle(44, color: context.pal.ink)),
          ),
          const SizedBox(height: 2),
          Text(
            'Any UPI app can scan it. Wait for the success message on their phone.',
            textAlign: TextAlign.center,
            style: context.text.bodyLarge!.copyWith(color: context.pal.muted),
          ),
        ],
      ),
    ),
  );
}

class _Card extends StatelessWidget {
  const _Card(this.due);

  final Money due;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Amount('Type into the card machine', due),
        const SizedBox(height: Gap.s),
        Text(
          'Wait until the machine says the payment went through, and offer the slip.',
          style: context.text.bodyLarge!.copyWith(color: context.pal.muted),
        ),
      ],
    ),
  );
}
