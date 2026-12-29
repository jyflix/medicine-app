import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../../common/living_list.dart';
import '../../staff/even_lines.dart';
import 'needs.dart';

/// What waits for a person, the most pressing first. Each row opens the place where it can
/// be dealt with. Once it is, the row folds away and the next one moves up.
class ToDoPanel extends StatefulWidget {
  const ToDoPanel({super.key, required this.needs, required this.onOpen});

  final List<Need> needs;
  final ValueChanged<Need> onOpen;

  @override
  State<ToDoPanel> createState() => _ToDoPanelState();
}

class _ToDoPanelState extends State<ToDoPanel> {
  /// More than this would push the figures off the screen.
  static const _few = 3;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final needs = widget.needs, more = needs.length > _few;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          'To do',
          action: !more
              ? null
              : _all
              ? 'Show less'
              : 'See all ${needs.length}',
          onAction: () => setState(() => _all = !_all),
        ),
        SizedBox(height: more ? 0 : Gap.m),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              LivingList(
                items: _all || !more ? needs : needs.sublist(0, _few),
                idOf: (need) => need.key,
                gap: 0,
                builder: (context, need) => _NeedRow(need, onTap: () => widget.onOpen(need)),
              ),
              Unfold(
                child: needs.isNotEmpty
                    ? null
                    : const PanelRow(
                        key: ValueKey('nothing'),
                        icon: Icons.check_rounded,
                        title: 'All done',
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One thing to do: a sign for its kind, what it is, and for how long it has been waiting.
class _NeedRow extends StatelessWidget {
  const _NeedRow(this.need, {required this.onTap});

  final Need need;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return MergeSemantics(
      child: Semantics(
        label: [if (need.urgent) 'Urgent', need.who].join(', '),
        child: Pressable(
          onTap: onTap,
          depth: 0.985,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
            child: Row(
              children: [
                if (context.roomy) ...[NeedWell(need), const SizedBox(width: 14)],
                Expanded(
                  child: EvenLines(child: Text(need.title, style: context.text.titleMedium)),
                ),
                const SizedBox(width: Gap.m),
                Text(
                  need.since,
                  style: context.text.bodySmall!.copyWith(
                    color: need.urgent ? pal.bad : pal.muted,
                    fontWeight: need.urgent ? FontWeight.w600 : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What kind of thing waits, as a picture. In red when it cannot wait.
class NeedWell extends StatelessWidget {
  const NeedWell(this.need, {super.key});

  final Need need;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final icon = switch (need.kind) {
      NeedKind.late => Icons.timer_off_rounded,
      NeedKind.waiting => Icons.hourglass_bottom_rounded,
      NeedKind.ticket => Icons.chat_bubble_rounded,
      NeedKind.approval => Icons.person_add_alt_1_rounded,
      NeedKind.rating => Icons.star_half_rounded,
    };
    return IconWell(
      icon,
      color: need.urgent ? pal.badSoft : pal.soft,
      ink: need.urgent ? pal.bad : pal.onSoft,
      size: 42,
    );
  }
}
