import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/help_sheet.dart';
import '../../common/layout.dart';
import '../../common/order_words.dart';
import 'order_again.dart';
import 'order_sections.dart';
import 'other_pack.dart';
import 'through_the_pin.dart';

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

class _LiveOrderState extends ConsumerState<LiveOrder> with TickerProviderStateMixin {
  /// How far the sheet lies over the picture.
  static const _lap = 28.0;

  /// The picture goes on this far below the sheet, for when that is pulled down.
  static const _spare = 60.0;

  /// More street behind the rider, or the bag would fly behind the button in that corner.
  static const _behind = 28.0;

  final _scroll = ScrollController();
  final _place = GlobalKey(), _home = GlobalKey();

  /// The rider's way to the door, for somebody who is looking when they get there. Anybody else
  /// finds them there.
  late final _enter = AnimationController(
    vsync: this,
    duration: ArrivalScene.way,
    value: _isThere ? 1 : 0,
  )..addListener(_onEnter);

  /// The handover, see [ArrivalScene.t].
  late final _door = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
    value: _isThere ? ArrivalScene.boxOpen : 0,
  )..addListener(_onDoor);

  /// Whether the scooter stands at the door, and whether the bag is on the step. The sheet waits
  /// for both, or it would tell the end before the picture does.
  late bool _isThere = _isAtDoor(widget.order.status), _hasLanded = false;

  /// Where on the picture the door opens. Null until the rider gets there.
  Offset? _pin;

  /// Whoever has handed it over cannot be called any more, but stays on the page until the bag
  /// has landed.
  Contact? _rider;

  static bool _isAtDoor(OrderStatus status) =>
      status == OrderStatus.arrived || status == OrderStatus.delivered;

  @override
  void initState() {
    super.initState();
    _rider = widget.order.rider;
  }

  @override
  void didUpdateWidget(LiveOrder old) {
    super.didUpdateWidget(old);
    final Order(:status, :rider) = widget.order;
    if (status.isOpen) _rider = rider;
    if (status == old.order.status) return;
    // At the door it is felt at the moment it is seen.
    if (!_isAtDoor(status)) status.isFailed ? Haptics.error() : Haptics.snap();
    // Nothing may move while the page is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _follow(widget.order.status).ignore();
    });
  }

  @override
  void dispose() {
    _enter.dispose();
    _door.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Moves along to where the order is now.
  Future<void> _follow(OrderStatus status) async {
    final still = Motion.reduced(context);
    // News that asks for something must not wait below the fold.
    if (status.index >= OrderStatus.arrived.index && _scroll.hasClients && _scroll.offset > 0) {
      still
          ? _scroll.jumpTo(0)
          : _scroll.animateTo(0, duration: Motion.slow, curve: Motion.travel).ignore();
    }
    if (!_isAtDoor(status)) return;
    final to = status == OrderStatus.arrived ? ArrivalScene.boxOpen : 1.0;
    if (still) {
      if (!_isThere && status == OrderStatus.arrived) _stop();
      _door.value = to;
      _enter.animateTo(1, duration: Motion.quick).ignore();
      return;
    }
    if (_enter.value == 0) setState(() => _pin = _pinAt());
    // Nothing leaves the box before the rider has stopped.
    if (_enter.value < 1) await _enter.forward();
    // They may have handed it over in the meantime, and then the door is on its way already.
    if (mounted && widget.order.status == status) _door.animateTo(to).ignore();
  }

  /// The middle of the home pin on the picture. Null when that is out of sight.
  Offset? _pinAt() {
    final pin = _home.currentContext?.findRenderObject();
    final place = _place.currentContext?.findRenderObject();
    if (pin is! RenderBox || !pin.hasSize || place is! RenderBox) return null;
    final at = pin.localToGlobal(MapPin.headOf(pin.size), ancestor: place);
    return (Offset.zero & place.size).contains(at) ? at : null;
  }

  void _onEnter() {
    if (!_isThere && _enter.value >= ArrivalScene.footDown) _stop();
  }

  /// The rider has a foot on the ground.
  void _stop() {
    Haptics.success();
    setState(() => _isThere = true);
  }

  void _onDoor() {
    final status = widget.order.status;
    if (_hasLanded || status != OrderStatus.delivered || _door.value < ArrivalScene.bagDown) return;
    Haptics.success();
    setState(() => _isThere = _hasLanded = true);
    if (_place.currentContext?.findRenderObject() case final RenderBox place?) {
      final scene = Size(place.size.width, _sceneHeight(status));
      final step = ArrivalScene.landing(scene, behind: _behind);
      PillBurst.play(context, from: place.localToGlobal(step));
    }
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

  /// The road ends just above the edge of the sheet, so the scooter stands on it.
  double _sceneHeight(OrderStatus status) => _stage(status) - _lap + 20;

  void _back() =>
      Navigator.canPop(context) ? Navigator.pop(context) : context.go(Paths.customerOrders);

  @override
  Widget build(BuildContext context) {
    final order = widget.order, pal = context.pal, status = order.status;
    final stage = _stage(status);
    final barHeight = MediaQuery.paddingOf(context).top + 60;
    final picture = _picture(order);
    final sheet = _Sheet(
      status.isOpen || _hasLanded ? order : order.copyWith(rider: () => _rider),
      isThere: _isThere,
      hasLanded: _hasLanded,
    );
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
              const Positioned.fill(child: ButtonGround()),
              _Bar(
                scroll: _scroll,
                rest: height - _lap - barHeight,
                order: order,
                onBack: _back,
                onHelp: () => askForHelp(context, order: order).ignore(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _picture(Order order) {
    final status = order.status, isAtDoor = _isAtDoor(status);
    return AnimatedSwitcher(
      duration: Motion.slow,
      layoutBuilder: (current, previous) =>
          Stack(key: _place, fit: StackFit.expand, children: [...previous, ?current]),
      child: status.isFailed || (order.address == null && !isAtDoor)
          ? const SizedBox.shrink()
          : ThroughThePin(
              enter: _enter,
              pin: _pin,
              map: LiveMap(
                shop: ref.watch(shopProvider).at,
                home: order.address?.at,
                homeKey: _home,
                path: order.path,
                rider: order.riderAt,
                heading: order.riderHeading,
                padding: EdgeInsets.only(
                  top: MediaQuery.paddingOf(context).top + 56,
                  bottom: _lap + _spare,
                ),
              ),
              door: isAtDoor ? _atTheDoor(_sceneHeight(status)) : null,
            ),
    );
  }

  Widget _atTheDoor(double height) => ColoredBox(
    // The road goes on under the sheet.
    color: TownColors.of(context.pal).road,
    child: Align(
      alignment: Alignment.topCenter,
      child: AnimatedBuilder(
        animation: Listenable.merge([_enter, _door]),
        builder: (context, _) => ArrivalScene(
          enter: Motion.reduced(context) ? 1 : _enter.value,
          t: _door.value,
          behind: _behind,
          height: height,
        ),
      ),
    ),
  );
}

/// Everything about the order, the news first.
class _Sheet extends ConsumerWidget {
  const _Sheet(this.order, {required this.isThere, required this.hasLanded});

  final Order order;

  /// How far the picture has got, see [_LiveOrderState].
  final bool isThere, hasLanded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal, status = order.status;
    final me = ref.watch(sessionProvider)?.userId ?? '';
    final shop = ref.watch(shopProvider);
    final rx = ref.watch(rxNeedProvider(order.id));
    final now = ref.watch(clockProvider)();
    final isHandedOver = status == OrderStatus.delivered;
    // While the bag is in the air only the headline and the code know how it ends. Then all the
    // rest makes room in one go.
    final isOpen = status.isOpen || (isHandedOver && !hasLanded);
    final code = isOpen && status.index >= OrderStatus.pickedUp.index ? order.deliveryCode : null;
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
              Part(rx == RxNeed.another ? AnotherRx(order) : null),
              OtherPack(order),
              Part(
                isOpen
                    ? OrderTrack(
                        status: status,
                        ride: rideShare(order, shop.at),
                        // It comes along from the card that was tapped.
                        startsHere: true,
                        heroTag: order.id,
                      )
                    : null,
              ),
              Part(
                code == null
                    ? null
                    : CodeBlister(
                        code: code,
                        caption: context.roomy ? 'Give this code to the rider' : 'For the rider',
                        startOpen: isThere,
                        used: isHandedOver,
                        onSend: isHandedOver ? null : (button) => Share.door(button, order, shop),
                      ),
              ),
              Part(isHandedOver && hasLanded ? HowWasIt(order, arrives: true) : null),
              Part(
                isOpen
                    ? AtTheDoor(order)
                    : orderEnding(context, order, now: ref.watch(clockProvider)()),
              ),
              Part(isOpen ? timeline : null),
              InTheBag(order),
              const SizedBox(height: Gap.l),
              Part(orderFacts(context, ref, order)),
              OrderBill(order),
              const SizedBox(height: Gap.l),
              OrderActions(order),
              const SizedBox(height: Gap.l),
              // How it went matters less once it is there.
              Part(isOpen ? null : timeline),
              Part(
                isOpen
                    ? null
                    : CapsuleButton(
                        label: 'Order again',
                        tone: ButtonTone.soft,
                        onPressed: () => orderAgain(context, ref, order),
                      ),
              ),
              SizedBox(height: MediaQuery.paddingOf(context).bottom + Gap.l),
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
    final rx = ref.watch(rxNeedProvider(order.id));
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
                    WayBack(onBack),
                    Expanded(
                      child: IgnorePointer(
                        child: Opacity(opacity: news, child: words),
                      ),
                    ),
                    RoundButton(icon: Icons.help_outline_rounded, label: 'Get help', onTap: onHelp),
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
