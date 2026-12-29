import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/order_parts.dart';
import '../../staff/cautions.dart';
import '../../staff/large_text.dart';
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
            title: 'No response yet',
            text: 'Try again. The sale is only counted once.',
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
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Above whatever goes with the way to pay, so that it stays where it is.
              PayAmount('To collect', due),
              Stretch(
                child: Swap(
                  alignment: Alignment.topCenter,
                  child: switch (paying.method) {
                    PayMethod.upi => _Upi(due, ref.watch(shopProvider)),
                    PayMethod.card => const _Card(),
                    _ => _Cash(paying, due),
                  },
                ),
              ),
            ],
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
    final till = ref.read(tillProvider.notifier), given = paying.given;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: Gap.xl),
        MergeSemantics(
          child: Row(
            children: [
              Expanded(child: Text('Cash received', style: context.text.titleMedium)),
              const SizedBox(width: Gap.m),
              RollingMoney(
                value: given,
                style: numberStyle(20, color: given.isZero ? context.pal.muted : context.pal.ink),
              ),
            ],
          ),
        ),
        const SizedBox(height: Gap.m),
        _Drawer(
          children: [
            for (final (value, color) in _Note.all)
              _Note(value, color, onTap: () => till.give(Money.of(value))),
            _Key('Exact', isOn: given == due, onTap: () => till.giveExactly(due)),
            _Key('Clear', onTap: given.isZero ? null : () => till.giveExactly(Money.zero)),
          ],
        ),
        Unfold(
          child: given.isZero
              ? null
              : Padding(
                  key: const ValueKey('back'),
                  padding: const EdgeInsets.only(top: Gap.xl),
                  child: _Change(given - due),
                ),
        ),
      ],
    );
  }
}

/// Notes the way they lie in a till, four in a row.
class _Drawer extends StatelessWidget {
  const _Drawer({required this.children});

  final List<Widget> children;

  static const _gap = 10.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final row = isLargeText(context) ? 2 : 4;
      final width = (box.maxWidth - (row - 1) * _gap) / row;
      return Wrap(
        spacing: _gap,
        runSpacing: _gap,
        children: [for (final child in children) SizedBox(width: width, height: 62, child: child)],
      );
    },
  );
}

/// A banknote that is put on the counter with every tap, in the colour that everybody knows it by.
class _Note extends StatelessWidget {
  const _Note(this.value, this.color, {required this.onTap});

  final int value;
  final Color color;
  final VoidCallback onTap;

  static const all = [
    (500, Color(0xFF8A938C)),
    (200, Color(0xFFF2A53B)),
    (100, Color(0xFF9C8BD0)),
    (50, Color(0xFF3FA7C9)),
    (20, Color(0xFFABBB3C)),
    (10, Color(0xFFB07A52)),
  ];

  @override
  Widget build(BuildContext context) {
    final dark = context.pal.isDark;
    final paper = Color.lerp(color, dark ? Colors.black : Colors.white, dark ? 0.52 : 0.62)!;
    final ink = Color.lerp(color, dark ? Colors.white : Colors.black, dark ? 0.72 : 0.68)!;
    return Pressable(
      onTap: onTap,
      label: '${Money.of(value)} more',
      depth: 0.9,
      shape: const RoundedRectangleBorder(borderRadius: Corner.small),
      child: CustomPaint(
        painter: _NotePainter(paper, color),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '${Money.of(value)}',
                // Large enough, and all of them the same.
                textScaler: isLargeText(context) ? null : TextScaler.noScaling,
                style: numberStyle(20, color: ink),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The paper of a note, with the frame that runs around it and a round mark in two of its corners.
class _NotePainter extends CustomPainter {
  const _NotePainter(this.paper, this.print);

  final Color paper, print;

  @override
  void paint(Canvas canvas, Size size) {
    final note = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(Corner.s));
    canvas
      ..save()
      ..clipRRect(note)
      ..drawRRect(note, Paint()..color = paper);
    final mark = Paint()..color = print.withValues(alpha: 0.28);
    canvas
      ..drawCircle(Offset(size.width - 6, 6), 17, mark)
      ..drawCircle(Offset(6, size.height - 6), 17, mark)
      ..drawRRect(
        note.deflate(5),
        Paint()
          ..color = print.withValues(alpha: 0.75)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_NotePainter old) => paper != old.paper || print != old.print;
}

/// A key of the till beside the notes.
class _Key extends StatelessWidget {
  const _Key(this.words, {required this.onTap, this.isOn});

  final String words;
  final VoidCallback? onTap;

  /// Null for a key that does something and is never on.
  final bool? isOn;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final (back, ink) = isOn ?? false
        ? (pal.primary, pal.onPrimary)
        : isOn == null
        ? (pal.sunken, onTap == null ? pal.muted.withValues(alpha: 0.6) : pal.ink)
        : (pal.soft, pal.onSoft);
    return Pressable(
      onTap: onTap,
      selected: isOn,
      depth: 0.9,
      shape: const RoundedRectangleBorder(borderRadius: Corner.small),
      child: AnimatedContainer(
        duration: Motion.quick,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(color: back, borderRadius: Corner.small),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(words, style: context.text.labelLarge!.copyWith(color: ink)),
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
    final pal = context.pal, isShort = change.isNegative;
    final (words, color) = isShort
        ? ('Short by', pal.bad)
        : change.isZero
        ? ('No change', pal.good)
        : ('Change', pal.good);
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(words, style: context.text.titleMedium!.copyWith(color: color)),
          Landing(
            'change',
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: RollingMoney(
                value: isShort ? -change : change,
                style: numberStyle(56, color: color),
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
    builder: (context, box) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isUpiId(shop.upiId)) ...[
          const SizedBox(height: Gap.s),
          Center(
            child: UpiQr(
              upiUri(upiId: shop.upiId, name: shop.name, amount: due, note: 'Counter sale'),
              size: box.maxWidth.clamp(200, 256),
            ),
          ),
          const SizedBox(height: Gap.m),
          const _How('Scan with any UPI app'),
        ] else ...[
          const SizedBox(height: Gap.l),
          const _How('Add your UPI ID in the shop settings to show a QR code here'),
        ],
      ],
    ),
  );
}

class _Card extends StatelessWidget {
  const _Card();

  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SizedBox(height: Gap.s),
      Center(child: _CardMachine()),
      SizedBox(height: Gap.m),
      _How('Enter the amount on the card machine'),
    ],
  );
}

/// What to do, in one line under the picture.
class _How extends StatelessWidget {
  const _How(this.words);

  final String words;

  @override
  Widget build(BuildContext context) => Text(
    words,
    textAlign: TextAlign.center,
    style: context.text.bodyLarge!.copyWith(color: context.pal.muted),
  );
}

/// A card is held against its machine, again and again.
class _CardMachine extends StatelessWidget {
  const _CardMachine();

  static final _body = Solid.round(24, 12, 62, 90, 9);
  static final _card = Solid.round(50, 38, 88, 62, 4, depth: 2.4);

  @override
  Widget build(BuildContext context) {
    final inks = context.pal.inks;
    return ExcludeSemantics(
      child: Ambient(
        rest: 1.2,
        builder: (context, seconds, _) =>
            CustomPaint(size: const Size.square(188), painter: ScenePainter(_paint, inks, seconds)),
      ),
    );
  }

  static void _paint(Canvas canvas, Inks ink, double seconds) {
    final t = seconds % 2.6;
    // It comes, rests for a moment, and goes.
    final near = part(t, 0.2, 0.8, Motion.travel) - part(t, 1.7, 2.3, Motion.travel);
    final heard = part(t, 0.8, 1.05) - part(t, 1.7, 1.9);
    canvas
      ..dot(50, 51, 47, ink.soft)
      ..solid(_body, ink.a)
      ..gloss(31, 17.5, 50, 17.5, 2)
      ..drawRRect(
        RRect.fromLTRBR(29, 23, 57, 43, const Radius.circular(4)),
        Paint()..color = ink.paper,
      )
      ..pill(33, 28, 45, 31, ink.mid)
      ..pill(33, 34.5, 53, 38.5, Color.lerp(ink.mid, ink.a, heard)!);
    for (var i = 0; i < 9; i++) {
      final x = 33.0 + i % 3 * 10, y = 52.0 + i ~/ 3 * 9.5;
      canvas.pill(x - 3.4, y - 2.4, x + 3.4, y + 2.4, ink.paper.withValues(alpha: 0.75));
    }
    canvas
      ..pill(29.6, 79.5, 56.4, 84.5, ink.b)
      ..pivot(70, 50, angle: -0.16, dx: 14 * (1 - near), dy: 4 * (1 - near))
      ..solid(_card, ink.b)
      ..pill(55, 44, 62, 49.5, ink.paper)
      ..pill(55, 54, 74, 56.6, ink.deep.withValues(alpha: 0.7))
      ..restore();
  }
}
