import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'form_parts.dart';
import 'help_bag.dart';
import 'leave_guard.dart';
import 'order_choice.dart';

/// Help for customers, the same wherever they ask for it: what it is about, what is wrong with
/// it, and then a conversation with whoever can put it right. They never have to know who.
///
/// Starts with [order] if it is about one. [title] is for a place that knows already that
/// something went wrong.
Future<void> askForHelp(BuildContext context, {Order? order, String? title}) async {
  final thread = await showAppSheet<String>(
    context,
    title: title ?? (order == null ? 'Write to us' : 'Help with ${order.number}'),
    padding: EdgeInsets.zero,
    builder: (_) => _Help(order?.id),
  );
  if (thread != null && context.mounted) await context.push<void>(Paths.chat(thread));
}

/// What can be wrong, in the customer's words, with the topic the support team sorts it by and
/// a question that gets them what they need to know.
enum _Problem {
  slow(Icons.schedule_rounded, 'It is taking too long', 'Delivery'),
  change(Icons.edit_outlined, 'I need to change something', 'Order'),
  missing(Icons.inventory_2_outlined, 'Something is missing', 'Order'),
  wrong(Icons.broken_image_outlined, 'Something is wrong or damaged', 'Order'),
  never(Icons.location_off_outlined, 'It never came', 'Delivery'),
  money(Icons.receipt_long_outlined, 'A question about the money', 'Payment'),
  app(Icons.phone_iphone_rounded, 'The app or my account', 'Account'),
  other(Icons.chat_bubble_outline_rounded, 'Something else', 'Order');

  const _Problem(this.icon, this.title, this.topic);

  final IconData icon;
  final String title;
  final String topic;

  /// Whoever has the bag can say or do something about it at once, so it goes into the
  /// conversation about the order, which the pharmacy and the rider both read.
  bool get isUrgent => this == slow || this == change;

  /// Whether it is about things in the bag.
  bool get isInTheBag => this == missing || this == wrong;

  /// Whether it says enough without another word.
  bool get saysEnough => this == never;

  String get heading => switch (this) {
    missing => 'What was not in the bag?',
    wrong => 'What is wrong or damaged?',
    _ => title,
  };

  String get ask => switch (this) {
    missing || wrong || never => 'Anything else?',
    money => 'What does not add up?',
    _ => 'What happened?',
  };

  static List<_Problem> of(Order? order) => switch (order?.status) {
    null => const [money, app, other],
    OrderStatus.delivered => const [missing, wrong, never, money, other],
    OrderStatus.cancelled || OrderStatus.returned => const [money, other],
    _ => const [slow, change, money, other],
  };
}

class _Help extends ConsumerStatefulWidget {
  const _Help(this.orderId);

  final String? orderId;

  @override
  ConsumerState<_Help> createState() => _HelpState();
}

class _HelpState extends ConsumerState<_Help> {
  var _form = GlobalKey<FormState>();
  final _words = TextEditingController();
  late String? _orderId = widget.orderId;
  _Problem? _problem;

  /// Packs that are missing or wrong, by the place of their line in the order.
  Map<int, int> _packs = const {};
  String? _way;
  String? _photo;

  Order? get _order => ref.read(backendProvider).db.find(Col.orders, _orderId);

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  Future<void> _choose(_Problem problem, Order? order) async {
    if (problem.isUrgent && order != null) {
      await attempt(context, () async {
        final thread = await ref.read(apiProvider).orderChat(order.id);
        if (mounted) popIfOnTop(context, thread.id);
      });
      return;
    }
    final only = order?.lines.singleOrNull;
    setState(() {
      // Its own one each time, because the form before it may still be fading away.
      _form = GlobalKey();
      _problem = problem;
      // With one thing in the bag there is nothing to choose.
      _packs = problem.isInTheBag && only != null ? {0: only.qty} : const {};
      _way = null;
    });
  }

  void _back() => setState(() => _problem == null ? _orderId = null : _problem = null);

  String _inTheBag(_Problem problem, Order? order) => order == null || !problem.isInTheBag
      ? ''
      : bagWords(order.lines, _packs, missing: problem == _Problem.missing, way: _way);

  Future<void>? _send(_Problem problem) => checkForm(_form) ? _open(problem) : null;

  Future<void> _open(_Problem problem) async {
    final order = _order, words = _words.text.trim();
    final bag = _inTheBag(problem, order);
    final thread = await ref
        .read(apiProvider)
        .openTicket(
          subject: _short(
            bag.isNotEmpty ? bag : (problem.isInTheBag || words.isEmpty ? problem.title : words),
          ),
          text: [
            if (bag.isNotEmpty) bag else if (problem.saysEnough) '${problem.title}.',
            if (words.isNotEmpty) words,
          ].join('\n'),
          topic: problem.topic,
          orderId: order?.id,
          photo: _photo,
        );
    if (mounted) popIfOnTop(context, thread.id);
  }

  /// The first sentence says what it is about, so nobody has to type a heading as well.
  static String _short(String words) {
    // A dot after only a few letters does not end a sentence: it may belong to "Rs." or "Dr.".
    final line = words.split('\n').first.trim();
    final first = RegExp(r'^.{8,}?(?=[.!?]+(\s|$))').stringMatch(line) ?? line;
    if (first.length <= 60) return first;
    final cut = first.substring(0, 60);
    final space = cut.lastIndexOf(' ');
    return '${space > 30 ? cut.substring(0, space) : cut}…';
  }

  String? _whatIsLeft(_Problem problem, String words) {
    if (words.trim().isNotEmpty || _photo != null || problem.saysEnough) return null;
    if (!problem.isInTheBag) return 'Write a few words, or add a photo.';
    if (_inTheBag(problem, _order).isNotEmpty) return null;
    return problem == _Problem.missing
        ? 'Tick what was missing, or write a few words.'
        : 'Tick what is wrong, write a few words, or add a photo.';
  }

  Future<void> _addPhoto() async {
    final id = await Photos.pick(context, samples: false);
    if (id != null && mounted) setState(() => _photo = id);
  }

  @override
  Widget build(BuildContext context) {
    final order = ref.row(Col.orders, _orderId), problem = _problem;
    return LeaveGuard(
      fields: [_words],
      dirty: () => _words.text.trim().isNotEmpty || _photo != null,
      child: Unfold(
        child: problem != null
            ? KeyedSubtree(key: ValueKey(problem), child: _question(problem, order))
            : order != null
            ? _OrderProblems(
                key: ValueKey(order.id),
                order: order,
                onBack: widget.orderId == null ? _back : null,
                onChosen: (problem) => _choose(problem, order).ignore(),
              )
            : _Start(
                key: const ValueKey('start'),
                onOrder: (order) => setState(() => _orderId = order.id),
                onChosen: (problem) => _choose(problem, null).ignore(),
              ),
      ),
    );
  }

  Widget _question(_Problem problem, Order? order) => Form(
    key: _form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Heading(problem.heading, onBack: _back),
        if (problem.isInTheBag && order != null) ...[
          BagTicks(
            lines: order.lines,
            packs: _packs,
            missing: problem == _Problem.missing,
            onChanged: (line, packs) => setState(() => _packs = {..._packs, line: packs}),
          ),
          Unfold(
            child: problem != _Problem.wrong || _inTheBag(problem, order).isEmpty
                ? null
                : Padding(
                    key: const ValueKey('ways'),
                    padding: const EdgeInsets.fromLTRB(Gap.page, Gap.s, Gap.page, 0),
                    child: ChoiceChips(
                      value: _way,
                      wraps: true,
                      options: [for (final way in wrongWays) Choice(way, way)],
                      onChanged: (way) => setState(() => _way = way),
                    ),
                  ),
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(Gap.page, Gap.m, Gap.page, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppField(
                label: problem.ask,
                controller: _words,
                maxLines: 6,
                maxLength: 1000,
                capitalization: TextCapitalization.sentences,
                validator: (words) => _whatIsLeft(problem, words!),
              ),
              const SizedBox(height: Gap.m),
              Swap(
                alignment: Alignment.centerLeft,
                child: _photo == null
                    ? CapsuleButton(
                        key: const ValueKey('add'),
                        label: 'Add a photo',
                        icon: Icons.add_a_photo_rounded,
                        tone: ButtonTone.soft,
                        expand: false,
                        celebrate: false,
                        onPressed: _addPhoto,
                      )
                    : PhotoToSend(
                        key: ValueKey(_photo),
                        id: _photo!,
                        onRemove: () => setState(() => _photo = null),
                      ),
              ),
              const SizedBox(height: Gap.l),
              CapsuleButton(
                label: 'Send',
                icon: Icons.send_rounded,
                celebrate: false,
                onPressed: () => _send(problem),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// What a step asks, and the way back to the one before it.
class _Heading extends StatelessWidget {
  const _Heading(this.words, {required this.onBack});

  final String words;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Gap.page - 10, 0, Gap.page, Gap.s),
    child: Row(
      spacing: 2,
      // Large letters take several lines, and the button belongs to the first.
      crossAxisAlignment: context.roomy ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        RoundButton(
          icon: Icons.arrow_back_rounded,
          label: 'Back',
          color: Colors.transparent,
          onTap: onBack,
        ),
        Expanded(child: Text(words, style: context.text.titleLarge)),
      ],
    ),
  );
}

/// Without an order to begin with: the latest ones, and everything that is about none.
class _Start extends ConsumerWidget {
  const _Start({super.key, required this.onOrder, required this.onChosen});

  final ValueChanged<Order> onOrder;
  final ValueChanged<_Problem> onChosen;

  /// Most questions are about the last order, and nearly all about one of these.
  static const _few = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(ordersProvider), now = ref.watch(clockProvider)();
    final latest = [
      ...all.where((o) => o.status.isOpen),
      ...all.where((o) => !o.status.isOpen),
    ].take(_few).toList();
    Future<void> another() async {
      final order = await pickOrder(context);
      if (order != null) onOrder(order);
    }

    return RowsAlike(
      child: Column(
        children: [
          for (final order in latest) OrderRow(order: order, now: now, onTap: () => onOrder(order)),
          if (all.length > latest.length)
            PanelRow(
              icon: Icons.history_rounded,
              title: 'Another order',
              onTap: () => another().ignore(),
            ),
          for (final p in _Problem.of(null))
            PanelRow(icon: p.icon, title: p.title, onTap: () => onChosen(p)),
        ],
      ),
    );
  }
}

/// What can be wrong with an order, the way back to a question that is still open, and the phone.
class _OrderProblems extends ConsumerWidget {
  const _OrderProblems({
    super.key,
    required this.order,
    required this.onBack,
    required this.onChosen,
  });

  final Order order;
  final VoidCallback? onBack;
  final ValueChanged<_Problem> onChosen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(shopProvider);
    final open = ref
        .watch(threadsProvider)
        .where(
          (t) =>
              t.kind == ThreadKind.support &&
              t.orderId == order.id &&
              t.status != TicketStatus.resolved,
        )
        .firstOrNull;
    return RowsAlike(
      child: Column(
        children: [
          if (onBack != null) _Heading('Order ${order.number}', onBack: onBack!),
          if (open != null)
            PanelRow(
              icon: Icons.forum_outlined,
              title: 'Go on with your question',
              subtitle: open.subject,
              onTap: () => Navigator.pop(context, open.id),
            ),
          for (final p in _Problem.of(order))
            PanelRow(icon: p.icon, title: p.title, onTap: () => onChosen(p)),
          if (shop.phone.isNotEmpty)
            PanelRow(
              icon: Icons.call_outlined,
              title: 'Call the pharmacy',
              onTap: () => Launch.call(context, shop.phone).ignore(),
            ),
        ],
      ),
    );
  }
}
