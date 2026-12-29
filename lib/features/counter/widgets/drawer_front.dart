import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import 'cash_art.dart';

/// What the page about the cash drawer is doing.
enum DrawerStep { open, counting, closed }

/// What stands on the front of the drawer: what should be in it, what was counted so far, and at
/// last whether that matches.
class DrawerFront extends StatelessWidget {
  const DrawerFront(
    this.close, {
    super.key,
    required this.step,
    required this.isCounted,
    this.countedAt,
  });

  final DayClose close;
  final DrawerStep step;

  /// Whether something has been counted already.
  final bool isCounted;

  /// The time of the last count, when that was today.
  final String? countedAt;

  @override
  Widget build(BuildContext context) => Stretch(
    child: Swap(
      waits: true,
      child: KeyedSubtree(
        key: ValueKey(step),
        child: switch (step) {
          DrawerStep.open => _open(context),
          DrawerStep.counting => _counting(context),
          DrawerStep.closed => _Result(close),
        },
      ),
    ),
  );

  Widget _open(BuildContext context) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Sum('Expected cash', close.expected, size: 46),
            if (countedAt case final at?) ...[
              const SizedBox(height: 10),
              FittedBox(fit: BoxFit.scaleDown, child: _Pill('Counted $at')),
            ],
          ],
        ),
      ),
      const SizedBox(width: Gap.m),
      const ExcludeSemantics(
        child: CustomPaint(size: Size(92, 72), painter: NoteArt(500, layers: 5)),
      ),
    ],
  );

  Widget _counting(BuildContext context) => Row(
    children: [
      Expanded(child: _Sum('Counted', close.counted, size: 32)),
      const SizedBox(width: Gap.m),
      Expanded(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Swap(
            alignment: Alignment.centerRight,
            child: isCounted
                ? _Pill(close.verdict, key: const ValueKey(1), isGood: close.difference.isZero)
                : _Pill('Expected ${close.expected}', key: const ValueKey(0)),
          ),
        ),
      ),
    ],
  );
}

class _Sum extends StatelessWidget {
  const _Sum(this.label, this.sum, {required this.size});

  final String label;
  final Money sum;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ink = context.pal.onPrimary;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          Text(label, style: context.text.titleSmall!.copyWith(color: ink)),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: RollingMoney(
              value: sum,
              style: numberStyle(size, color: ink),
            ),
          ),
        ],
      ),
    );
  }
}

/// A few words on the front, in the second colour of the shop when all [isGood].
class _Pill extends StatelessWidget {
  const _Pill(this.words, {super.key, this.isGood = false});

  final String words;
  final bool isGood;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, ink = isGood ? pal.onAccent : pal.onPrimary;
    return Container(
      padding: EdgeInsets.fromLTRB(isGood ? 10 : 14, 7, 14, 7),
      decoration: ShapeDecoration(
        color: isGood ? pal.accent : pal.onPrimary.withValues(alpha: 0.16),
        shape: const StadiumBorder(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          if (isGood) Icon(Icons.check_rounded, size: 20, color: ink),
          Text(words, style: context.text.titleSmall!.copyWith(color: ink)),
        ],
      ),
    );
  }
}

/// How the count came out, as large as it gets.
class _Result extends StatelessWidget {
  const _Result(this.close);

  final DayClose close;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, off = close.difference;
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Gap.m),
        child: Column(
          children: [
            Springy(
              from: 0,
              target: 1,
              spring: Motion.bouncy,
              builder: (context, size, child) => Transform.scale(scale: size, child: child),
              child: IconWell(
                off.isZero
                    ? Icons.check_rounded
                    : off.isNegative
                    ? Icons.arrow_downward_rounded
                    : Icons.arrow_upward_rounded,
                size: 72,
                color: off.isZero ? pal.accent : pal.onPrimary.withValues(alpha: 0.16),
                ink: off.isZero ? pal.onAccent : pal.onPrimary,
              ),
            ),
            const SizedBox(height: Gap.m),
            Text(
              close.verdict,
              textAlign: TextAlign.center,
              style: context.text.displayMedium!.copyWith(color: pal.onPrimary),
            ),
          ],
        ),
      ),
    );
  }
}
