// Cards, headings and small labels, which most screens are built from, and the words for the
// status of an order and for the money that went back.

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../theme/app_theme.dart';
import 'pressable.dart';
import 'row_parts.dart' show RowsAlike;
import 'toast.dart' show Tone;

export 'panel_row.dart' show FoldArrow, IconWell, PanelRow;
export 'row_parts.dart' show RowsAlike;
export 'toast.dart' show Tone;

/// A white card on the page. The building block of most screens.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.color,
    this.onTap,
    this.label,
    this.nested = false,
    this.radius = Corner.l,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  /// Null uses the colour of cards, [Pal.surface].
  final Color? color;
  final VoidCallback? onTap;

  /// Read aloud instead of the contents, when tappable.
  final String? label;

  /// Whether there are buttons inside a tappable one. See [Pressable.nested].
  final bool nested;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final body = DecoratedBox(
      decoration: BoxDecoration(
        color: color ?? context.pal.surface,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Padding(
        padding: padding,
        child: SizedBox(width: double.infinity, child: child),
      ),
    );
    if (onTap == null) return body;
    return Pressable(
      onTap: onTap,
      label: label,
      nested: nested,
      depth: 0.98,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
      child: body,
    );
  }
}

/// Rows that belong together, with hairlines between them.
class PanelGroup extends StatelessWidget {
  const PanelGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Panel(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: RowsAlike(
      child: Column(
        children: [
          for (final (i, child) in children.indexed) ...[
            if (i > 0) const Divider(indent: 18, endIndent: 18),
            child,
          ],
        ],
      ),
    ),
  );
}

/// The heading above a group of content, with something to do on the right.
///
/// "See all" is a link to more of the same. An [action] that makes something new, such as "New
/// plan", gets an [icon] and is a small button.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.action, this.icon, this.onAction});

  final String title;
  final String? action;
  final IconData? icon;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Gap.s),
    child: Row(
      spacing: Gap.m,
      children: [
        Expanded(
          child: Semantics(header: true, child: Text(title, style: context.text.titleLarge)),
        ),
        if (action != null)
          Pressable(
            shape: const StadiumBorder(),
            onTap: onAction,
            child: icon == null ? _link(context) : _button(context),
          ),
      ],
    ),
  );

  Widget _link(BuildContext context) => ConstrainedBox(
    // As easy to hit as anything else, also with small letters.
    constraints: const BoxConstraints(minHeight: 48),
    child: Padding(
      padding: const EdgeInsets.only(left: 6),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          action!,
          style: context.text.labelLarge!.copyWith(color: context.pal.primaryText),
        ),
      ),
    ),
  );

  Widget _button(BuildContext context) {
    final pal = context.pal;
    return Padding(
      // Looks 36 high and is as easy to hit as the link.
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: DecoratedBox(
        decoration: ShapeDecoration(shape: const StadiumBorder(), color: pal.primary),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 14, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              Icon(icon, size: 20, color: pal.onPrimary),
              Text(action!, style: context.text.titleSmall!.copyWith(color: pal.onPrimary)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small status label.
class Tag extends StatelessWidget {
  const Tag(this.label, {super.key, this.tone, this.icon, this.color, this.ink});

  final String label;

  /// Null uses the role's own soft colour.
  final Tone? tone;
  final IconData? icon;

  /// Replaces the background that comes with [tone].
  final Color? color;

  /// Replaces the colour of the icon and the words that comes with [tone].
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final (back, front) = switch (tone) {
      null => (pal.soft, pal.onSoft),
      Tone.plain => (pal.sunken, pal.muted),
      Tone.good => (pal.goodSoft, pal.good),
      Tone.warn => (pal.warnSoft, pal.warn),
      Tone.bad => (pal.badSoft, pal.bad),
    };
    return DecoratedBox(
      decoration: ShapeDecoration(shape: const StadiumBorder(), color: color ?? back),
      child: Padding(
        padding: EdgeInsets.fromLTRB(icon == null ? 10 : 7, 5, 10, 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 14, color: ink ?? front),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: context.roomy ? 1 : 2,
                overflow: TextOverflow.ellipsis,
                style: context.text.labelSmall!.copyWith(color: ink ?? front),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// How an order's status looks and reads everywhere in the app.
extension OrderStatusLook on OrderStatus {
  /// The words for [order] when it has this status. A sale at the counter has words of its own,
  /// because nothing is delivered. The people who work here, [staff], read "At the door" where the
  /// customer reads "At your door". [brief] is for a label with little room.
  String labelFor(Order order, {bool staff = false, bool brief = false}) => switch (this) {
    OrderStatus.arrived when staff => 'At the door',
    OrderStatus.delivered when order.isCounter =>
      staff
          ? 'Sold at the counter'
          : brief
          ? 'At the counter'
          : 'Bought at the counter',
    OrderStatus.cancelled when order.isCounter => 'Sale undone',
    _ => label,
  };

  /// Null for the steps in between, which take the soft colour of the role.
  Tone? get tone => switch (this) {
    OrderStatus.placed => Tone.warn,
    OrderStatus.delivered => Tone.good,
    OrderStatus.cancelled || OrderStatus.returned => Tone.bad,
    _ => null,
  };

  IconData get icon => switch (this) {
    OrderStatus.placed => Icons.receipt_long_rounded,
    OrderStatus.accepted => Icons.thumb_up_alt_rounded,
    OrderStatus.packed => Icons.shopping_bag_rounded,
    OrderStatus.pickedUp => Icons.two_wheeler_rounded,
    OrderStatus.arrived => Icons.doorbell_rounded,
    OrderStatus.delivered => Icons.check_circle_rounded,
    OrderStatus.cancelled => Icons.cancel_rounded,
    OrderStatus.returned => Icons.keyboard_return_rounded,
  };
}

/// What went back for an order, for pages and papers that have one line for it.
extension MoneyBack on Order {
  /// How it went back. Null when that was in more than one way.
  RefundWay? get wentBackBy {
    final ways = {
      for (final r in refunds)
        if (r.amount.isPositive) r.how,
    };
    return ways.length == 1 ? ways.single : null;
  }

  /// "₹40 went back in cash". Empty when nothing did.
  String get moneyBack => !refunded.isPositive
      ? ''
      : switch (wentBackBy) {
          RefundWay.wallet => '$refunded is back in the wallet',
          final how? => '$refunded went back ${how.phrase}',
          null => '$refunded went back',
        };
}

/// The status of an order as a small label.
class StatusTag extends StatelessWidget {
  const StatusTag(this.order, {super.key, this.staff = false});

  final Order order;

  /// Whether it is read by the people who work here, and not by the customer.
  final bool staff;

  @override
  Widget build(BuildContext context) {
    final status = order.status;
    return Tag(
      status.labelFor(order, staff: staff, brief: true),
      tone: status.tone,
      icon: status.icon,
    );
  }
}
