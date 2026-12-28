import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/form_parts.dart';
import '../common/layout.dart';
import '../staff/large_text.dart';
import 'drawer.dart';
import 'widgets/cash_tray.dart';
import 'widgets/last_counts.dart';

/// The row that leads to [DrawerScreen]. It says how the last count went.
class DrawerRow extends ConsumerWidget {
  const DrawerRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => PanelRow(
    icon: Icons.point_of_sale_rounded,
    title: 'Count the drawer',
    subtitle: lastCountWords(ref.watch(dayClosesProvider).firstOrNull, ref.watch(clockProvider)()),
    onTap: () => context.push<void>(DrawerScreen.path).ignore(),
  );
}

/// Counting the cash in the evening: what is in the drawer, against what should be in it after
/// the sales of the day.
class DrawerScreen extends ConsumerStatefulWidget {
  const DrawerScreen({super.key});

  /// The address of this page.
  static const path = '/s/drawer';

  @override
  ConsumerState<DrawerScreen> createState() => _DrawerScreenState();
}

class _DrawerScreenState extends ConsumerState<DrawerScreen> {
  final _note = TextEditingController();
  final _first = FocusNode();
  final _scroll = ScrollController();
  CashCount _count = const CashCount();

  /// What was in it before the first sale. Null as long as nobody has changed it.
  Money? _opening;

  /// Whether a number is being typed. Until the last one is in the sum cannot fit, so nobody is
  /// asked yet why it does not.
  bool _typing = false;

  /// The count that was sent, once the day is closed.
  DayClose? _closed;

  @override
  void dispose() {
    _note.dispose();
    _first.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _close(DayClose due) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final fits = due.copyWith(counted: _count.sum).difference.isZero;
    final closed = await ref
        .read(apiProvider)
        .closeDay(
          counted: _count.sum,
          opening: _opening,
          expected: due.expected,
          note: fits ? '' : _note.text.trim(),
        );
    if (!mounted) return;
    setState(() => _closed = closed);
    if (_scroll.hasClients && _scroll.offset > 0) {
      _scroll.animateTo(0, duration: Motion.base, curve: Motion.travel).ignore();
    }
  }

  Future<void> _changeOpening(DayClose due) async {
    final changed = await showAppSheet<Money>(
      context,
      title: 'Before the first sale',
      builder: (_) => _Opening(due.opening),
    );
    if (changed != null && mounted) setState(() => _opening = changed);
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)();
    final due = ref.watch(drawerDueProvider(_opening)), closes = ref.watch(dayClosesProvider);
    final closed = _closed, shown = closed ?? due.copyWith(counted: _count.sum);
    final today = closes.where((c) => c.day == due.day).firstOrNull;
    final before = [...closes.where((c) => c.day.isBefore(due.day))];
    return AppPage(
      title: closed == null ? 'Count the drawer' : 'Closed for the day',
      subtitle: closed == null
          ? lastCountWords(closes.firstOrNull, now)
          : wholeTimes('${closed.byName}, ${midSentence(dayTimeLabel(closed.at, now))}'),
      controller: _scroll,
      gap: 0,
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CapsuleButton(
            step: closed != null
                ? 'done'
                : _count.isEmpty
                ? 'start'
                : 'close',
            label: closed != null
                ? 'Done'
                : _count.isEmpty
                ? 'Start counting'
                : 'Close the day',
            celebrate: false,
            onPressed: closed != null
                ? () => context.canPop() ? context.pop() : context.go(Paths.shopMore)
                : _count.isEmpty
                ? _first.requestFocus
                : () => _close(due),
          ),
          if (closed != null) RemoveRow('Count again', onTap: () => setState(() => _closed = null)),
        ],
      ),
      children: [
        Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (typing) => setState(() => _typing = typing),
          child: CashDrawer(
            shut: closed != null,
            tray: CashTray(
              count: _count,
              first: _first,
              onChanged: (count) => setState(() => _count = count),
            ),
            front: _Front(shown, counting: closed == null && _count.isEmpty),
          ),
        ),
        Unfold(
          child: closed != null || _typing || _count.isEmpty || shown.difference.isZero
              ? null
              : Padding(
                  key: const ValueKey('note'),
                  padding: const EdgeInsets.only(top: Gap.m),
                  child: AppField(
                    controller: _note,
                    label: 'Note',
                    hint: 'Somebody got the wrong change',
                    helper: 'Only if you know why. It happens to everybody.',
                    capitalization: TextCapitalization.sentences,
                    maxLines: 3,
                    maxLength: 200,
                  ),
                ),
        ),
        Unfold(
          child: closed != null || today == null
              ? null
              : Padding(
                  key: const ValueKey('again'),
                  padding: const EdgeInsets.only(top: Gap.m),
                  child: Text(
                    wholeTimes(
                      'It was counted at ${clockLabel(today.at)} already. This takes its place.',
                    ),
                    style: context.text.bodySmall,
                  ),
                ),
        ),
        const SizedBox(height: Gap.xl),
        const SectionTitle('What should be in it'),
        const SizedBox(height: Gap.m),
        _Sums(
          shown,
          now: now,
          onOpening: closed == null ? () => _changeOpening(due).ignore() : null,
        ),
        if (before.isNotEmpty) ...[
          const SizedBox(height: Gap.xl),
          const SectionTitle('The last two weeks'),
          const SizedBox(height: Gap.m),
          LastCounts(before, before: due.day, now: now),
        ],
      ],
    );
  }
}

/// What stands on the front of the drawer: what is in it, and whether that is right.
class _Front extends StatelessWidget {
  const _Front(this.close, {required this.counting});

  final DayClose close;

  /// Nothing has been counted yet.
  final bool counting;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, fits = close.difference.isZero;
    final small = context.text.bodyMedium!.copyWith(color: pal.onPrimary);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: Gap.m,
      runSpacing: Gap.s,
      children: [
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('In the drawer', style: small),
              RollingMoney(
                value: close.counted,
                style: numberStyle(32, weight: FontWeight.w700, color: pal.onPrimary),
              ),
            ],
          ),
        ),
        Swap(
          alignment: Alignment.centerRight,
          child: counting
              ? Text('${close.expected} should be in it', key: const ValueKey(0), style: small)
              : fits
              ? Container(
                  key: const ValueKey(1),
                  padding: const EdgeInsets.fromLTRB(10, 7, 14, 7),
                  decoration: ShapeDecoration(color: pal.accent, shape: const StadiumBorder()),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      Icon(Icons.check_rounded, size: 20, color: pal.onAccent),
                      Text(
                        close.verdict,
                        style: context.text.labelLarge!.copyWith(color: pal.onAccent),
                      ),
                    ],
                  ),
                )
              : Text(
                  close.verdict,
                  key: const ValueKey(2),
                  style: context.text.titleMedium!.copyWith(color: pal.onPrimary),
                ),
        ),
      ],
    );
  }
}

/// How the app knows what should be in the drawer.
class _Sums extends StatelessWidget {
  const _Sums(this.due, {required this.now, required this.onOpening});

  final DayClose due;
  final DateTime now;

  /// Changes what was in it before the first sale. Null once the day is closed.
  final VoidCallback? onOpening;

  @override
  Widget build(BuildContext context) {
    final strong = context.text.titleMedium!;
    // With large letters a sum moves below its words instead of tearing them.
    Widget line(String what, Money sum, {String sign = '', bool total = false}) => MergeSemantics(
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: Gap.m,
          children: [
            Text(what, style: total ? strong : context.text.bodyLarge),
            Text(
              '$sign$sum',
              style: numberStyle(
                total ? 20 : 17,
                weight: total ? FontWeight.w700 : FontWeight.w600,
                color: context.pal.ink,
              ),
            ),
          ],
        ),
      ),
    );
    return PanelGroup(
      children: [
        PanelRow(
          title: 'Before the first sale',
          subtitle: onOpening == null
              ? null
              : 'Change it if money went to the bank, or some was put in.',
          value: '${due.opening}',
          onTap: onOpening,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          child: Column(
            spacing: 10,
            children: [
              line('Cash sales', due.sales, sign: '+ '),
              if (!due.fromRiders.isZero) line('Handed in by riders', due.fromRiders, sign: '+ '),
              if (!due.toRiders.isZero) line('Paid to riders', due.toRiders, sign: '- '),
              if (!due.back.isZero) line('Given back to customers', due.back, sign: '- '),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          child: line('Should be in it', due.expected, total: true),
        ),
      ],
    );
  }
}

/// Asks how much was in the drawer before the first sale of the day.
class _Opening extends StatefulWidget {
  const _Opening(this.opening);

  final Money opening;

  @override
  State<_Opening> createState() => _OpeningState();
}

class _OpeningState extends State<_Opening> {
  final _form = GlobalKey<FormState>();
  late Money? _sum = widget.opening;

  void _save() {
    if (checkForm(_form)) Navigator.pop(context, _sum);
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'The last count found ${widget.opening}. Did somebody take money to the bank, or put '
          'some in?',
        ),
        const SizedBox(height: Gap.l),
        MoneyField(
          label: 'In the drawer in the morning',
          value: _sum,
          autofocus: true,
          onChanged: (sum) => _sum = sum,
          onSubmitted: (_) => _save(),
          validator: (sum) => sum == null ? 'Enter how much it was. Zero is fine.' : null,
        ),
        const SizedBox(height: Gap.xl),
        CapsuleButton(label: isLargeText(context) ? 'Use it' : 'Use this sum', onPressed: _save),
      ],
    ),
  );
}
