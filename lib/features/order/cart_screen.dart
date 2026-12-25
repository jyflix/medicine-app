import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/cart.dart';
import '../../core/state/reads.dart';
import '../common/layout.dart';
import '../common/order_parts.dart';
import 'widgets/basket_facts.dart';
import 'widgets/basket_lines.dart';
import 'widgets/free_delivery.dart';
import 'widgets/rx_block.dart';
import 'widgets/safety_block.dart';
import 'widgets/savings_block.dart';

/// The basket: what is in it, ways to pay less, and what it comes to.
class CartScreen extends ConsumerStatefulWidget {
  const CartScreen({super.key});

  @override
  ConsumerState<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends ConsumerState<CartScreen> {
  final _rx = GlobalKey<ShakerState>();

  /// Someone who arrives with nothing in the basket gets a list of what they usually buy,
  /// and keeps it while they fill the basket from it.
  late bool _startedEmpty = ref.read(cartViewProvider).isEmpty;

  /// Brings the prescriptions into view and points them out.
  Future<void> _showRx() async {
    if (_rx.currentContext case final block?) {
      await Scrollable.ensureVisible(
        block,
        alignment: 0.3,
        duration: Motion.reduced(context) ? Duration.zero : Motion.slow,
        curve: Motion.travel,
      );
      _rx.currentState?.play();
    }
  }

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(cartViewProvider);
    final notes = ref.watch(basketNotesProvider);
    final again = ref.watch(buyAgainProvider).take(8).toList();
    final shipsForNothing = ref.watch(shopProvider.select((s) => s.deliveryFee.isZero));
    final empty = view.isEmpty;
    _startedEmpty = _startedEmpty || empty;
    return AppPage(
      title: 'Basket',
      subtitle: empty ? null : count(view.units, 'item'),
      onBack: () => context.canPop() ? context.pop() : context.go(Paths.customerHome),
      gap: 0,
      bottom: empty ? null : _NextStep(onChooseRx: _showRx),
      children: [
        Part(
          empty
              ? EmptyState(
                  art: const Spot(SpotKind.basket),
                  title: 'Your basket is empty',
                  body: 'What you add waits for you here.',
                  action: 'Browse the shop',
                  onAction: () => context.go(Paths.customerHome),
                )
              : null,
        ),
        Part(empty || shipsForNothing ? null : const Arrive(child: FreeDelivery())),
        Part(empty ? null : const Arrive(index: 1, child: BasketLines())),
        Part(
          _startedEmpty && again.any((p) => view.lines.every((l) => l.product.id != p.id))
              ? _BuyAgain(again)
              : null,
        ),
        Part(view.needsRx ? Shaker(key: _rx, child: const RxBlock()) : null),
        Part(notes.isEmpty ? null : SafetyBlock(notes)),
        Part(
          empty
              ? null
              : Arrive(
                  index: 2,
                  child: BestCoupon(
                    after: Motion.reduced(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 900),
                    child: const SavingsBlock(),
                  ),
                ),
        ),
        Part(
          empty
              ? null
              : Arrive(
                  index: 3,
                  child: Column(
                    children: [
                      BillPanel(bill: view.bill, live: true, brief: true),
                      if (view.quote.pointsEarned > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            'You earn ${count(view.quote.pointsEarned, 'point')} when this arrives.',
                            style: context.text.bodySmall,
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

/// The one thing to do next: put right what is wrong, or go to the checkout.
class _NextStep extends ConsumerWidget {
  const _NextStep({required this.onChooseRx});

  final VoidCallback onChooseRx;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(cartViewProvider);
    final trouble = ref.watch(troubleProvider);
    final missing = ref.watch(shopProvider.select((s) => s.minOrder)) - view.bill.subtotal;
    final (String key, String label, VoidCallback act) = trouble.isNotEmpty
        ? (
            'fix',
            trouble.length == 1 ? 'Update the basket' : 'Update ${count(trouble.length, 'item')}',
            () => ref.read(cartProvider.notifier).fixAll(trouble),
          )
        : missing.isPositive
        ? ('more', 'Add $missing more to order', () => context.push<void>(Paths.search).ignore())
        : view.needsRx && ref.watch(basketRxProvider) == null
        ? ('rx', 'Choose a prescription', onChooseRx)
        : ('go', 'Checkout', () => context.push<void>(Paths.checkout).ignore());
    return CapsuleButton(
      step: key,
      label: label,
      trailing: key == 'go' ? '${view.bill.total}' : null,
      onPressed: act,
    );
  }
}

/// What this person orders most, ready to go in with one tap. Each leaves the list as it
/// goes into the basket.
class _BuyAgain extends ConsumerWidget {
  const _BuyAgain(this.usual);

  final List<Product> usual;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(cartProvider.select((c) => c.items));
    final cart = ref.watch(cartProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Buy again'),
        const SizedBox(height: Gap.m),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              for (final product in usual)
                Unfold(
                  key: ValueKey(product.id),
                  child: items.containsKey(product.id) ? null : _row(context, cart, product),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, CartNotifier cart, Product product) {
    final add = QuantityStepper(
      small: true,
      name: product.name,
      value: 0,
      max: cart.mostOf(product),
      onChanged: (q) => cart.setQty(product, q),
      onFull: () => Toast.show(context, cart.whyNoMore(product)),
    );
    final about = '${product.pack}\n${product.price}';
    if (context.roomy) {
      return PanelRow(
        leading: MedicineTile(product: product, size: 56),
        title: product.name,
        subtitle: about,
        onTap: () => context.push<void>(Paths.product(product.id)).ignore(),
        trailing: add,
      );
    }
    return LargeItem(
      product: product,
      stepper: add,
      words: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(product.name, style: context.text.titleMedium),
          Text(about, style: context.text.bodySmall),
        ],
      ),
    );
  }
}
