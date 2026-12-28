import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'widgets/invite_ticket.dart';

/// Asking a friend to join: the code, what both get for it, and who came.
class InviteScreen extends ConsumerWidget {
  const InviteScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final code = ref.watch(meProvider)?.referralCode ?? '';
    final shop = ref.row(Col.settings, 'shop');
    if (shop == null || code.isEmpty) return const AppPage(title: 'Invite friends');
    final friends = ref.watch(_friendsProvider);
    final now = ref.watch(clockProvider)();
    return AppPage(
      title: 'Invite friends',
      bottom: Builder(
        builder: (context) => CapsuleButton(
          label: 'Share your code',
          icon: Icons.ios_share_rounded,
          celebrate: false,
          onPressed: () => Share.invite(context, code: code, shop: shop),
        ),
      ),
      children: [
        InviteTicket(code: code, reward: shop.referralReward, shopName: shop.name),
        _Steps([
          'Send the code to a friend.',
          'They type it in when they make their account.',
          if (shop.referralReward.isPositive)
            'When their first order is delivered, you each get ${shop.referralReward}.'
          else
            'They order the way you do.',
        ]),
        if (friends.isNotEmpty) ...[
          const SizedBox(height: Gap.xs),
          SectionTitle('${count(friends.length, 'friend')} joined'),
          PanelGroup(
            children: [
              for (final f in friends)
                PanelRow(
                  leading: Avatar(name: _nameIn(f), tint: tintOf(_nameIn(f))),
                  title: _nameIn(f),
                  subtitle: dateLabel(f.at, now),
                  value: Money(f.amount).format(plus: true),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// The rewards for friends who came. Customers cannot see other customers, so the wallet is
/// the only place that names them.
final _friendsProvider = Provider.autoDispose<List<LedgerEntry>>(
  (ref) => [
    for (final e in ref.rows(Col.ledger)..sort((a, b) => b.at.compareTo(a.at)))
      if (e.kind == LedgerKind.wallet && e.amount > 0 && e.title.endsWith(_joined)) e,
  ],
);

/// How the title of such a reward ends: "Kiran joined".
const _joined = ' joined';

String _nameIn(LedgerEntry e) => e.title.substring(0, e.title.length - _joined.length);

/// How it works, one line for each step.
class _Steps extends StatelessWidget {
  const _Steps(this.lines);

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: Gap.m,
        children: [
          for (final (i, line) in lines.indexed)
            Row(
              children: [
                SizedBox.square(
                  dimension: 34,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(color: pal.soft, shape: const CircleBorder()),
                    child: Center(
                      child: MediaQuery.withNoTextScaling(
                        child: Text('${i + 1}', style: numberStyle(15, color: pal.onSoft)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(child: Text(line, style: context.text.bodyMedium)),
              ],
            ),
        ],
      ),
    );
  }
}
