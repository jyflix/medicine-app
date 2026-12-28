import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/order_parts.dart';
import '../../staff/cautions.dart';
import '../till.dart';
import 'landing.dart';

/// The customer pays: cash with the change worked out, a code to scan, or the amount to type
/// into the card machine.
class TillPay extends ConsumerWidget {
  const TillPay({super.key, required this.paying, required this.due});

  final Paying paying;
  final Money due;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final till = ref.read(tillProvider.notifier);
    return AppPage(
      title: 'Payment',
      onBack: till.backToBill,
      children: [
        if (paying.sent != null)
          const NoticePanel(
            icon: Icons.wifi_off_rounded,
            title: 'No answer yet',
            text: 'The sale may have gone through. Try again: it is never counted twice.',
          ),
        CapsuleTabs(
          options: [
            for (final m in const [PayMethod.cash, PayMethod.upi, PayMethod.card])
              Choice(m, m.label, icon: m.icon),
          ],
          value: paying.method,
          onChanged: till.payWith,
        ),
        Panel(
          child: Stretch(
            child: Swap(
              alignment: Alignment.topCenter,
              child: switch (paying.method) {
                PayMethod.upi => _Upi(due, ref.watch(shopProvider)),
                PayMethod.card => _Card(due),
                _ => _Cash(paying, due),
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// The amount, as large as it gets. It comes from the page before this one.
class PayAmount extends StatelessWidget {
  const PayAmount(this.words, this.amount, {super.key, this.color, this.place = 'due'});

  final String words;
  final Money amount;
  final Color? color;

  /// Which [Landing] it is.
  final String place;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(words, style: context.text.titleMedium!.copyWith(color: color ?? context.pal.muted)),
        Landing(
          place,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('$amount', style: numberStyle(56, color: color ?? context.pal.ink)),
          ),
        ),
      ],
    ),
  );
}

class _Cash extends ConsumerWidget {
  const _Cash(this.paying, this.due);

  final Paying paying;
  final Money due;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final till = ref.read(tillProvider.notifier);
    final given = paying.given;
    return SizedBox(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PayAmount('Take in cash', due),
          const SizedBox(height: Gap.l),
          Text(
            given.isZero ? 'What do they give you?' : 'They give you $given',
            style: context.text.titleMedium,
          ),
          const SizedBox(height: Gap.m),
          _Notes(
            children: [
              _Note('Exact', chosen: given == due, onTap: () => till.giveExactly(due)),
              for (final note in const [100, 200, 500, 10, 20, 50])
                _Note(
                  '${Money.of(note)}',
                  label: '${Money.of(note)} more',
                  onTap: () => till.give(Money.of(note)),
                ),
              _Note(
                'Clear',
                quiet: true,
                onTap: given.isZero ? null : () => till.giveExactly(Money.zero),
              ),
            ],
          ),
          Unfold(
            child: given.isZero
                ? null
                : Padding(
                    key: const ValueKey('back'),
                    padding: const EdgeInsets.only(top: Gap.l),
                    child: _Change(given - due),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Notes the way they lie in a till: four in a row, or as many as large letters leave room for.
class _Notes extends StatelessWidget {
  const _Notes({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final least = MediaQuery.textScalerOf(context).scale(52) + 8;
      final row = box.maxWidth >= least * 4 + Gap.s * 3 ? 4 : 2;
      final width = (box.maxWidth - (row - 1) * Gap.s) / row;
      return Wrap(
        spacing: Gap.s,
        runSpacing: Gap.s,
        children: [for (final child in children) SizedBox(width: width, child: child)],
      );
    },
  );
}

/// A banknote that is put on the counter with every tap.
class _Note extends StatelessWidget {
  const _Note(this.words, {required this.onTap, this.label, this.chosen, this.quiet = false});

  final String words;
  final String? label;
  final VoidCallback? onTap;

  /// Null for a note that only adds up and is never chosen.
  final bool? chosen;

  /// Whether it is no banknote, but the button that takes all of them back.
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final on = chosen ?? false;
    final ink = on
        ? pal.onPrimary
        : quiet
        ? pal.muted
        : pal.onSoft;
    return Pressable(
      onTap: onTap,
      label: label,
      selected: chosen,
      depth: 0.9,
      shape: const RoundedRectangleBorder(borderRadius: Corner.small),
      child: AnimatedContainer(
        duration: Motion.quick,
        constraints: const BoxConstraints(minHeight: 60),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
        decoration: BoxDecoration(
          color: on
              ? pal.primary
              : quiet
              ? pal.sunken
              : pal.soft,
          borderRadius: Corner.small,
        ),
        // The frame that runs around a banknote.
        foregroundDecoration: quiet
            ? null
            : BoxDecoration(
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
            child: Text(
              words,
              style: quiet
                  ? context.text.titleSmall!.copyWith(color: ink)
                  : numberStyle(19, color: ink),
            ),
          ),
        ),
      ),
    );
  }
}

/// What to give back, or what is missing.
class _Change extends StatelessWidget {
  const _Change(this.change);

  final Money change;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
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
          Landing(
            'change',
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: change.isZero
                  ? Text('Nothing', style: numberStyle(48, color: pal.good))
                  : RollingMoney(
                      value: short ? -change : change,
                      style: numberStyle(48, color: short ? pal.bad : pal.good),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Upi extends StatelessWidget {
  const _Upi(this.due, this.shop);

  final Money due;
  final ShopSettings shop;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SizedBox(
      width: double.infinity,
      child: isUpiId(shop.upiId)
          ? Column(
              children: [
                UpiQr(
                  upiUri(upiId: shop.upiId, name: shop.name, amount: due, note: 'Counter sale'),
                  size: box.maxWidth.clamp(200, 256),
                ),
                const SizedBox(height: Gap.m),
                Landing(
                  'due',
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('$due', style: numberStyle(44, color: context.pal.ink)),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Any UPI app can scan it. Wait for the success message on their phone.',
                  textAlign: TextAlign.center,
                  style: context.text.bodyLarge!.copyWith(color: context.pal.muted),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PayAmount('Pay by UPI', due),
                const SizedBox(height: Gap.s),
                Text(
                  'Let them scan the code on your counter and wait for the success message. '
                  'Once your UPI ID is in the shop settings, a code with the exact amount shows '
                  'here.',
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
        PayAmount('Type into the card machine', due),
        const SizedBox(height: Gap.s),
        Text(
          'Wait until the machine says the payment went through, and offer the slip.',
          style: context.text.bodyLarge!.copyWith(color: context.pal.muted),
        ),
      ],
    ),
  );
}
