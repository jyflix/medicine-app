import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show Money;

import '../../../core/kit.dart';
import '../../staff/large_text.dart';

/// Something on Today that is one tap away: its picture, how much of it there is, and its name.
class WorkTile extends StatelessWidget {
  const WorkTile({
    super.key,
    required this.art,
    required this.label,
    this.count = 0,
    this.amount,
    required this.onTap,
  });

  /// Decoration, [artSize] wide and high.
  final Widget art;
  final String label;
  final int count;

  /// Stands in the place of the [count].
  final Money? amount;
  final VoidCallback onTap;

  static const artSize = 48.0;
  static const _side = 16.0, _gap = 10.0;

  static TextStyle _nameStyle(BuildContext context) =>
      context.text.titleMedium!.copyWith(fontSize: 15);

  /// All names are equally large, so that none of them looks more important than the others: as
  /// large as the longest one can be in half of a page, or in all of it where [TileRow] puts
  /// one tile below the other.
  static TextScaler _scalerOf(BuildContext context) {
    final page = MediaQuery.sizeOf(context).width, width = page - 2 * pageInset(page);
    return wholeWords(
      context,
      'Waiting\u00a0for\u00a0rider',
      style: _nameStyle(context),
      room: (isLargeText(context) ? width : (width - Gap.m) / 2) - 2 * _side,
    );
  }

  /// The same for all of them, so that they stand in line.
  static double heightOf(BuildContext context) {
    final style = _nameStyle(context);
    return _side * 2 + artSize + _gap + _scalerOf(context).scale(style.fontSize!) * style.height!;
  }

  @override
  Widget build(BuildContext context) {
    final style = numberStyle(26, color: context.pal.ink);
    final amount = this.amount;
    return SizedBox(
      height: heightOf(context),
      child: Panel(
        padding: const EdgeInsets.all(_side),
        onTap: onTap,
        label: '$label, ${amount ?? count}',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: artSize,
              child: Row(
                children: [
                  // Several of them at once would never let the eye rest.
                  TickerMode(enabled: false, child: art),
                  const SizedBox(width: Gap.s),
                  Expanded(
                    child: _Fitting(
                      alignment: Alignment.centerRight,
                      child: amount == null
                          ? RollingNumber(value: count, style: style)
                          : RollingMoney(value: amount, style: style),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: _gap),
            Expanded(
              child: _Fitting(
                alignment: Alignment.centerLeft,
                child: Text(label, style: _nameStyle(context), textScaler: _scalerOf(context)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One line that gets a little smaller before it would be cut.
class _Fitting extends StatelessWidget {
  const _Fitting({required this.alignment, required this.child});

  final Alignment alignment;
  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: alignment,
    child: FittedBox(fit: BoxFit.scaleDown, alignment: alignment, child: child),
  );
}
