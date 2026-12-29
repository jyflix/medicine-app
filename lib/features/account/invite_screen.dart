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
          label: 'Share code',
          icon: Icons.ios_share_rounded,
          celebrate: false,
          onPressed: () => Share.invite(context, code: code, shop: shop),
        ),
      ),
      children: [
        InviteTicket(code: code, reward: shop.referralReward),
        const _Steps(),
        if (friends.isNotEmpty) ...[
          const SizedBox(height: Gap.xs),
          const SectionTitle('Friends joined'),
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

/// How it works, as three pictures in a row.
class _Steps extends StatelessWidget {
  const _Steps();

  static const _all = [
    (Icons.ios_share_rounded, 'Share code'),
    (Icons.person_add_rounded, 'They join'),
    (Icons.shopping_bag_rounded, 'They order'),
  ];

  /// Across the circle around an icon.
  static const _well = 52.0;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Panel(
      padding: const EdgeInsets.fromLTRB(Gap.s, 20, Gap.s, 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, (icon, words)) in _all.indexed)
            Expanded(
              child: Column(
                spacing: Gap.s,
                children: [
                  SizedBox(
                    height: _well,
                    child: Row(
                      children: [
                        // From one circle to the next.
                        Expanded(child: i == 0 ? const SizedBox() : _Path(pal.line)),
                        IconWell(
                          icon,
                          size: _well,
                          color: i == _all.length - 1 ? pal.accent : null,
                          ink: i == _all.length - 1 ? pal.onAccent : null,
                        ),
                        Expanded(child: i == _all.length - 1 ? const SizedBox() : _Path(pal.line)),
                      ],
                    ),
                  ),
                  Text(words, textAlign: TextAlign.center, style: context.text.labelMedium),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Half of the line between two steps.
class _Path extends StatelessWidget {
  const _Path(this.color);

  final Color color;

  @override
  Widget build(BuildContext context) => Center(
    child: ColoredBox(
      color: color,
      child: const SizedBox(height: 3, width: double.infinity),
    ),
  );
}
