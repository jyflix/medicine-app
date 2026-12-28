import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../staff/large_text.dart';
import '../staff/minute_builder.dart';
import '../staff/moving_list.dart';
import '../staff/prescriptions.dart';
import '../staff/rx_look.dart';
import '../staff/rx_register.dart';

/// Every prescription the shop was sent: those that wait for a pharmacist, the longest wait
/// on top, and below them everything that was decided.
class RxQueueScreen extends ConsumerStatefulWidget {
  const RxQueueScreen({super.key});

  @override
  ConsumerState<RxQueueScreen> createState() => _RxQueueScreenState();
}

class _RxQueueScreenState extends ConsumerState<RxQueueScreen> {
  final _search = TextEditingController();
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
    final typed = _search.text.trim();
    final decided = [
      for (final rx in findPrescriptions(ref.watch(rxDecidedProvider), typed))
        if (_only == null || rx.status == _only) rx,
    ];
    final now = ref.watch(clockProvider)();
    return AppPage(
      title: 'Prescriptions',
      bottom: waiting.isEmpty
          ? null
          : CapsuleButton(
              label: waiting.length == 1 ? 'Check it now' : 'Start checking',
              trailing: isLargeText(context) ? null : '${waiting.length} waiting',
              onPressed: () => _open(waiting.first),
            ),
      slivers: [
        if (waiting.isEmpty)
          const PageSliver(
            child: SliverToBoxAdapter(
              child: Panel(
                child: EmptyState(
                  art: Spot(SpotKind.allDone, size: 128),
                  title: 'Nothing to check',
                  body: 'New prescriptions appear here by themselves.',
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
        PageSliver(
          top: waiting.isEmpty ? Gap.m : 0,
          child: const SliverToBoxAdapter(child: PanelGroup(children: [RegisterRow()])),
        ),
        PageSliver(
          top: Gap.xl,
          child: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionTitle('Checked'),
                const SizedBox(height: Gap.m),
                SearchPill(
                  controller: _search,
                  hint: 'Patient, customer or doctor',
                  heroTag: null,
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: Gap.m),
                ChoiceChips(
                  options: const [
                    Choice<RxStatus?>(null, 'All'),
                    Choice(RxStatus.approved, 'Approved'),
                    Choice(RxStatus.rejected, 'Not accepted'),
                  ],
                  value: _only,
                  onChanged: (status) => setState(() => _only = status),
                ),
              ],
            ),
          ),
        ),
        if (decided.isEmpty)
          SliverToBoxAdapter(
            child: EmptyState(
              art: Spot(typed.isEmpty ? SpotKind.prescription : SpotKind.search),
              title: typed.isEmpty ? 'None yet' : 'No prescription matches that',
              body: typed.isEmpty
                  ? 'What you decided stays here, so you can look it up.'
                  : 'Try part of a name or a phone number.',
            ),
          ),
        PageSliver(
          top: Gap.m,
          child: SliverList.separated(
            itemCount: decided.length,
            separatorBuilder: (_, _) => const SizedBox(height: Gap.s),
            itemBuilder: (_, i) => _DecidedRx(
              decided[i],
              now: now,
              key: ValueKey(decided[i].id),
              onTap: () => _open(decided[i]),
            ),
          ),
        ),
      ],
    );
  }
}

/// A prescription somebody waits for. How long is what counts here, and whether an order
/// is held up by it.
class _WaitingRx extends ConsumerWidget {
  const _WaitingRx(this.rx, {required this.onTap});

  final Prescription rx;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = ref.watch(orderHeldUpByProvider(rx.id));
    final since = ref.watch(rxWaitsSinceProvider(rx.id)) ?? rx.createdAt;
    final large = isLargeText(context);
    return MinuteBuilder(
      since: since,
      builder: (context, now) => Panel(
        padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
        onTap: onTap,
        label: [
          'Check the prescription for ${rx.patientName}',
          ?rx.sender,
          'waiting for ${spanLabel(now.difference(since))}',
          if (order != null) '${order.number} waits for it',
        ].join(', '),
        child: Row(
          children: [
            if (!large) ...[RxThumb(rx, width: 66), const SizedBox(width: 14)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(rx.patientName, style: context.text.titleLarge),
                  if (rx.sender case final from?) Text(from, style: context.text.bodySmall),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      Tag(
                        'Waiting ${spanLabel(now.difference(since))}',
                        tone: Tone.warn,
                        icon: large ? null : Icons.hourglass_top_rounded,
                      ),
                      if (order != null)
                        Tag('For ${order.number}', icon: large ? null : Icons.receipt_long_rounded),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.chevron_right_rounded, color: context.pal.muted),
          ],
        ),
      ),
    );
  }
}

class _DecidedRx extends StatelessWidget {
  const _DecidedRx(this.rx, {super.key, required this.now, required this.onTap});

  final Prescription rx;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Panel(
    radius: Corner.m,
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
    onTap: onTap,
    label: '${rx.patientName}, ${rx.stateLabel(now)}, ${rx.story(now)}',
    child: Row(
      children: [
        RxThumb(rx),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(rx.patientName, style: context.text.titleMedium),
                  RxTag(rx, now),
                ],
              ),
              const SizedBox(height: 3),
              Text(rx.story(now), style: context.text.bodySmall),
            ],
          ),
        ),
      ],
    ),
  );
}
