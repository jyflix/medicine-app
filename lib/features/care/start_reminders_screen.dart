import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/doses.dart';
import '../common/form_parts.dart';
import '../common/pickers.dart';
import 'widgets/care_row.dart';
import 'widgets/day_ring.dart';
import 'widgets/dose_digits.dart';
import 'widgets/letters.dart';

/// What stands on a paper about one medicine: how much in the morning, at noon and at night, and
/// the same in words.
typedef OnPaper = ({Product product, List<double> amounts, String words});

/// Turns what the doctor wrote into reminders, all of them with one tap.
///
/// It is a copy of the paper. The digits a doctor writes, 1-0-1, leap up as capsules and drop into
/// the ring of the day.
class StartReminders extends ConsumerStatefulWidget {
  const StartReminders({
    super.key,
    required this.items,
    required this.who,
    required this.onStart,
    required this.onUndo,
  });

  /// At least one, and none that has a reminder already.
  final List<OnPaper> items;

  /// Id of the person who takes them. Empty for the account holder.
  final String who;

  /// Makes the reminders with these three times and gives their ids.
  final Future<List<String>> Function(List<int> times) onStart;
  final Future<void> Function(List<String> ids) onUndo;

  @override
  ConsumerState<StartReminders> createState() => _StartRemindersState();
}

/// One digit that becomes a place in the ring.
typedef _Seat = ({String id, OnPaper item, int part, int at});

class _StartRemindersState extends ConsumerState<StartReminders>
    with SingleTickerProviderStateMixin {
  /// What the person takes already. The new ones are drawn from the paper, also once they exist.
  late final List<Reminder> _known = [
    ...ref.read(remindersProvider).where((r) => r.patientId == widget.who && r.active),
  ];
  late List<int> _times = _likely();
  late final _digits = {
    for (final item in widget.items) item.product.id: List.generate(3, (_) => GlobalKey()),
  };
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
    for (final item in widget.items)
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
    final ids = await widget.onStart(_times);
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
    final box = _digits[seat.item.product.id]![seat.part].currentContext?.findRenderObject();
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
    await attempt(context, () => widget.onUndo(ids));
  }

  Future<void> _pick(int part) async {
    final picked = await pickMinute(context, _times[part]);
    if (picked == null || picked == _times[part] || !mounted) return;
    if (_seats.any((s) => s.part != part && s.at == picked)) {
      return Toast.show(context, '${minuteLabel(picked)} is there already.', tone: Tone.warn);
    }
    Haptics.tick();
    setState(() => _times = [..._times]..[part] = picked);
  }

  /// The phone may have to be asked first. Until now that would have covered the ring.
  Future<void> _finish() async {
    await sayWhatIsNext(context, ref, first: true, next: null);
    if (mounted) context.canPop() ? context.pop() : context.go(Paths.customerCare);
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider), made = _made != null;
    final who = me == null ? null : personOf(me, widget.who);
    final longest = CareRow.longestWord(widget.items.map((i) => i.product.name));
    return AppPage(
      title: who == null || who.isMe ? 'Your reminders' : 'Reminders for ${firstWord(who.name)}',
      controller: _scroll,
      gap: 0,
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CapsuleButton(
            step: made,
            label: made ? 'Done' : 'Start ${count(widget.items.length, 'reminder')}',
            icon: made ? null : Icons.alarm_add_rounded,
            celebrate: false,
            onPressed: made ? _finish : _start,
          ),
          if (made) RemoveRow('Undo', onTap: () => _undo().ignore()),
        ],
      ),
      children: [
        _day(context),
        const SizedBox(height: Gap.xl),
        const SectionTitle('As on your prescription'),
        const SizedBox(height: Gap.m),
        PanelGroup(
          children: [
            for (final item in widget.items)
              CareRow(
                key: ValueKey(item.product.id),
                picture: MedicineArt.product(item.product, size: 44),
                alike: longest,
                title: item.product.name,
                subtitle: item.words,
                room: MediaQuery.textScalerOf(context).scale(DoseDigits.wide),
                control: DoseDigits(
                  item.amounts,
                  places: _digits[item.product.id]!,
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
          final beside = box.maxWidth >= 270 && !context.largeLetters;
          final ring = DayRing(
            key: _ring,
            size: beside
                ? (box.maxWidth * 0.5).clamp(136, 200)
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
                    across: !beside && !context.largeLetters,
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
                    const SizedBox(width: 18),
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

  /// "The first one is at 1 pm."
  String? _firstOf(List<String> ids, DateTime now) {
    final next = [
      for (final r in ref.watch(remindersProvider))
        if (ids.contains(r.id)) ?nextDue(r, now),
    ]..sort();
    return next.isEmpty ? null : 'The first one is ${wholeTimes(whenWords(next.first, now))}.';
  }
}

/// The times of the day that the paper speaks of, each with its hour. A tap changes it for all
/// medicines at once.
class _Times extends StatelessWidget {
  const _Times(this.times, {super.key, required this.across, required this.onPick});

  final List<(int part, int at)> times;

  /// Side by side, where the ring is above them.
  final bool across;

  /// Null once they are settled.
  final ValueChanged<int>? onPick;

  static const _names = ['Morning', 'Noon', 'Night'];
  static const _icons = [Icons.wb_twilight_rounded, Icons.wb_sunny_rounded, Icons.nightlight_round];

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, large = context.largeLetters, onPick = this.onPick;
    Widget chip(int part, int at) {
      final name = Text(_names[part], style: context.text.bodySmall!.copyWith(color: pal.onSoft));
      final time = Text(
        wholeTimes(minuteLabel(at)),
        style: numberStyle(16, weight: FontWeight.w700, color: pal.onSoft),
      );
      return Pressable(
        onTap: onPick == null ? null : () => onPick(part),
        label: '${_names[part]}, ${minuteLabel(at)}',
        hint: onPick == null ? null : 'Changes the time',
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: EdgeInsets.symmetric(horizontal: across ? 6 : 14, vertical: 7),
          alignment: across ? Alignment.center : Alignment.centerLeft,
          decoration: BoxDecoration(color: pal.soft, borderRadius: Corner.large),
          child: across
              ? FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(children: [name, time]),
                )
              : large
              ? Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  children: [name, time],
                )
              : Row(
                  spacing: 12,
                  children: [
                    Icon(_icons[part], size: 21, color: pal.onSoft),
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [name, time]),
                  ],
                ),
        ),
      );
    }

    return Flex(
      direction: across ? Axis.horizontal : Axis.vertical,
      crossAxisAlignment: across ? CrossAxisAlignment.center : CrossAxisAlignment.stretch,
      spacing: Gap.s,
      children: [
        for (final (part, at) in times)
          if (across) Expanded(child: chip(part, at)) else chip(part, at),
      ],
    );
  }
}
