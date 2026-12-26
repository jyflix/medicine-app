import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/button_row.dart';
import '../../common/every_minute.dart';
import '../../common/tube_steps.dart';
import '../../staff/people_views.dart';
import '../../staff/when_seen.dart';
import '../admin_paths.dart';
import '../manage/hours_strip.dart';
import '../manage/pin_map.dart';
import '../manage/settings_draft.dart' show SettingsGroup;
import '../manage/shop_place.dart';
import 'bill_head.dart';
import 'first_steps.dart';
import 'joining.dart';
import 'pulse_map.dart' show MapHero;

/// The overview before the first order. There are no figures yet, so it says what is left to do
/// until customers can order: one small step after the other. Each ticks itself off, the tube
/// runs down to the next one, and that opens.
class FirstDays extends ConsumerStatefulWidget {
  const FirstDays({super.key});

  @override
  ConsumerState<FirstDays> createState() => _FirstDaysState();
}

class _FirstDaysState extends ConsumerState<FirstDays> {
  final _map = GlobalKey<PinMapState>(), _shutter = GlobalKey();

  /// The place that was chosen last, in case somebody has to look up the address first.
  GeoPoint? _spot;

  /// The step somebody opened or closed by hand, until another one is due.
  ({FirstStep? due, FirstStep? open})? _chosen;

  /// Runs while the shutter goes up. That is worth a look, so its step stays open that long.
  Timer? _opening;

  @override
  void dispose() {
    _opening?.cancel();
    super.dispose();
  }

  /// Where the shop stands and how that is written, which go together on every bill.
  Future<void> _place() async {
    final to = await pickShopPlace(context, ref.read(shopProvider).copyWith(at: _spot));
    if (to == null || !mounted) return;
    _spot = to;
    var address = ref.read(shopProvider).addressLine;
    if (address.isEmpty) address = await askShopAddress(context) ?? '';
    if (address.isEmpty || !mounted) return;
    // Others may have changed something in the meantime.
    final next = ref.read(shopProvider).copyWith(at: to, addressLine: address);
    await attempt(context, () => ref.read(apiProvider).saveSettings(next));
  }

  void _settings(SettingsGroup group) => _push(AdminPaths.settings(group));

  void _push(String path) => context.push<void>(path).ignore();

  void _hire(Role role, FirstSteps steps) {
    if (steps.asking[role]!.firstOrNull case final who?) return _push(Paths.adminPerson(who.id));
    // The form begins with the kind of people that were looked at last.
    ref
        .read(peopleViewProvider.notifier)
        .show(role == Role.rider ? PeopleView.riders : PeopleView.staff);
    _push(Paths.newStaff);
  }

  Future<void> _roll(bool open) async {
    if (open) setState(() => _opening = Timer(const Duration(milliseconds: 1900), _opened));
    try {
      await ref.read(apiProvider).setShopOpen(open);
    } on Object {
      _opening?.cancel();
      rethrow;
    }
    if (open && mounted) PillBurst.play(_shutter.currentContext ?? context);
  }

  /// Goes back to the top, where the first order is going to be.
  void _opened() {
    setState(() {});
    final page = Scrollable.maybeOf(_shutter.currentContext ?? context)?.position;
    if (ref.read(firstStepsProvider).next == null && page != null) {
      Motion.reduced(context)
          ? page.jumpTo(0)
          : page.animateTo(0, duration: Motion.slow, curve: Motion.travel).ignore();
    }
    // Orders can come in from now on, so this is the moment to ask.
    unawaited(askForAlerts(context, AlertTopic.work));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(shopProvider.select((s) => s.at), (_, at) => _map.currentState?.flyTo(at));
    final shop = ref.watch(shopProvider), me = ref.watch(meProvider);
    final steps = ref.watch(firstStepsProvider), height = MapHero.heightOn(context);
    return AppPage(
      title: 'Welcome',
      subtitle: steps.words,
      actions: [
        RoundButton(
          icon: Icons.notifications_none_rounded,
          label: 'Notices',
          badge: ref.watch(unreadNoticesProvider),
          onTap: () => _push(Paths.notices),
        ),
      ],
      hero: MapHero(
        height: height,
        map: SizedBox(
          height: height,
          // It is only looked at. A finger on it scrolls the page.
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: PinMap(
                key: _map,
                start: shop.onTheMap ? shop.at : null,
                radiusKm: shop.radiusKm,
                onMoved: (_) {},
                padding: const EdgeInsets.only(bottom: MapHero.lip),
              ),
            ),
          ),
        ),
        // What was done on another page is ticked off in front of somebody's eyes.
        child: WhenSeen(value: steps, builder: (_, steps) => _road(steps)),
      ),
      children: [
        // What a new pharmacy calls its first account.
        if (me?.name == 'Admin')
          PanelGroup(
            children: [
              PanelRow(
                icon: Icons.badge_outlined,
                title: 'Add your own name',
                subtitle: 'For now everybody knows you as Admin',
                onTap: () => _push(Paths.profile),
              ),
            ],
          ),
      ],
    );
  }

  Widget _road(FirstSteps steps) {
    final due = steps.next, chosen = _chosen, rolls = _opening?.isActive ?? false;
    final open = rolls
        ? FirstStep.open
        : chosen != null && chosen.due == due
        ? chosen.open
        : due;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Unfold(child: due == null && !rolls ? const _Ready() : null),
        for (final (i, step) in FirstStep.values.indexed)
          Arrive(
            index: i,
            child: TweenAnimationBuilder(
              tween: Tween<double>(end: steps.has(step) ? 1 : 0),
              duration: Motion.reduced(context) ? Duration.zero : Motion.slow,
              curve: Motion.travel,
              builder: (context, fill, _) => TubeStep(
                mark: _Mark(done: steps.has(step), due: step == due),
                title: steps.titleOf(step),
                body: open == step ? '' : steps.noteOf(step),
                fill: fill,
                last: step == FirstStep.values.last,
                ahead: !steps.has(step) && step != open,
                open: step == open,
                onTap: () => setState(() => _chosen = (due: due, open: open == step ? null : step)),
                child: Panel(child: _todo(step, steps)),
              ),
            ),
          ),
      ],
    );
  }

  Widget _todo(FirstStep step, FirstSteps steps) {
    final shop = steps.shop, done = steps.has(step);
    CapsuleButton main(String label, VoidCallback onTap, {IconData? icon}) => CapsuleButton(
      label: label,
      icon: icon,
      tone: done ? ButtonTone.soft : ButtonTone.primary,
      celebrate: false,
      onPressed: onTap,
    );
    CapsuleButton other(String label, VoidCallback onTap) =>
        CapsuleButton(label: label, tone: ButtonTone.soft, celebrate: false, onPressed: onTap);
    void settle() => ref.read(settledStepsProvider.notifier).add(step.name);

    return switch (step) {
      FirstStep.place => _Todo(
        'Customers see whether you deliver to them, and riders start from there.',
        button: main(
          done ? 'Move it' : 'Put it on the map',
          () => _place().ignore(),
          icon: done ? null : Icons.add_location_alt_rounded,
        ),
      ),
      FirstStep.details => _Todo(
        'This stands on every bill.',
        above: BillHead(shop),
        button: done
            ? main('Change it', () => _settings(SettingsGroup.shop))
            : ButtonRow(
                least: 230,
                buttons: [
                  (1, other('Not now', settle)),
                  (1, main('Fill it in', () => _settings(SettingsGroup.shop))),
                ],
              ),
      ),
      FirstStep.hours => _Todo(
        'When you are closed, customers can still order for later.',
        above: HoursStrip(shop: shop, now: ref.watch(minuteProvider)),
        button: done
            ? main('Change it', () => _settings(SettingsGroup.hours))
            : ButtonRow(
                least: 230,
                buttons: [
                  (1, other('Change it', () => _settings(SettingsGroup.hours))),
                  (1, main('Yes', settle)),
                ],
              ),
      ),
      FirstStep.medicines => _Todo(
        steps.products > steps.sellable
            ? 'What has no pack yet cannot be ordered.'
            : done
            ? 'The more you add, the more people find.'
            : 'Begin with what people ask for most. You can always add more.',
        above: done ? null : const Center(child: Spot(SpotKind.stock, size: 120)),
        button: steps.products > steps.sellable
            ? main('Go to the stock', () => _push(Paths.shopStock))
            : main('Add a medicine', () => _push(Paths.newProduct), icon: Icons.add_rounded),
      ),
      FirstStep.pharmacist => _hiring(
        step,
        steps,
        Role.shopkeeper,
        'They accept orders, check prescriptions and pack.',
        add: main,
        myself: done ? null : other('I do it myself', settle),
      ),
      FirstStep.rider => _hiring(
        step,
        steps,
        Role.rider,
        'They see the next stop, the way there and what to collect.',
        add: main,
      ),
      FirstStep.open => _Todo(
        shop.open
            ? 'Pull the shutter down whenever you need a break.'
            : steps.has(FirstStep.place) && steps.has(FirstStep.medicines)
            ? 'Pull the shutter up, and customers can order.'
            : 'Pull the shutter up when you are ready. Nobody can order before the shop is on the '
                  'map and has something to sell.',
        above: ShopShutter(
          key: _shutter,
          open: shop.open,
          name: shop.name,
          height: 170,
          onChanged: _roll,
        ),
      ),
    };
  }

  Widget _hiring(
    FirstStep step,
    FirstSteps steps,
    Role role,
    String work, {
    required CapsuleButton Function(String label, VoidCallback onTap) add,
    Widget? myself,
  }) {
    final asking = steps.asking[role]!.firstOrNull;
    final button = add(
      asking != null
          ? 'Meet ${asking.firstName}'
          : steps.has(step)
          ? 'Add another'
          : 'Add one',
      () => _hire(role, steps),
    );
    return _Todo(
      asking == null ? work : '${asking.firstName} would like to join. $work',
      beside: RoleEmblem(role, size: 76),
      button: myself == null ? button : ButtonRow(least: 262, buttons: [(4, myself), (3, button)]),
    );
  }
}

/// The sign of a step. A tick pops in where the ring was.
class _Mark extends StatelessWidget {
  const _Mark({required this.done, required this.due});

  final bool done, due;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      if (!done) StepMark(due ? Icons.arrow_forward_rounded : null, waits: due),
      Springy(
        target: done ? 1 : 0,
        spring: Motion.bouncy,
        builder: (context, t, child) =>
            t <= 0 ? const SizedBox.shrink() : Transform.scale(scale: t, child: child),
        child: const StepMark(Icons.check_rounded),
      ),
    ],
  );
}

/// What there is to do in a step: a small picture, a sentence and a button.
class _Todo extends StatelessWidget {
  const _Todo(this.words, {this.above, this.beside, this.button});

  final String words;
  final Widget? above, beside, button;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: Gap.m,
    children: [
      ?above,
      Row(
        spacing: Gap.m,
        children: [
          Expanded(child: Text(words)),
          if (context.roomy) ?beside,
        ],
      ),
      ?button,
    ],
  );
}

/// Everything is done, and nobody has ordered yet.
class _Ready extends ConsumerWidget {
  const _Ready();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(shopProvider.select((s) => s.name)), way = ref.watch(wayInProvider);
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('The first order drops in here', style: context.text.headlineSmall),
          const SizedBox(height: Gap.xs),
          const Text('Until then, let people know that you bring medicines to the door.'),
          const SizedBox(height: Gap.l),
          Builder(
            builder: (context) => CapsuleButton(
              label: 'Tell your customers',
              icon: Icons.ios_share_rounded,
              celebrate: false,
              onPressed: () => Share.text(
                context,
                [
                  '$shop brings medicines to your door now.',
                  way ?? 'Look for us in the app.',
                ].join('\n\n'),
                subject: shop,
              ).ignore(),
            ),
          ),
        ],
      ),
    );
  }
}
