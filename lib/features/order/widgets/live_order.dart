import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/layout.dart';
import '../../common/order_words.dart';
import 'help_sheet.dart';
import 'order_again.dart';
import 'order_sections.dart';

/// An order on its way: the map with the rider on it, and over it a sheet that says where
/// things are. Pull it up for everything else.
///
/// It stays the frame when the order ends while somebody is looking, so that the end is
/// something that happens and not another page.
class LiveOrder extends ConsumerStatefulWidget {
  const LiveOrder(this.order, {super.key});

  final Order order;

  @override
  ConsumerState<LiveOrder> createState() => _LiveOrderState();
}

class _LiveOrderState extends ConsumerState<LiveOrder> with SingleTickerProviderStateMixin {
  /// How far the sheet lies over the picture.
  static const _lap = 28.0;

  /// The picture goes on this far below the sheet, for when that is pulled down.
  static const _spare = 60.0;

  /// Moments of the scene at the door: the box is open and the bag looks out, and the bag
  /// has landed on the step.
  static const _boxOpen = 0.15, _bagDown = 0.66;

  final _scroll = ScrollController();
  late final _door = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3600),
    value: widget.order.status == OrderStatus.arrived ? _boxOpen : 0,
  )..addListener(_onDoor);
  bool _cheered = false;

  @override
  void didUpdateWidget(LiveOrder old) {
    super.didUpdateWidget(old);
    final status = widget.order.status;
    if (status == old.order.status) return;
    status.isFailed
        ? Haptics.error()
        : status.index >= OrderStatus.arrived.index
        ? Haptics.success()
        : Haptics.snap();
    // Nothing may move while the page is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _follow(widget.order.status);
    });
  }

  @override
  void dispose() {
    _door.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Moves along to where the order is now.
  void _follow(OrderStatus status) {
    final still = Motion.reduced(context);
    if (status == OrderStatus.arrived || status == OrderStatus.delivered) {
      final to = status == OrderStatus.arrived ? _boxOpen : 1.0;
      still ? _door.value = to : _door.animateTo(to).ignore();
    }
    // News that asks for something must not wait below the fold.
    if (status.index >= OrderStatus.arrived.index && _scroll.hasClients && _scroll.offset > 0) {
      still
          ? _scroll.jumpTo(0)
          : _scroll.animateTo(0, duration: Motion.slow, curve: Motion.travel).ignore();
    }
  }

  void _onDoor() {
    if (_cheered || widget.order.status != OrderStatus.delivered || _door.value < _bagDown) return;
    _cheered = true;
    final size = MediaQuery.sizeOf(context);
    PillBurst.play(context, from: Offset(size.width * 0.62, _stage(OrderStatus.delivered) * 0.7));
  }

  /// How much of the screen the picture gets.
  double _stage(OrderStatus status) {
    final size = MediaQuery.sizeOf(context), top = MediaQuery.paddingOf(context).top;
    if (status.isFailed) return top + 60 + _lap;
    if (status == OrderStatus.arrived || status == OrderStatus.delivered) {
      return top * 0.5 + math.min(math.min(size.width * 0.67, 320), size.height * 0.5) + 8;
    }
    return math.max(size.height * (context.roomy ? 0.46 : 0.36), 220);
  }

  void _back() =>
      Navigator.canPop(context) ? Navigator.pop(context) : context.go(Paths.customerOrders);

  @override
  Widget build(BuildContext context) {
    final order = widget.order, pal = context.pal, status = order.status;
    final stage = _stage(status);
    final barHeight = MediaQuery.paddingOf(context).top + 60;
    final picture = _picture(order, stage);
    final sheet = _Sheet(order);
    return Scaffold(
      backgroundColor: pal.bg,
      body: LayoutBuilder(
        builder: (context, box) => Springy(
          target: stage,
          builder: (context, height, _) => Stack(
            children: [
              AnimatedBuilder(
                animation: _scroll,
                // It slides away slower than the sheet comes up, as if further off.
                builder: (context, child) => Positioned(
                  top: _scroll.hasClients ? math.min(0, -0.3 * _scroll.offset) : 0,
                  left: 0,
                  right: 0,
                  height: _stage(OrderStatus.placed) + _spare,
                  child: child!,
                ),
                child: picture,
              ),
              CustomScrollView(
                controller: _scroll,
                // What happens above the sheet belongs to the map.
                hitTestBehavior: HitTestBehavior.deferToChild,
                slivers: [
                  SliverToBoxAdapter(child: SizedBox(height: height - _lap)),
                  SliverToBoxAdapter(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: box.maxHeight - height + _lap),
                      child: sheet,
                    ),
                  ),
                ],
              ),
              _Bar(
                scroll: _scroll,
                rest: height - _lap - barHeight,
                order: order,
                onBack: _back,
                onHelp: () => askForHelp(context, order).ignore(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _picture(Order order, double stage) {
    final status = order.status;
    return AnimatedSwitcher(
      duration: Motion.slow,
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [...previous, ?current]),
      child: switch (status) {
        OrderStatus.arrived || OrderStatus.delivered => Align(
          key: const ValueKey('door'),
          alignment: Alignment.topCenter,
          child: AnimatedBuilder(
            animation: _door,
            // The road ends just above the edge of the sheet, so the scooter stands on it.
            builder: (context, _) => ArrivalScene(t: _door.value, height: stage - _lap + 20),
          ),
        ),
        _ when status.isFailed || order.address == null => const SizedBox.shrink(
          key: ValueKey('none'),
        ),
        _ => LiveMap(
          key: const ValueKey('map'),
          shop: ref.watch(shopProvider).at,
          home: order.address!.at,
          path: order.path,
          rider: order.riderAt,
          heading: order.riderHeading,
          padding: EdgeInsets.only(
            top: MediaQuery.paddingOf(context).top + 56,
            bottom: _lap + _spare,
          ),
        ),
      },
    );
  }
}

/// Everything about the order, the news first.
class _Sheet extends ConsumerWidget {
  const _Sheet(this.order);

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal, status = order.status;
    final me = ref.watch(sessionProvider)?.userId ?? '';
    final shop = ref.watch(shopProvider);
    final rx = ref.row(Col.prescriptions, order.prescriptionId);
    final now = ref.watch(clockProvider)();
    final arrived = status == OrderStatus.delivered;
    final code = status == OrderStatus.pickedUp || status == OrderStatus.arrived
        ? order.deliveryCode
        : null;
    final timeline = Panel(
      child: OrderTimeline(order: order, me: me, now: now),
    );
    return LayoutBuilder(
      builder: (context, box) => DecoratedBox(
        decoration: BoxDecoration(
          color: pal.bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(Corner.l)),
          boxShadow: pal.lift,
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: pageInset(box.maxWidth)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 10),
              Center(
                child: Container(
                  width: 40,
                  height: 5,
                  decoration: ShapeDecoration(
                    shape: const StadiumBorder(),
                    // There is nothing above it to pull it over any more.
                    color: status.isFailed ? pal.bg : pal.line,
                  ),
                ),
              ),
              const SizedBox(height: Gap.l),
              Ticking(
                builder: (context, now) => StoryHeadline(
                  storyOf(order, now: now, me: me, rx: rx),
                  style: context.text.headlineLarge!,
                ),
              ),
              const SizedBox(height: Gap.l),
              Part(
                status == OrderStatus.placed && order.needsRx && rx?.status == RxStatus.rejected
                    ? AnotherRx(order: order, rx: rx!)
                    : null,
              ),
              Part(
                status.isOpen ? OrderTrack(status: status, ride: rideShare(order, shop.at)) : null,
              ),
              Part(
                code == null
                    ? null
                    : CodeBlister(
                        code: code,
                        caption: context.roomy ? 'Give this code to the rider' : 'For the rider',
                        startOpen: status == OrderStatus.arrived,
                      ),
              ),
              Part(arrived ? HowWasIt(order) : null),
              Part(status.isOpen ? AtTheDoor(order) : orderEnding(context, order)),
              Part(status.isOpen ? timeline : null),
              InTheBag(order),
              const SizedBox(height: Gap.l),
              Part(orderFacts(context, ref, order)),
              OrderBill(order),
              const SizedBox(height: Gap.l),
              OrderActions(order),
              const SizedBox(height: Gap.l),
              // How it went matters less once it is there.
              Part(status.isOpen ? null : timeline),
              Part(
                status.isOpen
                    ? null
                    : CapsuleButton(
                        label: 'Order again',
                        tone: ButtonTone.soft,
                        onPressed: () => orderAgain(context, ref, order),
                      ),
              ),
              SizedBox(height: MediaQuery.paddingOf(context).bottom + Gap.s),
            ],
          ),
        ),
      ),
    );
  }
}

/// Floats over the map. Turns into a solid bar with the news in it once the sheet gets there.
class _Bar extends ConsumerWidget {
  const _Bar({
    required this.scroll,
    required this.rest,
    required this.order,
    required this.onBack,
    required this.onHelp,
  });

  final ScrollController scroll;

  /// How far the sheet can go up before it meets the bar.
  final double rest;
  final Order order;
  final VoidCallback onBack;
  final VoidCallback onHelp;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal, top = MediaQuery.paddingOf(context).top;
    final me = ref.watch(sessionProvider)?.userId ?? '';
    final rx = ref.row(Col.prescriptions, order.prescriptionId);
    final words = ExcludeSemantics(
      child: Ticking(
        builder: (context, now) => FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            storyOf(order, now: now, me: me, rx: rx).headline,
            textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4),
            style: context.text.titleMedium,
          ),
        ),
      ),
    );
    // At the door there is nothing in the way of the picture. Help is also further down.
    final atDoor = const {OrderStatus.arrived, OrderStatus.delivered}.contains(order.status);
    return AnimatedBuilder(
      animation: scroll,
      builder: (context, words) {
        final under = (scroll.hasClients ? scroll.offset : 0.0) - rest;
        final t = (under / 24).clamp(0.0, 1.0);
        // Once the headline itself has gone under it.
        final news = ((under - 52) / 20).clamp(0.0, 1.0);
        return SizedBox(
          height: top + 60,
          child: Stack(
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: pal.bg.withValues(alpha: t),
                      border: Border(
                        bottom: BorderSide(color: pal.line.withValues(alpha: t)),
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(12, top + 6, 12, 6),
                child: Row(
                  spacing: 12,
                  children: [
                    RoundButton(icon: Icons.arrow_back_rounded, label: 'Back', onTap: onBack),
                    Expanded(
                      child: IgnorePointer(
                        child: Opacity(opacity: news, child: words),
                      ),
                    ),
                    Swap(
                      child: atDoor
                          ? const SizedBox.square(dimension: 44)
                          : RoundButton(
                              icon: Icons.help_outline_rounded,
                              label: 'Get help',
                              onTap: onHelp,
                            ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
      child: words,
    );
  }
}
