import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';

/// A group of settings that says in one line what is set, and opens to change it.
class SettingsCard extends StatelessWidget {
  const SettingsCard({
    super.key,
    required this.icon,
    required this.title,
    required this.summary,
    required this.changed,
    required this.open,
    required this.onTap,
    this.side = 18,
    required this.child,
  });

  final IconData icon;
  final String title, summary;

  /// Whether something in it is not saved yet.
  final bool changed;
  final bool open;
  final VoidCallback onTap;

  /// The space left and right of [child].
  final double side;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Panel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            expanded: open,
            child: Pressable(
              onTap: onTap,
              depth: 0.985,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 16, 16),
                child: Row(
                  children: [
                    if (MediaQuery.textScalerOf(context).scale(16) < 25) ...[
                      IconWell(icon),
                      const SizedBox(width: 14),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(title, style: context.text.titleMedium),
                          ),
                          const SizedBox(height: 1),
                          Swap(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              summary,
                              key: ValueKey(summary),
                              style: context.text.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Springy(
                      target: changed ? 1 : 0,
                      spring: Motion.bouncy,
                      builder: (context, t, _) => Semantics(
                        label: changed ? 'Not saved yet' : null,
                        child: Transform.scale(
                          scale: t.clamp(0, 1.3),
                          child: CapsuleMark(size: 18, a: pal.primary, b: pal.accent),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    ExcludeSemantics(
                      child: Springy(
                        target: open ? 0.5 : 0,
                        builder: (context, t, child) =>
                            RotationTransition(turns: AlwaysStoppedAnimation(t), child: child),
                        child: Icon(Icons.expand_more_rounded, color: pal.muted),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Unfold(
            child: open
                ? Padding(
                    key: const ValueKey('open'),
                    padding: EdgeInsets.fromLTRB(side, 2, side, 20),
                    child: child,
                  )
                : null,
          ),
        ],
      ),
    );
  }
}

/// Two fields beside each other, or one below the other when there is not enough room.
class Pair extends StatelessWidget {
  const Pair(this.a, this.b, {super.key, this.least = 260});

  final Widget a, b;

  /// The width their labels need side by side.
  final double least;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => box.maxWidth >= least * MediaQuery.textScalerOf(context).scale(1)
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: Gap.m,
            children: [
              Expanded(child: a),
              Expanded(child: b),
            ],
          )
        : Column(spacing: Gap.m, children: [a, b]),
  );
}

/// What the choices above it come down to, in words. A capsule stands beside it, as high as
/// the words are long.
class InWords extends StatelessWidget {
  const InWords(this.words, {super.key});

  final String words;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipPath(
            clipper: const ShapeBorderClipper(shape: StadiumBorder()),
            child: SizedBox(
              width: 5,
              child: Column(
                children: [
                  Expanded(
                    child: ColoredBox(color: pal.primary, child: const SizedBox.expand()),
                  ),
                  Expanded(
                    child: ColoredBox(color: pal.accent, child: const SizedBox.expand()),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(words, style: context.text.bodyMedium),
            ),
          ),
        ],
      ),
    );
  }
}

/// Keeps the text of a field in step with [value] when that changes elsewhere, for example
/// on another phone. What somebody types here is never touched.
class Following extends StatefulWidget {
  const Following(this.value, {super.key, this.show = _asItIs, required this.builder});

  final String value;

  /// How the value is written in the field.
  final String Function(String value) show;
  final Widget Function(TextEditingController text) builder;

  static String _asItIs(String value) => value;

  @override
  State<Following> createState() => _FollowingState();
}

class _FollowingState extends State<Following> {
  late TextEditingController _text = TextEditingController(text: widget.show(widget.value));

  @override
  void didUpdateWidget(Following old) {
    super.didUpdateWidget(old);
    if (widget.value == old.value || widget.value == _text.text) return;
    final shown = widget.show(widget.value);
    if (shown == _text.text) return;
    // A form may not hear about new text while it is being built, but it takes a new field.
    _text.dispose();
    _text = TextEditingController(text: shown);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_text);
}

/// An amount of the shop's settings. Like [Following], it takes over what was changed
/// elsewhere, and never rewrites what is being typed.
class Amount extends StatefulWidget {
  const Amount({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.last = false,
  });

  final String label;
  final Money value;
  final ValueChanged<Money> onChanged;

  /// Whether no other field comes after it.
  final bool last;

  @override
  State<Amount> createState() => _AmountState();
}

class _AmountState extends State<Amount> {
  late Money _typed = widget.value;

  /// Counts how often the amount came from elsewhere. Each time the field starts afresh.
  int _round = 0;

  @override
  void didUpdateWidget(Amount old) {
    super.didUpdateWidget(old);
    if (widget.value == _typed) return;
    _typed = widget.value;
    _round++;
  }

  @override
  Widget build(BuildContext context) => MoneyField(
    key: ValueKey(_round),
    label: widget.label,
    value: widget.value,
    textInputAction: widget.last ? TextInputAction.done : TextInputAction.next,
    onChanged: (amount) => widget.onChanged(_typed = amount ?? Money.zero),
  );
}
