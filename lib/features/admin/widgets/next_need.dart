import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../staff/desk.dart';
import '../../staff/desk_views.dart';
import 'needs.dart';
import 'needs_panel.dart';

/// The most pressing thing that waits for a person, in one line right below the total. When
/// it is done the next one rolls up.
class NextNeed extends ConsumerWidget {
  const NextNeed({super.key, required this.needs, required this.onOpen, required this.onAll});

  /// At least one, the most pressing first.
  final List<Need> needs;
  final ValueChanged<Need> onOpen;

  /// Goes to the list with all of them.
  final VoidCallback onAll;

  static const _height = 56.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final need = needs.first, more = needs.length - 1;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.pal.surface,
        borderRadius: BorderRadius.circular(_height / 2),
      ),
      child: Row(
        children: [
          Expanded(
            child: Swap(
              alignment: AlignmentDirectional.centerStart,
              child: _Line(need, key: ValueKey(need.key), onTap: () => onOpen(need)),
            ),
          ),
          Stretch(
            alignment: Alignment.centerRight,
            child: more == 0
                ? const SizedBox(height: _height)
                : Pressable(
                    onTap: onAll,
                    depth: 0.92,
                    shape: const StadiumBorder(),
                    label: '${count(more, 'more thing')} to do',
                    hint: 'Goes to the list',
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 40, minWidth: 48),
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 13),
                        decoration: ShapeDecoration(
                          color: context.pal.soft,
                          shape: const StadiumBorder(),
                        ),
                        child: RollingNumber(
                          value: more,
                          prefix: '+',
                          style: numberStyle(
                            15,
                            weight: FontWeight.w700,
                            color: context.pal.onSoft,
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _Line extends ConsumerWidget {
  const _Line(this.need, {super.key, required this.onTap});

  final Need need;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roomy = context.roomy;
    final ticket = need.kind == NeedKind.ticket ? ref.watch(threadProvider(need.id)) : null;
    return Pressable(
      onTap: onTap,
      depth: 0.98,
      shape: const StadiumBorder(),
      label: 'Next to do: ${need.title}, ${need.brief}',
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: NextNeed._height),
        child: Padding(
          padding: EdgeInsets.fromLTRB(roomy ? 8 : 20, 6, 4, 6),
          child: Row(
            children: [
              if (roomy) ...[
                if (ticket != null) TicketFace(ticket, size: 40) else NeedWell(need.kind, size: 40),
                const SizedBox(width: 11),
              ],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      need.title,
                      maxLines: roomy ? 1 : 3,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleSmall,
                    ),
                    Text(
                      need.brief,
                      maxLines: roomy ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
