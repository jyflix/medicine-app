import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../common/living_list.dart';
import '../../staff/section.dart';
import 'needs.dart';

/// What waits for a person, the most pressing first. Each row opens the place where it can
/// be dealt with, and folds away once it is.
class NeedsPanel extends StatefulWidget {
  const NeedsPanel({super.key, required this.needs, required this.onOpen});

  final List<Need> needs;
  final ValueChanged<Need> onOpen;

  @override
  State<NeedsPanel> createState() => _NeedsPanelState();
}

class _NeedsPanelState extends State<NeedsPanel> {
  /// More than this would push the figures off the screen.
  static const _few = 4;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final needs = widget.needs, more = needs.length - _few;
    return Section(
      'Needs you',
      child: Panel(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: [
            LivingList(
              items: _all || more <= 0 ? needs : needs.sublist(0, _few),
              idOf: (need) => need.key,
              gap: 0,
              builder: (context, need) => PanelRow(
                leading: context.roomy ? NeedWell(need.kind) : null,
                title: need.title,
                subtitle: need.note,
                onTap: () => widget.onOpen(need),
              ),
            ),
            Unfold(
              child: needs.isEmpty
                  ? const PanelRow(
                      key: ValueKey('nothing'),
                      icon: Icons.check_rounded,
                      title: 'Nothing right now',
                      subtitle: 'Late orders, open questions and people to approve show up here.',
                    )
                  : more > 0
                  ? MoreRow(
                      key: const ValueKey('more'),
                      _all ? 'Show less' : 'Show all ${needs.length}',
                      open: _all,
                      onTap: () => setState(() => _all = !_all),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// What kind of thing waits, as a picture.
class NeedWell extends StatelessWidget {
  const NeedWell(this.kind, {super.key, this.size = 42});

  final NeedKind kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final (icon, back, ink) = switch (kind) {
      NeedKind.late => (Icons.timer_off_rounded, pal.badSoft, pal.bad),
      NeedKind.waiting => (Icons.hourglass_bottom_rounded, pal.warnSoft, pal.warn),
      NeedKind.ticket => (Icons.support_agent_rounded, pal.soft, pal.onSoft),
      NeedKind.approval => (Icons.person_add_alt_1_rounded, pal.soft, pal.onSoft),
      NeedKind.rating => (Icons.star_half_rounded, pal.soft, pal.onSoft),
    };
    return IconWell(icon, color: back, ink: ink, size: size);
  }
}

/// "3 open orders, 2 to do", for the line under the title.
String pulseWords({required int open, required int needs}) => [
  open == 0 ? 'No open orders' : count(open, 'open order'),
  if (needs > 0) '$needs to do',
].join(', ');
