import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'figures.dart';
import 'widgets/large_text.dart';
import 'widgets/order_facts.dart';

/// Opens the prescription register. The app's map of pages has no address for it yet, so it
/// goes on top of whatever led there.
Future<void> openRxRegister(BuildContext context) => Navigator.of(
  context,
  rootNavigator: true,
).push(MaterialPageRoute<void>(builder: (_) => const RxRegisterScreen()));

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
    onTap: () => openRxRegister(context).ignore(),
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
        onAction: () => openRxRegister(context).ignore(),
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

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)();
    final latest = DateTime(now.year, now.month);
    final month = _month ?? latest;
    final answer = ref.watch(rxMonthProvider(month));
    // Half a list must not pass for a whole one, so a failure hides what was there before.
    final sales = answer.hasError ? null : answer.value;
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
                name: 'Prescription register ${monthLabel(month)}',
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
                _MonthBar(
                  month: month,
                  latest: latest,
                  entries: sales?.length,
                  onChanged: (to) => setState(() => _month = to == latest ? null : to),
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
              body: 'Prescription medicines appear here when they are handed over.',
            ),
          ),
          _ => _Days(sales, now: now, key: ValueKey(month)),
        },
      ],
    );
  }
}

/// Steps through the months. Tapping the name in the middle jumps further back.
class _MonthBar extends StatelessWidget {
  const _MonthBar({
    required this.month,
    required this.latest,
    required this.entries,
    required this.onChanged,
  });

  final DateTime month, latest;

  /// Null while the list is on its way.
  final int? entries;
  final ValueChanged<DateTime> onChanged;

  DateTime _step(int by) => DateTime(month.year, month.month + by);

  Future<void> _choose(BuildContext context) async {
    final to = await showAppSheet<DateTime>(
      context,
      title: 'Choose a month',
      builder: (context) => _MonthChoice(month: month, latest: latest),
    );
    if (to != null) onChanged(to);
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, name = monthLabel(month);
    return DecoratedBox(
      decoration: ShapeDecoration(color: pal.sunken, shape: const StadiumBorder()),
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Row(
          children: [
            RoundButton(
              icon: Icons.chevron_left_rounded,
              label: monthLabel(_step(-1)),
              onTap: () => onChanged(_step(-1)),
            ),
            Expanded(
              child: Pressable(
                onTap: () => _choose(context).ignore(),
                label: [name, if (entries case final n?) _entries(n)].join(', '),
                hint: 'Choose another month',
                shape: const StadiumBorder(),
                child: Swap(
                  child: Column(
                    key: ValueKey(month),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(name, textAlign: TextAlign.center, style: context.text.titleLarge),
                      Text(
                        // Keeps its line, so that the bar does not jump.
                        entries == null ? ' ' : _entries(entries!),
                        textAlign: TextAlign.center,
                        style: context.text.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            // Nothing can have left the shop next month.
            if (month.isBefore(latest))
              RoundButton(
                icon: Icons.chevron_right_rounded,
                label: monthLabel(_step(1)),
                onTap: () => onChanged(_step(1)),
              )
            else
              const SizedBox.square(dimension: 48),
          ],
        ),
      ),
    );
  }

  static String _entries(int n) => n == 0 ? 'Nothing yet' : count(n, 'entry', 'entries');
}

/// The months of this year and the two before, for a jump straight to one.
class _MonthChoice extends StatelessWidget {
  const _MonthChoice({required this.month, required this.latest});

  final DateTime month, latest;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (var year = latest.year; year > latest.year - 3; year--) ...[
        Text('$year', style: context.text.titleMedium),
        const SizedBox(height: Gap.s),
        ChoiceChips(
          wraps: true,
          options: [
            for (var m = 1; m <= (year == latest.year ? latest.month : 12); m++)
              Choice(DateTime(year, m), monthLabel(DateTime(year, m)).split(' ').first),
          ],
          value: month,
          onChanged: (to) => Navigator.pop(context, to),
        ),
        const SizedBox(height: Gap.l),
      ],
    ],
  );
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
    final from = doctor.isEmpty ? 'No doctor written down' : doctor;
    return Pressable(
      onTap: () => _open(context, ref),
      depth: 0.985,
      label: ['${line.qty} x ${line.name}', line.pack, who, from, rest].join(', '),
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
                      Text(line.pack, style: context.text.bodySmall),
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
