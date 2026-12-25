import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';

/// The tag on a bag, as large as it takes to find the right one among several with gloves on.
class BagTag extends StatelessWidget {
  const BagTag(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, beside = context.roomy;
    final quiet = context.text.titleMedium!.copyWith(color: pal.onAccent);
    final items = Text(count(order.units, 'item'), style: quiet);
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
                    if (beside) Text('Hand over this bag', style: quiet),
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
