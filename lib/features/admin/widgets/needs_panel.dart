import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../account/widgets/living_list.dart';
import 'needs.dart';
import 'remembered.dart';

/// What waits for a person, the most pressing first. Each row opens the place where it can
/// be dealt with, and folds away once it is.
class NeedsPanel extends ConsumerStatefulWidget {
  const NeedsPanel({super.key, required this.now});

  final DateTime now;

  @override
  ConsumerState<NeedsPanel> createState() => _NeedsPanelState();
}

class _NeedsPanelState extends ConsumerState<NeedsPanel> {
  /// More than this would push the figures off the screen.
  static const _few = 4;
  bool _all = false;

  void _open(Need need) {
    if (need.kind == NeedKind.rating) ref.read(seenRatingsProvider.notifier).add(need.id);
    context.push<void>(need.path).ignore();
  }

  @override
  Widget build(BuildContext context) {
    final needs = ref.watch(needsProvider(widget.now));
    final more = needs.length - _few;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(
          'Needs you',
          action: more > 0 ? (_all ? 'Show less' : 'Show all ${needs.length}') : null,
          onAction: () => setState(() => _all = !_all),
        ),
        const SizedBox(height: Gap.m),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              LivingList(
                items: _all || more <= 0 ? needs : needs.sublist(0, _few),
                idOf: (need) => '${need.kind.name} ${need.id}',
                gap: 0,
                builder: (context, need) => _NeedRow(need, onTap: () => _open(need)),
              ),
              Unfold(
                child: needs.isNotEmpty
                    ? null
                    : const PanelRow(
                        key: ValueKey('nothing'),
                        icon: Icons.check_rounded,
                        title: 'Nothing right now',
                        subtitle: 'Late orders, open questions and people to approve show up here.',
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _NeedRow extends StatelessWidget {
  const _NeedRow(this.need, {required this.onTap});

  final Need need;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final (icon, back, ink) = switch (need.kind) {
      NeedKind.late => (Icons.timer_off_rounded, pal.badSoft, pal.bad),
      NeedKind.waiting => (Icons.hourglass_bottom_rounded, pal.warnSoft, pal.warn),
      NeedKind.ticket => (Icons.support_agent_rounded, pal.soft, pal.onSoft),
      NeedKind.approval => (Icons.person_add_alt_1_rounded, pal.soft, pal.onSoft),
      NeedKind.rating => (Icons.star_half_rounded, pal.soft, pal.onSoft),
    };
    final roomy = MediaQuery.textScalerOf(context).scale(16) < 25;
    return PanelRow(
      leading: roomy ? IconWell(icon, color: back, ink: ink) : null,
      title: need.title,
      subtitle: need.note,
      onTap: onTap,
    );
  }
}

/// "3 orders open, 2 things need you", for the line under the title.
String pulseWords({required int open, required int needs}) => [
  open == 0 ? 'No open orders' : count(open, 'open order'),
  if (needs > 0) '${count(needs, 'thing')} need${needs == 1 ? 's' : ''} you',
].join(', ');
