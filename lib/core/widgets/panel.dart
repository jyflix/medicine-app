import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../theme/app_theme.dart';
import 'motion.dart';
import 'pressable.dart';
import 'toast.dart' show Tone;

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
    child: Column(
      children: [
        for (final (i, child) in children.indexed) ...[
          if (i > 0) const Divider(indent: 18, endIndent: 18),
          child,
        ],
      ],
    ),
  );
}

/// One line in a [PanelGroup]: an icon, words and something on the right.
class PanelRow extends StatelessWidget {
  const PanelRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.leading,
    this.trailing,
    this.value,
    this.onTap,
    this.open,
    this.tone = Tone.plain,
    this.enabled = true,
  });

  final String title;
  final String? subtitle;

  /// Left out when text is very large, so that long words have room.
  final IconData? icon;

  /// Replaces [icon] with any small widget, such as an avatar.
  final Widget? leading;

  /// Replaces the arrow shown when the row is tappable.
  final Widget? trailing;

  /// Short text on the right, such as an amount. Below the title when text is very large.
  final String? value;
  final VoidCallback? onTap;

  /// For a row that opens something right below itself: whether that is open now. The arrow turns
  /// over, and screen readers say it too.
  final bool? open;

  /// [Tone.bad] for rows such as "Sign out".
  final Tone tone;

  /// Whether it can be used now. A row that cannot is quieter, but still easy to read.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final (ink, well, iconInk) = tone == Tone.bad
        ? (pal.bad, pal.badSoft, pal.bad)
        : enabled
        ? (pal.ink, pal.soft, pal.onSoft)
        : (pal.muted, pal.line, pal.muted);
    final roomy = context.roomy;
    final figure = value == null
        ? null
        : Text(
            value!,
            style: numberStyle(15, weight: FontWeight.w600, color: pal.ink),
          );
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            if (leading ??
                    (icon == null || !roomy ? null : IconWell(icon!, color: well, ink: iconInk))
                case final lead?) ...[
              lead,
              const SizedBox(width: 14),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(title, style: context.text.titleMedium!.copyWith(color: ink)),
                  if (!roomy) ?figure,
                  if (subtitle != null) ...[
                    const SizedBox(height: 1),
                    Text(subtitle!, style: context.text.bodySmall),
                  ],
                ],
              ),
            ),
            if (roomy && figure != null) ...[const SizedBox(width: 12), figure],
            if (trailing ?? (open == null ? null : FoldArrow(open: open!)) case final end?) ...[
              const SizedBox(width: 12),
              end,
            ] else if (onTap != null && tone != Tone.bad) ...[
              const SizedBox(width: 6),
              Icon(Icons.chevron_right_rounded, color: pal.muted, size: 22),
            ],
          ],
        ),
      ),
    );
    if (onTap == null || !enabled) return row;
    final button = Pressable(onTap: onTap, depth: 0.985, child: row);
    if (open == null) return button;
    return MergeSemantics(
      child: Semantics(expanded: open, child: button),
    );
  }
}

/// Points down at what a tap opens, and up again once it is open.
class FoldArrow extends StatelessWidget {
  const FoldArrow({super.key, required this.open, this.size = 24});

  final bool open;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Springy(
      target: open ? 0.5 : 0,
      builder: (context, turn, arrow) =>
          RotationTransition(turns: AlwaysStoppedAnimation(turn), child: arrow),
      child: Icon(Icons.expand_more_rounded, size: size, color: context.pal.muted),
    ),
  );
}

/// An icon sitting in a soft circle.
class IconWell extends StatelessWidget {
  const IconWell(this.icon, {super.key, this.color, this.ink, this.size = 42});

  final IconData icon;
  final Color? color;
  final Color? ink;
  final double size;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(shape: BoxShape.circle, color: color ?? context.pal.soft),
    child: SizedBox.square(
      dimension: size,
      child: Icon(icon, size: size * 0.52, color: ink ?? context.pal.onSoft),
    ),
  );
}

/// The heading above a group of content, with an optional link on the right, or below it when
/// text is very large.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.action, this.onAction});

  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final words = Semantics(header: true, child: Text(title, style: context.text.titleLarge));
    final link = action == null
        ? null
        : Pressable(
            shape: const StadiumBorder(),
            onTap: onAction,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: context.roomy ? 6 : 0, vertical: 15),
              child: Text(
                action!,
                style: context.text.labelLarge!.copyWith(color: context.pal.primaryText),
              ),
            ),
          );
    return Padding(
      padding: const EdgeInsets.only(top: Gap.s),
      child: context.roomy
          ? Row(
              children: [
                Expanded(child: words),
                ?link,
              ],
            )
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [words, ?link]),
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
  final Color? color;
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
  /// What [order] is called when it has this status. It is not "your" door to [staff], and a
  /// sale at the counter is not delivered.
  String labelFor(Order order, {bool staff = false}) => switch (this) {
    OrderStatus.arrived when staff => 'At the door',
    OrderStatus.delivered when order.isCounter =>
      staff ? 'Sold at the counter' : 'Bought at the counter',
    OrderStatus.cancelled when order.isCounter => 'Sale undone',
    _ => label,
  };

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

class StatusTag extends StatelessWidget {
  const StatusTag(this.order, {super.key, this.staff = false});

  final Order order;

  /// Whether it is read by the people who work here, and not by the customer.
  final bool staff;

  @override
  Widget build(BuildContext context) {
    final status = order.status;
    return Tag(
      status.labelFor(order, staff: staff),
      tone: status.tone,
      icon: status.icon,
    );
  }
}
