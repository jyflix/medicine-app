import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../staff/minute_builder.dart';
import '../staff/moving_list.dart';
import '../staff/prescriptions.dart';
import '../staff/rx_look.dart';
import '../staff/rx_register.dart';
import 'widgets/pack_stack.dart';
import 'widgets/wait_ring.dart';

/// Every prescription the shop was sent: those that wait for a pharmacist, the longest wait
/// on top, and behind a second tab everything that was decided.
class RxQueueScreen extends ConsumerStatefulWidget {
  const RxQueueScreen({super.key});

  @override
  ConsumerState<RxQueueScreen> createState() => _RxQueueScreenState();
}

class _RxQueueScreenState extends ConsumerState<RxQueueScreen> {
  final _search = TextEditingController();

  /// Whether the second tab is on show.
  bool _reviewed = false;
  RxStatus? _only;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _open(Prescription rx) => openPrescription(context, rx.id);

  @override
  Widget build(BuildContext context) {
    if (ref.watch(roleProvider) == Role.admin) return const RxForShopkeepers();
    final waiting = ref.watch(rxWaitingProvider);
    return AppPage(
      title: 'Prescriptions',
      actions: [
        RoundButton(
          icon: Icons.menu_book_rounded,
          label: 'Prescription register',
          onTap: () => context.push<void>(Paths.rxRegister).ignore(),
        ),
      ],
      slivers: [
        PageSliver(
          bottom: Gap.l,
          child: SliverToBoxAdapter(
            child: CapsuleTabs(
              options: [
                Choice(false, 'New', badge: waiting.length),
                const Choice(true, 'Reviewed'),
              ],
              value: _reviewed,
              onChanged: (reviewed) => setState(() => _reviewed = reviewed),
            ),
          ),
        ),
        if (_reviewed)
          ..._decided()
        else ...[
          if (waiting.isEmpty)
            const PageSliver(
              child: SliverToBoxAdapter(
                child: Panel(
                  child: EmptyState(
                    art: Spot(SpotKind.allDone, size: 128),
                    title: 'No new prescriptions',
                  ),
                ),
              ),
            ),
          PageSliver(
            child: MovingList(
              items: waiting,
              idOf: (rx) => rx.id,
              builder: (context, rx) => _WaitingRx(rx, onTap: () => _open(rx)),
            ),
          ),
        ],
      ],
    );
  }

  List<Widget> _decided() {
    final now = ref.watch(clockProvider)(), typed = _search.text.trim();
    final found = [
      for (final rx in findPrescriptions(ref.watch(rxDecidedProvider), typed))
        if (_only == null || rx.status == _only) rx,
    ];
    return [
      PageSliver(
        bottom: Gap.m,
        child: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: Gap.m,
            children: [
              SearchPill(
                controller: _search,
                hint: 'Patient or doctor',
                heroTag: null,
                onChanged: (_) => setState(() {}),
              ),
              ChoiceChips(
                options: const [
                  Choice<RxStatus?>(null, 'All'),
                  Choice(RxStatus.approved, 'Approved'),
                  Choice(RxStatus.rejected, 'Rejected'),
                ],
                value: _only,
                onChanged: (status) => setState(() => _only = status),
              ),
            ],
          ),
        ),
      ),
      if (found.isEmpty)
        SliverToBoxAdapter(
          child: EmptyState(
            art: Spot(typed.isEmpty ? SpotKind.prescription : SpotKind.search),
            title: typed.isEmpty ? 'No prescriptions yet' : 'No results',
          ),
        ),
      PageSliver(
        child: SliverList.separated(
          itemCount: found.length,
          separatorBuilder: (_, _) => const SizedBox(height: Gap.m),
          itemBuilder: (_, i) => _DecidedRx(
            found[i],
            now: now,
            key: ValueKey(found[i].id),
            onTap: () => _open(found[i]),
          ),
        ),
      ),
    ];
  }
}

/// A prescription somebody waits for: the paper itself, whose it is, how long they have been
/// waiting, and the packs of the order that is held up by it.
class _WaitingRx extends ConsumerWidget {
  const _WaitingRx(this.rx, {required this.onTap});

  final Prescription rx;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = ref.watch(orderHeldUpByProvider(rx.id));
    final since = ref.watch(rxWaitsSinceProvider(rx.id)) ?? rx.createdAt;
    final lines = [...?order?.lines.where((l) => l.needsRx)];
    return MinuteBuilder(
      since: since,
      builder: (context, now) => Panel(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            // The button below is a neighbour, so that a tap on it does not press the whole card.
            Pressable(
              onTap: onTap,
              depth: 0.985,
              label: [
                rx.patientName,
                ?rx.sender,
                'waiting for ${spanLabel(now.difference(since))}',
                if (order != null) 'order ${order.number}',
              ].join(', '),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                child: Row(
                  children: [
                    RxThumb(rx, width: 78),
                    const SizedBox(width: Gap.l),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          WholeWords(child: Text(rx.patientName, style: context.text.titleLarge)),
                          if (rx.sender case final from?) Text(from, style: context.text.bodySmall),
                          if (lines.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            PackStack(lines, size: 44),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: Gap.m),
                    WaitRing(since: since, size: 52),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: CapsuleButton(label: 'Review', onPressed: onTap),
            ),
          ],
        ),
      ),
    );
  }
}

/// One that was decided. How is a mark at the end of the row, because a list of them is read by
/// colour.
class _DecidedRx extends StatelessWidget {
  const _DecidedRx(this.rx, {super.key, required this.now, required this.onTap});

  final Prescription rx;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final (tone, icon) = rx.look(now);
    final (back, ink) = switch (tone) {
      Tone.good => (pal.goodSoft, pal.good),
      Tone.bad => (pal.badSoft, pal.bad),
      Tone.warn => (pal.warnSoft, pal.warn),
      Tone.plain => (pal.sunken, pal.muted),
    };
    return Panel(
      padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
      onTap: onTap,
      label: [rx.patientName, rx.doctor, rx.stateLabel(now), ?rx.validity(now)].join(', '),
      child: Row(
        children: [
          RxThumb(rx, width: 48),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                WholeWords(child: Text(rx.patientName, style: context.text.titleMedium)),
                Text(rx.doctor, style: context.text.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: Gap.m),
          IconWell(icon, color: back, ink: ink, size: 38),
        ],
      ),
    );
  }
}
