import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'large_text.dart';
import 'month_bar.dart';
import 'order_facts.dart';
import 'sales_figures.dart';

/// The prescription medicines that left the shop in the month that starts at the given day,
/// newest first. Phones do not carry years of orders, so the shop's records are asked, and
/// asked again when another one is handed over.
final rxMonthProvider = FutureProvider.autoDispose.family<List<RxSale>, DateTime>((
  ref,
  month,
) async {
  ref.watch(
    ordersProvider.select(
      (all) => all.where((o) => o.needsRx && o.status == OrderStatus.delivered).length,
    ),
  );
  final next = DateTime(month.year, month.month + 1);
  final orders = await ref.watch(apiProvider).pastOrders(from: month, to: next, onlyRx: true);
  return rxRegister(orders, from: month, to: daysAfter(next, -1));
}, retry: (_, _) => null);

/// The way to the register, for the lists that lead there.
class RegisterRow extends StatelessWidget {
  const RegisterRow({super.key});

  @override
  Widget build(BuildContext context) => PanelRow(
    icon: Icons.menu_book_rounded,
    title: 'Prescription register',
    subtitle: 'What left the shop, month by month',
    onTap: () => context.push<void>(Paths.rxRegister).ignore(),
  );
}

/// Stands where a prescription would be when an admin comes by. Health details stay with the
/// people who check them.
class RxForShopkeepers extends StatelessWidget {
  const RxForShopkeepers({super.key});

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Prescriptions',
    children: [
      EmptyState(
        art: const Spot(SpotKind.prescription),
        title: 'Only shopkeepers see these',
        body:
            'Prescriptions stay with the people who check them. The register shows what left '
            'the shop.',
        action: 'Open the register',
        onAction: () => context.push<void>(Paths.rxRegister).ignore(),
      ),
    ],
  );
}

/// Every prescription medicine that left the shop, a month at a time and day by day, the way
/// an inspector wants to read it.
class RxRegisterScreen extends ConsumerStatefulWidget {
  const RxRegisterScreen({super.key});

  @override
  ConsumerState<RxRegisterScreen> createState() => _RxRegisterScreenState();
}

class _RxRegisterScreenState extends ConsumerState<RxRegisterScreen> {
  /// Null is this month, also when it turns while the page is open.
  DateTime? _month;

  /// Only the medicines of this schedule. An inspector asks for H1 as a list of its own.
  Schedule? _only;

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)();
    final latest = DateTime(now.year, now.month);
    final month = _month ?? latest;
    final answer = ref.watch(rxMonthProvider(month));
    // Half a list must not pass for a whole one, so a failure hides what was there before.
    final all = answer.hasError ? null : answer.value;
    final sales = _only == null
        ? all
        : [
            for (final s in all ?? const <RxSale>[])
              if (s.line.schedule == _only) s,
          ];
    final strict = {
      _only,
      for (final s in all ?? const <RxSale>[]) s.line.schedule,
    }.nonNulls.where((s) => s.namesDoctor);
    final what = _only == null ? 'Prescription register' : '${_only!.label} register';
    return AppPage(
      title: 'Prescription register',
      bottom: CapsuleButton(
        label: 'Share as a table',
        icon: Icons.ios_share_rounded,
        celebrate: false,
        onPressed: sales == null || sales.isEmpty
            ? null
            : () => Share.csv(
                context,
                name: '$what ${monthLabel(month)}',
                rows: rxRegisterTable(sales),
              ),
      ),
      slivers: [
        PageSliver(
          bottom: Gap.s,
          child: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Pharmacies have to keep this list. Share a copy each month.',
                  style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
                ),
                const SizedBox(height: Gap.l),
                MonthBar(
                  month: month,
                  latest: latest,
                  note: switch (sales?.length) {
                    null => null,
                    0 => 'Nothing yet',
                    final n => count(n, 'entry', 'entries'),
                  },
                  onChanged: (to) => setState(() => _month = to == latest ? null : to),
                ),
                Unfold(
                  child: strict.isEmpty
                      ? null
                      : Padding(
                          padding: const EdgeInsets.only(top: Gap.m),
                          child: ChoiceChips<Schedule?>(
                            options: [
                              const Choice(null, 'All'),
                              for (final s in Schedule.values)
                                if (strict.contains(s)) Choice(s, s.label),
                            ],
                            value: _only,
                            onChanged: (s) => setState(() => _only = s),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
        switch (answer) {
          AsyncValue(hasError: true, isLoading: false, :final error?) => SliverToBoxAdapter(
            child: ErrorState(error: error, onRetry: () => ref.invalidate(rxMonthProvider(month))),
          ),
          _ when sales == null => const PageSliver(
            child: SliverToBoxAdapter(child: SkeletonList(5)),
          ),
          _ when sales.isEmpty => SliverToBoxAdapter(
            child: EmptyState(
              art: const Spot(SpotKind.prescription),
              title: 'Nothing in ${monthLabel(month)}',
              body: _only == null
                  ? 'Prescription medicines appear here when they are handed over.'
                  : 'No medicine on ${_only!.label} was handed over.',
            ),
          ),
          _ => _Days(sales, now: now, key: ValueKey((month, _only))),
        },
      ],
    );
  }
}

class _Days extends StatelessWidget {
  const _Days(this.sales, {super.key, required this.now});

  final List<RxSale> sales;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final days = <List<RxSale>>[];
    for (final s in sales) {
      if (days.isEmpty || dayOf(days.last.first.at) != dayOf(s.at)) days.add([]);
      days.last.add(s);
    }
    return PageSliver(
      child: SliverList.builder(
        itemCount: days.length,
        itemBuilder: (context, i) {
          final day = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, Gap.m, 4, Gap.s),
                child: Semantics(
                  header: true,
                  child: Text(dayLabel(days[i].first.at, now), style: context.text.titleMedium),
                ),
              ),
              PanelGroup(children: [for (final s in days[i]) _SaleLine(s)]),
            ],
          );
          return i < 3 ? Arrive(index: i, child: day) : day;
        },
      ),
    );
  }
}

/// One medicine that left the shop: what and how much first, then for whom, on whose word,
/// and where to find the rest.
class _SaleLine extends ConsumerWidget {
  const _SaleLine(this.sale);

  final RxSale sale;

  void _open(BuildContext context, WidgetRef ref) {
    final order = sale.order;
    if (ref.read(backendProvider).db.find(Col.orders, order.id) != null) {
      context.push<void>(Paths.orderFor(ref.read(roleProvider)!, order.id)).ignore();
    } else {
      showAppSheet<void>(
        context,
        title: order.number,
        builder: (_) => PastSale(order, at: sale.at),
      ).ignore();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:at, :order, :line, :patient, :doctor, :checkedBy) = sale;
    final pal = context.pal;
    final batches = joinWords([for (final b in line.batches) b.batchNo]);
    final rest = [
      clockLabel(at),
      order.number,
      if (batches.isNotEmpty) 'batch $batches',
      if (checkedBy.isNotEmpty) 'checked by $checkedBy',
    ].join(', ');
    final who = patient.isEmpty ? 'No patient written down' : patient;
    final from = doctor.isEmpty
        ? 'No doctor written down'
        : [doctor, if (order.doctorAddress.isNotEmpty) order.doctorAddress].join(', ');
    final what = [
      if (line.maker.isNotEmpty) line.maker,
      line.pack,
      if (line.schedule.namesDoctor) line.schedule.label,
    ].join(', ');
    return Pressable(
      onTap: () => _open(context, ref),
      depth: 0.985,
      label: ['${line.qty} x ${line.name}', what, who, from, rest].join(', '),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 13, 18, 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      WholeTitle(line.name, style: context.text.titleLarge!),
                      Text(what, style: context.text.bodySmall),
                    ],
                  ),
                ),
                const SizedBox(width: Gap.m),
                Text('${line.qty} x', style: numberStyle(20, color: pal.ink)),
              ],
            ),
            const SizedBox(height: Gap.s),
            _Fact(Icons.person_outline_rounded, who, missing: patient.isEmpty),
            _Fact(Icons.medical_information_outlined, from, missing: doctor.isEmpty),
            const SizedBox(height: 4),
            Text(rest, style: context.text.bodySmall),
          ],
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.icon, this.words, {required this.missing});

  final IconData icon;
  final String words;

  /// Nobody wrote it down. That should be noticed, but it is no alarm.
  final bool missing;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Icon(icon, size: 19, color: missing ? pal.warn : pal.muted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              words,
              style: context.text.bodyMedium!.copyWith(color: missing ? pal.warn : pal.ink),
            ),
          ),
        ],
      ),
    );
  }
}
