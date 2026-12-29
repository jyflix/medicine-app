import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import 'job_facts.dart';

/// The tag on a bag, as large as it takes to find the right one among several with gloves on.
class BagTag extends StatelessWidget {
  const BagTag(this.order, {super.key, required this.words});

  final Order order;

  /// What to do with this bag, or what the number on it is.
  final String words;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, beside = context.roomy;
    final quiet = context.text.titleSmall!.copyWith(color: pal.onAccent);
    final items = Text(order.load, style: quiet);
    return MergeSemantics(
      child: DecoratedBox(
        decoration: ShapeDecoration(color: pal.accent, shape: const _TagShape()),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(_TagShape.point + 30, 12, 20, 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (beside) Text(words, style: quiet),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(order.number, style: numberStyle(30, color: pal.onAccent)),
                    ),
                    if (!beside) items,
                  ],
                ),
              ),
              if (beside) ...[const SizedBox(width: Gap.m), items],
            ],
          ),
        ),
      ),
    );
  }
}

/// A paper tag: its left end runs to a point, with the hole for the string in it.
class _TagShape extends ShapeBorder {
  const _TagShape();

  /// How far the slanted end reaches in.
  static const point = 20.0;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    const r = Corner.m;
    final Rect(:left, :top, :right, :bottom, center: Offset(dy: middle)) = rect;
    // A tag that is taller than usual keeps the same slant, with a straight piece between.
    final slant = (rect.height / 2 - r).clamp(0.0, 26.0);
    return Path()
      ..fillType = PathFillType.evenOdd
      ..moveTo(left + point + r, top)
      ..lineTo(right - r, top)
      ..arcToPoint(Offset(right, top + r), radius: const Radius.circular(r))
      ..lineTo(right, bottom - r)
      ..arcToPoint(Offset(right - r, bottom), radius: const Radius.circular(r))
      ..lineTo(left + point + r, bottom)
      ..quadraticBezierTo(left + point, bottom, left + point - 7, bottom - 11)
      ..lineTo(left + 5, middle + slant - 9)
      ..quadraticBezierTo(left, middle + slant - 18, left, middle)
      ..quadraticBezierTo(left, middle - slant + 18, left + 5, middle - slant + 9)
      ..lineTo(left + point - 7, top + 11)
      ..quadraticBezierTo(left + point, top, left + point + r, top)
      ..close()
      ..addOval(Rect.fromCircle(center: Offset(left + point + 6, middle), radius: 7));
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => getOuterPath(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) => this;
}
