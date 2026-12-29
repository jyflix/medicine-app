import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/mine.dart';
import '../../core/state/reads.dart';
import '../common/help_bag.dart' show whatComesNext;
import '../common/pickers.dart' show pickProduct;
import '../common/report.dart' show mayReport;
import 'chats.dart';
import 'outbox.dart';
import 'tickets.dart';
import 'widgets/bubble.dart';
import 'widgets/chat_frame.dart';
import 'widgets/chat_list.dart';
import 'widgets/chat_marks.dart';
import 'widgets/chat_scroll.dart';
import 'widgets/composer.dart';
import 'widgets/landing.dart';
import 'widgets/message_menu.dart';
import 'widgets/quick_replies.dart';
import 'widgets/read_mark.dart';
import 'widgets/saved_replies.dart';
import 'writing.dart';

/// A conversation with the field to write in: what an order chat and a request for help
/// have in common, for every role.
///
/// It fills the space it gets and moves out of the way of the keyboard itself, so tell the
/// page not to. Paint the bar of the page after it, because a message flies over whatever is
/// below.
class ChatView extends ConsumerStatefulWidget {
  const ChatView({super.key, required this.threadId, this.header, this.actions = const []});

  final String threadId;

  /// Sits on top of the conversation. It may change its height: the messages hold on to the
  /// field below, so none of them moves. It gets a way to put words into the field, which
  /// does nothing once somebody has begun to write there.
  final Widget Function(ValueChanged<String> suggest)? header;

  /// What else there is to do with it, in front of the words to start from.
  final List<ChatAction> actions;

  @override
  ConsumerState<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends ConsumerState<ChatView> {
  final _field = TextEditingController(), _focus = FocusNode();
  final _fieldBox = GlobalKey(), _typingBox = GlobalKey();
  late final AppLifecycleListener _life;
  ChatScroll? _scroll;
  Drafts? _drafts;
  String? _photo;

  /// The last message that was there when the conversation was opened and had been read.
  String? _seam;

  /// The first one that was new, and how many there were.
  String? _newFrom;
  int _howManyNew = 0;

  final _arrivals = Arrivals();

  /// Who wrote last while this was open. Their message begins in the colours of their grains.
  Role? _writer;

  /// Whether a message is just on its way out of the field.
  bool _flying = false;
  Timer? _landed, _saving;

  /// Messages below what somebody is reading further up.
  int _below = 0;
  final _away = ValueNotifier(false);

  bool _onTop = true, _awake = true, _reading = false;

  /// Whether the ticket was solved when this was last built. Null before that.
  bool? _solved;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      onHide: _keepDraft,
      onStateChange: (state) {
        _awake = state == AppLifecycleState.resumed;
        _markRead();
      },
    );
    _field.addListener(_typed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _onTop = (ModalRoute.isCurrentOf(context) ?? true) && TickerMode.valuesOf(context).enabled;
  }

  @override
  void dispose() {
    _keepDraft();
    _landed?.cancel();
    _life.dispose();
    _field.dispose();
    _focus.dispose();
    _scroll?.dispose();
    _away.dispose();
    super.dispose();
  }

  // ── Opening ───────────────────────────────────────────────────────────────

  /// Finds out where to begin reading. What comes in from now on is added below.
  void _open(ChatThread thread, AppUser me) {
    if (_scroll != null) return;
    final readAt = thread.readAt[me.id] ?? 0;
    final fresh = thread.messages.indexWhere(
      (m) => m.senderId != me.id && m.at.millisecondsSinceEpoch > readAt,
    );
    if (fresh >= 0) {
      _newFrom = thread.messages[fresh].id;
      _below = _howManyNew = thread.unreadFor(me.id);
    }
    final read = fresh < 0 ? thread.messages.length : fresh;
    _seam = read == 0 ? null : thread.messages[read - 1].id;
    _scroll = ChatScroll(opensAtNews: fresh >= 0);
    final drafts = _drafts = Drafts(ref.read(myStoreProvider));
    final draft = drafts.read(thread.id);
    _photo = draft.photo;
    _field.text = draft.text;
  }

  // ── Writing ───────────────────────────────────────────────────────────────

  void _typed() {
    _saving?.cancel();
    _saving = Timer(const Duration(milliseconds: 400), _keepDraft);
  }

  void _keepDraft() {
    _saving?.cancel();
    _drafts?.write(widget.threadId, (text: _field.text, photo: _photo));
  }

  /// Puts [words] into the field, behind what is there already.
  void _write(String words) {
    final before = _field.text.trimRight();
    final text = before.isEmpty ? words : '$before $words';
    _field.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _focus.requestFocus();
  }

  bool get _isEmpty => _field.text.trim().isEmpty && _photo == null;

  /// Puts whole [words] into the field, unless there are others already.
  void _suggest(String words) {
    if (_isEmpty) _field.text = words;
  }

  Future<void> _addPhoto() async {
    // The made-up prescriptions belong to the prescriptions page, not to a conversation.
    final photo = await Photos.pick(context, samples: false);
    if (photo == null || !mounted) return;
    setState(() => _photo = photo);
    _keepDraft();
  }

  void _dropPhoto() {
    setState(() => _photo = null);
    _keepDraft();
  }

  /// Completes with whether it got through.
  Future<bool> _send() {
    if (_isEmpty) return Future.value(false);
    final text = _field.text.trim(), photo = _photo;
    Haptics.tap();
    _arrivals.leaving = Arrival(from: _placeOf(_fieldBox), color: context.pal.surface);
    _flying = true;
    _landed?.cancel();
    _landed = Timer(Motion.scene, () => setState(() => _flying = false));
    final sent = ref.read(outboxProvider(widget.threadId).notifier).send(text: text, photo: photo);
    setState(() => _photo = null);
    _field.clear();
    _keepDraft();
    // The message shows the way, so the rest does not have to move as well.
    if (!_scroll!.atEnd) _scroll!.toEnd(still: true).ignore();
    return sent;
  }

  /// The last word. Below it stands the way back for a few seconds.
  void _sendAndClose(ChatThread ticket) =>
      TicketHand.of(context, ref).solve(ticket, quiet: true, words: _send());

  /// Answers with a product from the shelf. It goes out as soon as it is picked.
  Future<void> _show({required bool asked}) async {
    final product = await pickProduct(context);
    if (product == null || !mounted) return;
    Haptics.tap();
    ref
        .read(outboxProvider(widget.threadId).notifier)
        .send(
          text: wordsFor(product, asked: asked),
          productId: product.id,
        )
        .ignore();
    if (!_scroll!.atEnd) _scroll!.toEnd(still: true).ignore();
  }

  Rect? _placeOf(GlobalKey key) {
    final box = key.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : null;
  }

  Future<void> _saved(ChatThread thread, Order? order) async {
    final words = await showSavedReplies(context, thread: thread, order: order);
    if (words != null && mounted) _write(words);
  }

  // ── Reading ───────────────────────────────────────────────────────────────

  void _goToEnd() => _scroll?.toEnd(still: Motion.reduced(context)).ignore();

  void _look() {
    final scroll = _scroll;
    if (!mounted || scroll == null || !scroll.hasClients) return;
    final p = scroll.position;
    if (!p.haveDimensions) return;
    if (scroll.atEnd && _below > 0) setState(() => _below = 0);
    _away.value = !scroll.atEnd && (_below > 0 || p.extentBefore > 180);
    _markRead();
  }

  /// Only what somebody has in front of them counts as read.
  void _markRead() {
    if (!mounted || _reading || !_onTop || !_awake || !(_scroll?.atEnd ?? false)) return;
    final thread = ref.read(backendProvider).db.find(Col.threads, widget.threadId);
    final me = ref.read(sessionProvider)?.userId;
    if (thread == null || me == null || thread.unreadFor(me) == 0) return;
    _reading = true;
    ref
        .read(apiProvider)
        .readThread(thread.id)
        .then<void>((_) {}, onError: (Object _) {})
        .whenComplete(() => _reading = false)
        .ignore();
  }

  // ── Building ──────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final thread = ref.watch(threadProvider(widget.threadId)), me = ref.watch(meProvider);
    if (thread == null || me == null) return const SizedBox.expand();
    _open(thread, me);
    final order = ref.row(Col.orders, thread.orderId);
    final (:says, :pending) = saysOf(thread, ref.watch(outboxProvider(widget.threadId)), me: me);
    final writer = ref.watch(writerProvider(widget.threadId)), writing = writer != null;
    if (writing) _writer = writer;
    final pal = Pal.of(_writer ?? me.role, context.pal.brightness);
    _below += _arrivals.meet(
      says,
      me: me.id,
      atEnd: _scroll!.atEnd,
      writing: writing,
      // Out of the capsule in which the grains were bouncing.
      fromGrains: () => Arrival(from: _placeOf(_typingBox), color: pal.soft),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _look());

    final fixed = says.indexWhere((s) => s.message.id == _seam) + 1;
    final lines = chatLines(
      says,
      me: me.id,
      newFrom: _newFrom,
      howManyNew: _howManyNew,
      fixed: fixed,
      aboutWhom: faceOf(thread, me: me, shop: ref.watch(shopProvider), order: order).personId,
      refunds: [
        if (order != null && says.isNotEmpty && me.role != Role.customer && me.role != Role.rider)
          for (final r in order.refunds)
            if (r.at.isAfter(thread.createdAt)) r,
      ],
    );
    Widget line(ChatLine line) => switch (line) {
      DayLine(:final day, :final key) => DayMark(day, key: ValueKey(key), arrival: _arrivals[key]),
      NewLine(:final howMany, :final key) => NewsMark(howMany, key: ValueKey(key)),
      RefundLine(:final refund, :final key) => RefundMark(refund, key: ValueKey(key)),
      final SaidLine said => _bubble(
        said,
        thread,
        me,
        pending[said.key],
        newest: said.key == says.last.key,
      ),
    };

    final solved = thread.kind == ThreadKind.support && thread.status == TicketStatus.resolved;
    // Whoever has just solved it sees that it is, wherever they were reading.
    if (solved && _solved == false) {
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _goToEnd() : null);
    }
    _solved = solved;
    final held = ref.watch(heldChangesProvider.select((all) => all[widget.threadId]));
    final next = thread.customerId == me.id
        ? whatComesNext(thread, ref.watch(shopProvider), ref.watch(clockProvider)())
        : null;
    final ending = [
      Unfold(
        child: !solved
            ? null
            : SolvedMark(
                key: const ValueKey('solved'),
                mine: thread.customerId == me.id,
                left: held?.status != TicketStatus.resolved
                    ? null
                    : held!.until.difference(ref.watch(clockProvider)()) - HeldChanges.spare,
                onUndo: () => ref.read(heldChangesProvider.notifier).undo(widget.threadId),
              ),
      ),
      if (writing) WritingMark(boxKey: _typingBox, pal: pal) else const SizedBox.shrink(),
      Unfold(child: next == null ? null : NextMark(next, key: const ValueKey('next'))),
    ];

    return ChatFrame(
      header: widget.header?.call(_suggest),
      field: (side) => _writing(thread, me, order, side),
      messages: (side) => Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          // Makes way for the first message. Only things with different keys fade into
          // each other.
          IgnorePointer(
            ignoring: says.isNotEmpty,
            child: AnimatedSwitcher(
              duration: Motion.quick,
              child: says.isEmpty
                  ? NothingYet(thread, me: me, key: const ValueKey('nothing'))
                  : const SizedBox.expand(key: ValueKey('messages')),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            excludeFromSemantics: true,
            onTap: _focus.unfocus,
            child: ChatList(
              scroll: _scroll!,
              lines: lines,
              line: line,
              ending: ending,
              side: side,
              flying: _flying,
              onMoved: _look,
            ),
          ),
          Positioned(
            right: side,
            bottom: Gap.s,
            child: ValueListenableBuilder(
              valueListenable: _away,
              builder: (context, away, _) =>
                  ToLatest(shown: away, howMany: _below, onTap: _goToEnd),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bubble(
    SaidLine line,
    ChatThread thread,
    AppUser me,
    Outgoing? out, {
    required bool newest,
  }) {
    final box = ref.read(outboxProvider(widget.threadId).notifier);
    return MessageBubble(
      line,
      key: ValueKey(line.key),
      arrival: _arrivals[line.key],
      state: !line.mine
          ? null
          : out != null
          ? (out.failed ? MessageState.failed : MessageState.sending)
          : wasSeen(thread, me.id, line.message.at)
          ? MessageState.seen
          : MessageState.sent,
      newest: newest,
      why: out?.why,
      onRetry: out == null ? null : () => box.retry(out),
      onDrop: out == null ? null : () => box.drop(out),
      onPhoto: (photo) {
        final photos = [for (final m in thread.messages) ?m.photo];
        PhotoViewer.open(context, photos, math.max(0, photos.indexOf(photo))).ignore();
      },
      orderOf: (number) =>
          ref.read(ordersProvider).where((o) => o.number == number).firstOrNull?.id,
      onOrder: (id) => context.push<void>(Paths.orderFor(me.role, id)).ignore(),
      onMore: !mayReport(me, line.message.senderId)
          ? null
          : () => showMessageMenu(context, ref, line.message, threadId: thread.id).ignore(),
    );
  }

  /// The words to start from and the field.
  Widget _writing(ChatThread thread, AppUser me, Order? order, double side) {
    final helps = thread.kind == ThreadKind.support && thread.isFor(me);
    final shown = thread.productId != null || thread.messages.any((m) => m.productId != null);
    // Very large letters next to a keyboard leave no room for more than the words.
    final hasRoom = context.roomy || MediaQuery.viewInsetsOf(context).bottom == 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListenableBuilder(
          listenable: _field,
          builder: (context, _) => Unfold(
            alignment: Alignment.bottomCenter,
            child: _field.text.isEmpty && _photo == null
                ? Padding(
                    key: const ValueKey('quick'),
                    padding: const EdgeInsets.symmetric(vertical: Gap.xs),
                    child: QuickReplies(
                      actions: [
                        ...widget.actions,
                        if (helps && me.role != Role.shopkeeper)
                          ChatAction(
                            'Saved replies',
                            icon: Icons.bookmarks_outlined,
                            onTap: () => _saved(thread, order),
                          ),
                        if (helps && thread.isForPharmacist)
                          ChatAction(
                            shown ? 'Show another' : 'We have it',
                            icon: Icons.medication_rounded,
                            onTap: () => _show(asked: !shown),
                          ),
                      ],
                      replies: quickReplies(thread, me: me, order: order),
                      side: side,
                      onPick: _write,
                    ),
                  )
                : helps && hasRoom && thread.status != TicketStatus.resolved
                ? Padding(
                    key: const ValueKey('close'),
                    padding: EdgeInsets.symmetric(horizontal: side, vertical: Gap.xs),
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: ChatChip(
                        ChatAction(
                          'Send and solve',
                          icon: Icons.check_rounded,
                          good: true,
                          onTap: _isEmpty ? null : () => _sendAndClose(thread),
                        ),
                      ),
                    ),
                  )
                : null,
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(side, Gap.xs, side, 0),
          child: Composer(
            controller: _field,
            focus: _focus,
            fieldKey: _fieldBox,
            photo: _photo,
            onAddPhoto: _addPhoto,
            onDropPhoto: _dropPhoto,
            onSend: _send,
          ),
        ),
      ],
    );
  }
}
