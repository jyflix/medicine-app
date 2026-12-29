import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'drawer.dart';
import 'widgets/cash_tray.dart';
import 'widgets/drawer_front.dart';
import 'widgets/drawer_sums.dart';
import 'widgets/last_counts.dart';

/// The row that leads to [DrawerScreen].
class DrawerRow extends StatelessWidget {
  const DrawerRow({super.key});

  @override
  Widget build(BuildContext context) => PanelRow(
    icon: Icons.point_of_sale_rounded,
    title: 'Cash drawer',
    onTap: () => context.push<void>(DrawerScreen.path).ignore(),
  );
}

/// The cash in the shop: what should be in the drawer now, and counting it in the evening.
class DrawerScreen extends ConsumerStatefulWidget {
  const DrawerScreen({super.key});

  /// The address of this page.
  static const path = '/s/drawer';

  @override
  ConsumerState<DrawerScreen> createState() => _DrawerScreenState();
}

class _DrawerScreenState extends ConsumerState<DrawerScreen> {
  final _scroll = ScrollController();
  CashCount _count = const CashCount();

  /// The opening cash. Null as long as nobody has changed it.
  Money? _opening;

  /// Whether the drawer is open to be counted.
  bool _isCounting = false;

  /// The count that was sent, once the day is closed.
  DayClose? _closed;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _show({required bool counting, DayClose? closed}) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _isCounting = counting;
      _closed = closed;
    });
    if (!_scroll.hasClients || _scroll.offset <= 0) return;
    if (Motion.reduced(context)) {
      _scroll.jumpTo(0);
    } else {
      _scroll.animateTo(0, duration: Motion.base, curve: Motion.travel).ignore();
    }
  }

  Future<DayClose> _send({String note = ''}) => ref
      .read(apiProvider)
      .closeDay(
        counted: _count.sum,
        opening: _opening,
        expected: ref.read(drawerDueProvider(_opening)).expected,
        note: note,
      );

  /// Closes the day at once when the count matches. Otherwise somebody has to look at it first.
  Future<void>? _close(DayClose shown) {
    if (shown.difference.isZero) return _closeNow();
    _closeAnyway().ignore();
    return null;
  }

  Future<void> _closeNow() async {
    final closed = await _send();
    if (mounted) _show(counting: false, closed: closed);
  }

  Future<void> _closeAnyway() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final closed = await showAppSheet<DayClose>(
      context,
      title: 'Close day',
      builder: (_) => _Mismatch(opening: _opening, counted: _count.sum, onClose: _send),
    );
    if (closed != null && mounted) _show(counting: false, closed: closed);
  }

  Future<void> _changeOpening(DayClose due) async {
    final changed = await showAppSheet<Money>(
      context,
      title: 'Opening cash',
      builder: (_) => _Opening(due.opening),
    );
    if (changed != null && mounted) setState(() => _opening = changed);
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)();
    final due = ref.watch(drawerDueProvider(_opening)), closes = ref.watch(dayClosesProvider);
    final closed = _closed, today = closes.where((c) => c.day == due.day).firstOrNull;
    final shown = closed ?? (_isCounting ? due.copyWith(counted: _count.sum) : due);
    final step = closed != null
        ? DrawerStep.closed
        : _isCounting
        ? DrawerStep.counting
        : DrawerStep.open;
    return PopScope(
      canPop: !_isCounting,
      onPopInvokedWithResult: (popped, _) => popped ? null : _show(counting: false),
      child: AppPage(
        title: switch (step) {
          DrawerStep.open => 'Cash drawer',
          DrawerStep.counting => 'Count cash',
          DrawerStep.closed => 'Day closed',
        },
        controller: _scroll,
        gap: 0,
        bottom: _Buttons(
          step: step,
          isAgain: today != null,
          sum: _count.isEmpty ? null : _count.sum,
          onCount: () => _show(counting: true),
          onClose: () => _close(shown),
          onDone: () => context.canPop() ? context.pop() : context.go(Paths.shopMore),
        ),
        children: [
          CashDrawer(
            shut: !_isCounting,
            rings: closed != null,
            tray: CashTray(count: _count, onChanged: (count) => setState(() => _count = count)),
            front: DrawerFront(
              shown,
              step: step,
              isCounted: !_count.isEmpty,
              countedAt: today == null ? null : clockLabel(today.at),
            ),
          ),
          Unfold(
            child: step != DrawerStep.counting || today == null
                ? null
                : Padding(
                    key: const ValueKey('again'),
                    padding: const EdgeInsets.only(top: Gap.m),
                    child: Text(
                      'Replaces the count of ${clockLabel(today.at)}',
                      textAlign: TextAlign.center,
                      style: context.text.bodySmall,
                    ),
                  ),
          ),
          Unfold(
            child: _isCounting
                ? null
                : Padding(
                    key: const ValueKey('sums'),
                    padding: const EdgeInsets.only(top: Gap.l),
                    child: DrawerSums(
                      shown,
                      isCounted: closed != null,
                      onOpening: closed == null ? () => _changeOpening(due).ignore() : null,
                    ),
                  ),
          ),
          Unfold(
            child: step != DrawerStep.open
                ? null
                : LastCounts(
                    key: const ValueKey('days'),
                    [...closes.where((c) => c.day.isBefore(due.day))],
                    before: due.day,
                    now: now,
                  ),
          ),
        ],
      ),
    );
  }
}

/// The one thing to do next, and counting once more when the day is closed.
class _Buttons extends StatelessWidget {
  const _Buttons({
    required this.step,
    required this.isAgain,
    required this.sum,
    required this.onCount,
    required this.onClose,
    required this.onDone,
  });

  final DrawerStep step;

  /// Whether today was counted before.
  final bool isAgain;

  /// What was counted so far. Null while that is nothing.
  final Money? sum;
  final VoidCallback onCount, onDone;
  final Future<void>? Function() onClose;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Unfold(
        child: step != DrawerStep.closed
            ? null
            : Padding(
                key: const ValueKey('again'),
                padding: const EdgeInsets.only(bottom: Gap.m),
                child: CapsuleButton(
                  label: 'Count again',
                  tone: ButtonTone.soft,
                  onPressed: onCount,
                ),
              ),
      ),
      CapsuleButton(
        step: step,
        label: switch (step) {
          DrawerStep.open => isAgain ? 'Count again' : 'Count cash',
          DrawerStep.counting => 'Close day',
          DrawerStep.closed => 'Done',
        },
        trailing: step == DrawerStep.counting && sum != null ? '$sum' : null,
        celebrate: false,
        onPressed: switch (step) {
          DrawerStep.open => onCount,
          DrawerStep.counting => sum == null ? null : onClose,
          DrawerStep.closed => onDone,
        },
      ),
    ],
  );
}

/// The count does not match. It can be closed like that, with a note for whoever does the books.
class _Mismatch extends ConsumerStatefulWidget {
  const _Mismatch({required this.opening, required this.counted, required this.onClose});

  final Money? opening;
  final Money counted;
  final Future<DayClose> Function({String note}) onClose;

  @override
  ConsumerState<_Mismatch> createState() => _MismatchState();
}

class _MismatchState extends ConsumerState<_Mismatch> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _close() async {
    final closed = await widget.onClose(note: _note.text.trim());
    if (mounted) popIfOnTop(context, closed);
  }

  @override
  Widget build(BuildContext context) {
    // A sale in the meantime changes what it should be.
    final due = ref.watch(drawerDueProvider(widget.opening)).copyWith(counted: widget.counted);
    final fits = due.difference.isZero;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          due.verdict,
          style: context.text.displayMedium!.copyWith(
            color: fits ? context.pal.good : context.pal.warn,
          ),
        ),
        const SizedBox(height: Gap.xs),
        Text('Expected ${due.expected}', style: context.text.bodyMedium),
        const SizedBox(height: 20),
        AppField(
          controller: _note,
          label: 'Note (optional)',
          hint: 'Wrong change given',
          capitalization: TextCapitalization.sentences,
          maxLines: 3,
          maxLength: 200,
        ),
        const SizedBox(height: 20),
        CapsuleButton(
          label: 'Check again',
          tone: ButtonTone.soft,
          onPressed: () => Navigator.pop(context),
        ),
        const SizedBox(height: Gap.m),
        CapsuleButton(label: 'Close day', onPressed: _close),
      ],
    );
  }
}

/// Changes how much was in the drawer before the first sale of the day.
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
        MoneyField(
          label: 'Cash before the first sale',
          value: _sum,
          autofocus: true,
          onChanged: (sum) => _sum = sum,
          onSubmitted: (_) => _save(),
          validator: (sum) => sum == null ? 'Enter the opening cash' : null,
        ),
        const SizedBox(height: Gap.xl),
        CapsuleButton(label: 'Save', onPressed: _save),
      ],
    ),
  );
}
