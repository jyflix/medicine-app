import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/doses.dart';
import '../common/form_parts.dart';
import '../common/on_paper.dart';
import '../common/one_line.dart';
import '../common/pickers.dart';
import 'widgets/care_row.dart';
import 'widgets/day_list.dart' show SkyMark;
import 'widgets/day_ring.dart';
import 'widgets/dose_digits.dart';
import 'widgets/letters.dart';
import 'widgets/people_chips.dart';

/// Turns what the doctor wrote into reminders, all of them with one tap.
///
/// It is a copy of the paper. The digits a doctor writes, 1-0-1, leap up as capsules and drop into
/// the ring of the day.
class StartRemindersScreen extends ConsumerWidget {
  const StartRemindersScreen({super.key, required this.id});

  /// Of the prescription.
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rx = ref.watch(papersProvider).where((rx) => rx.id == id).firstOrNull;
    if (rx != null) return _Start(rx);
    return GonePage(
      title: 'Set reminders',
      what: 'This prescription',
      back: 'See reminders',
      onBack: () => context.pushReplacement(Paths.reminders),
    );
  }
}

class _Start extends ConsumerStatefulWidget {
  const _Start(this.rx);

  final Prescription rx;

  @override
  ConsumerState<_Start> createState() => _StartState();
}

/// One digit that becomes a place in the ring. `part` is 0 in the morning, 1 at noon and 2 at
/// night, and `at` is its time in minutes after midnight.
typedef _Seat = ({String id, OnPaper item, int part, int at});

class _StartState extends ConsumerState<_Start> with SingleTickerProviderStateMixin {
  /// Id of the person on the paper, or null when nobody at home has that name.
  late final String? _named = whoIs(ref.read(meProvider), widget.rx.patientName);
  late String _who = _named ?? '';

  /// What is still without a reminder. It stays as it was when the page opened: once the
  /// reminders are there, nothing would be left to show.
  late List<OnPaper> _items = _open();

  /// What the person takes already. The new ones are drawn from the paper, also once they exist.
  late List<Reminder> _known = _taken();

  /// When the doses in the morning, at noon and at night are due, in minutes after midnight.
  late List<int> _times = _likely();

  /// [_times] the way the rules want them, all three different. One that no medicine uses moves
  /// aside for that, and no reminder is made of it.
  List<int> get _apartTimes {
    final used = {for (final s in _seats) s.part}, times = [..._times];
    for (var part = 0; part < 3; part++) {
      while (!used.contains(part) &&
          times.indexed.any((t) => t.$1 != part && t.$2 == times[part])) {
        times[part] = (times[part] + 1) % (24 * 60);
      }
    }
    return times;
  }

  final _digits = <String, List<GlobalKey>>{};
  final _ring = GlobalKey<DayRingState>();
  final _scroll = ScrollController();

  /// Runs while the digits leap, one after the other.
  late final _show = AnimationController(vsync: this)..addListener(_launchNext);
  List<_Seat> _waiting = const [];

  /// Digits in the air, and those that have landed.
  final _gone = <String>{}, _landed = <String>{};

  /// The reminders there are now, or null before and after an undo.
  List<String>? _made;

  /// Milliseconds between two digits.
  static const _apart = 130;

  List<OnPaper> _open() => ref.read(toRemindProvider((rxId: widget.rx.id, who: _who))).written;

  List<GlobalKey> _digitsOf(OnPaper item) =>
      _digits[item.product.id] ??= List.generate(3, (_) => GlobalKey());

  List<Reminder> _taken() => [
    ...ref.read(remindersProvider).where((r) => r.patientId == _who && r.active),
  ];

  /// When this person takes other medicines in the morning, at noon and at night, so that the
  /// phone does not ring twice.
  List<int> _likely() {
    int near(int usual, int from, int to) {
      final times = [
        for (final r in _known)
          for (final t in r.times)
            if (t >= from * 60 && t < to * 60) t,
      ]..sort((a, b) => (a - usual * 60).abs().compareTo((b - usual * 60).abs()));
      return times.firstOrNull ?? usual * 60;
    }

    return [near(8, 7, 10), near(13, 12, 15), near(21, 20, 23)];
  }

  /// The new places in the ring, the earliest first.
  List<_Seat> get _seats => [
    for (final item in _items)
      for (final (part, amount) in item.amounts.indexed)
        if (amount > 0) (id: '${item.product.id} $part', item: item, part: part, at: _times[part]),
  ]..sort((a, b) => a.at.compareTo(b.at));

  @override
  void dispose() {
    _show.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final ids = await ref
        .read(apiProvider)
        .startReminders(
          widget.rx.id,
          patientId: _who,
          times: _apartTimes,
          productIds: [for (final item in _items) item.product.id],
        );
    if (!mounted) return;
    setState(() => _made = ids);
    _fill().ignore();
  }

  Future<void> _fill() async {
    if (Motion.reduced(context)) {
      Haptics.success();
      return setState(() => _landed.addAll(_seats.map((s) => s.id)));
    }
    if (_scroll.hasClients && _scroll.offset > 0) {
      await _scroll.animateTo(0, duration: Motion.base, curve: Motion.travel);
      if (!mounted) return;
    }
    _waiting = _seats;
    _show
      ..duration = Duration(milliseconds: _apart * _waiting.length)
      ..forward(from: 0).ignore();
  }

  void _launchNext() {
    final passed = _show.value * _show.duration!.inMilliseconds, all = _seats.length;
    while (_waiting.isNotEmpty && passed >= (all - _waiting.length) * _apart) {
      final seat = _waiting.first;
      _waiting = _waiting.sublist(1);
      _leap(seat);
    }
  }

  void _leap(_Seat seat) {
    final box = _digitsOf(seat.item)[seat.part].currentContext?.findRenderObject();
    final p = seat.item.product, size = MediaQuery.sizeOf(context);
    Haptics.tick();
    setState(() => _gone.add(seat.id));
    DoseFlight.launch(
      context,
      from: box is RenderBox && box.attached
          ? box.localToGlobal(Offset.zero) & box.size
          : Rect.fromCenter(center: Offset(size.width / 2, size.height), width: 20, height: 28),
      to: () => _ring.currentState?.placeOf(seat.id) ?? (Offset(size.width / 2, -30), 0),
      thick: _ring.currentState?.thick ?? 20,
      amount: seat.item.amounts[seat.part],
      halves: (Color(p.colorA), Color(p.colorB)),
      onLand: () => _land(seat),
    );
  }

  void _land(_Seat seat) {
    if (!mounted || _made == null) return;
    setState(() {
      _landed.add(seat.id);
      _gone.remove(seat.id);
    });
    _landed.length == _seats.length ? Haptics.success() : Haptics.tap();
  }

  Future<void> _undo() async {
    final ids = _made;
    if (ids == null) return;
    _waiting = const [];
    setState(() {
      _made = null;
      _landed.clear();
      _gone.clear();
    });
    await attempt(context, () => ref.read(apiProvider).removeReminders(ids));
  }

  Future<void> _pick(int part) async {
    final picked = await pickMinute(context, _times[part]);
    if (picked == null || picked == _times[part] || !mounted) return;
    if (_seats.any((s) => s.part != part && s.at == picked)) {
      return Toast.show(context, '${minuteLabel(picked)} is already added', tone: Tone.warn);
    }
    Haptics.tick();
    setState(() => _times = [..._times]..[part] = picked);
  }

  void _choose(String who) => setState(() {
    _who = who;
    _items = _open();
    _known = _taken();
    _times = _likely();
  });

  /// Asks whether the phone may ring at all, if nobody has been asked yet, and then leaves. Any
  /// earlier the question would cover the ring.
  Future<void> _finish() async {
    await sayWhatIsNext(context, ref, first: true, next: null);
    if (!mounted || !isOnTop(context)) return;
    context.canPop() ? context.pop() : context.go(Paths.customerCare);
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider), made = _made != null;
    final who = me == null ? null : personOf(me, _who);
    if (_items.isEmpty) {
      return AppPage(
        title: 'Set reminders',
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              art: const Spot(SpotKind.reminders, size: 170),
              title: 'Reminders already set',
              body: 'For every medicine on this prescription',
              action: 'See reminders',
              onAction: () => context.pushReplacement(Paths.reminders),
            ),
          ),
        ],
      );
    }
    return AppPage(
      title: 'Set reminders',
      subtitle: who == null || who.isMe ? null : 'For ${givenNameOf(who.name)}',
      controller: _scroll,
      gap: 0,
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 10,
        children: [
          CapsuleButton(
            step: made,
            label: made ? 'Done' : startWords(_items.length),
            icon: made ? null : Icons.alarm_add_rounded,
            celebrate: false,
            onPressed: made ? _finish : _start,
          ),
          if (made)
            CapsuleButton(
              label: 'Undo',
              icon: Icons.undo_rounded,
              tone: ButtonTone.soft,
              onPressed: () => _undo().ignore(),
            ),
        ],
      ),
      children: [
        _day(context),
        if (_named == null)
          Unfold(
            child: made
                ? null
                : Ask(
                    'Patient',
                    child: PeopleChips(value: _who, onChanged: _choose),
                  ),
          ),
        const SizedBox(height: Gap.xl),
        const SectionTitle('Medicines'),
        const SizedBox(height: Gap.m),
        PanelGroup(
          children: [
            for (final item in _items)
              _Written(
                item,
                key: ValueKey(item.product.id),
                digits: DoseDigits(
                  item.amounts,
                  places: _digitsOf(item),
                  gone: {
                    for (var part = 0; part < 3; part++)
                      if (_gone.contains('${item.product.id} $part')) part,
                  },
                ),
              ),
          ],
        ),
      ],
    );
  }

  /// The ring of the day, and beside it the times until they are settled.
  Widget _day(BuildContext context) {
    final now = ref.watch(clockProvider)(), seats = _seats;
    final all = <(int, DaySeat)>[
      for (final r in _known)
        for (final at in r.dosesOn(dayOf(now)).map((at) => at.hour * 60 + at.minute))
          (at, (id: '${r.id} $at', halves: (Color(r.colorA), Color(r.colorB)), isSet: true)),
      for (final (:id, :item, part: _, :at) in seats)
        (
          at,
          (
            id: id,
            halves: (Color(item.product.colorA), Color(item.product.colorB)),
            isSet: _landed.contains(id),
          ),
        ),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final set = all.where((seat) => seat.$2.isSet).length;
    final parts = {for (final s in seats) s.part}.toList()..sort();
    // The times stay until every capsule has found its place.
    final first = _landed.length < seats.length ? null : _firstOf(_made ?? const [], now);
    return Panel(
      padding: const EdgeInsets.all(18),
      child: LayoutBuilder(
        builder: (context, box) {
          final beside = !context.largeLetters;
          final ring = DayRing(
            key: _ring,
            size: beside
                ? (box.maxWidth * 0.5).clamp(112, 200)
                : (MediaQuery.sizeOf(context).height * 0.24).clamp(124, 190),
            seats: [for (final (_, seat) in all) seat],
            words: '${count(set, 'dose')} a day',
            center: FittedBox(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RollingNumber(
                    value: set,
                    style: numberStyle(44, weight: FontWeight.w700),
                  ),
                  Text(set == 1 ? 'dose a day' : 'doses a day', style: context.text.bodySmall),
                ],
              ),
            ),
          );
          final words = Swap(
            alignment: beside ? Alignment.centerLeft : Alignment.center,
            child: first == null
                ? _Times(
                    [for (final part in parts) (part, _times[part])],
                    key: const ValueKey('times'),
                    onPick: _made == null ? _pick : null,
                  )
                : Text(
                    first,
                    key: const ValueKey('first'),
                    style: context.text.titleLarge,
                    textAlign: beside ? null : TextAlign.center,
                  ),
          );
          return beside
              ? Row(
                  children: [
                    ring,
                    const SizedBox(width: Gap.l),
                    Expanded(child: words),
                  ],
                )
              : Column(
                  children: [
                    ring,
                    const SizedBox(height: Gap.l),
                    words,
                  ],
                );
        },
      ),
    );
  }

  /// "First dose at 1 pm".
  String? _firstOf(List<String> ids, DateTime now) {
    final next = [
      for (final r in ref.watch(remindersProvider))
        if (ids.contains(r.id)) ?nextDue(r, now),
    ]..sort();
    return next.isEmpty ? null : 'First dose ${wholeTimes(whenWords(next.first, now))}';
  }
}

/// One medicine as it stands on the paper: its digits beside the name, and the same in words
/// below.
class _Written extends StatelessWidget {
  const _Written(this.item, {super.key, required this.digits});

  final OnPaper item;
  final DoseDigits digits;

  @override
  Widget build(BuildContext context) {
    final name = OneLine(item.product.name, style: context.text.titleMedium!);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: CareRow.side, vertical: 12),
      child: Row(
        spacing: 14,
        children: [
          if (!context.largeLetters) MedicineArt.product(item.product, size: 48),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (context.largeLetters) ...[
                  name,
                  digits,
                ] else
                  Row(
                    spacing: Gap.m,
                    children: [
                      Expanded(child: name),
                      digits,
                    ],
                  ),
                InParts(item.words, style: context.text.bodySmall!),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The times of the day that the paper speaks of, each with its hour. A tap changes it for all
/// medicines at once.
class _Times extends StatelessWidget {
  const _Times(this.times, {super.key, required this.onPick});

  final List<(int part, int at)> times;

  /// Null once they are settled.
  final ValueChanged<int>? onPick;

  static const _names = ['Morning', 'Noon', 'Night'];
  static const _parts = [DayPart.morning, DayPart.afternoon, DayPart.night];

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: Gap.s,
    children: [for (final (part, at) in times) _chip(context, part, at)],
  );

  Widget _chip(BuildContext context, int part, int at) {
    final pal = context.pal, onPick = this.onPick;
    return Pressable(
      onTap: onPick == null ? null : () => onPick(part),
      label: '${_names[part]}, ${minuteLabel(at)}',
      hint: onPick == null ? null : 'Changes the time',
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(color: pal.soft, borderRadius: Corner.large),
        child: Row(
          spacing: 10,
          children: [
            SkyMark(_parts[part], color: pal.onSoft),
            // On a small phone there is little room beside the ring.
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_names[part], style: context.text.bodySmall!.copyWith(color: pal.onSoft)),
                    Text(minuteLabel(at), style: numberStyle(16, color: pal.onSoft)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
