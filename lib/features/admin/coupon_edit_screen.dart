import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/form_parts.dart';
import '../common/leave_guard.dart';
import '../staff/coupon_words.dart';
import '../staff/large_text.dart';
import '../staff/pulse.dart';
import 'manage/coupon_dates.dart';
import 'manage/coupon_examples.dart';
import 'manage/coupon_fields.dart';
import 'manage/coupon_reads.dart';
import 'manage/folding_header.dart';
import 'manage/ticket_printer.dart';

/// Makes a coupon, or changes one. The ticket at the top is printed while you type.
class CouponEditScreen extends ConsumerStatefulWidget {
  const CouponEditScreen({super.key, this.id});

  /// Null for a new coupon.
  final String? id;

  @override
  ConsumerState<CouponEditScreen> createState() => _CouponEditScreenState();
}

class _CouponEditScreenState extends ConsumerState<CouponEditScreen> with MinutePage {
  final _form = GlobalKey<FormState>();

  /// Null when there is no such coupon.
  late final Coupon? _before = _find();

  /// The coupon as it stands on the page.
  late Coupon _draft = _before!;

  late final _title = TextEditingController(text: _before?.title);
  late final _code = TextEditingController(text: _before?.code);
  late final _percent = TextEditingController(
    text: _before?.kind == CouponKind.percent ? '${_before!.value}' : '10',
  );
  late final _details = TextEditingController(text: _before?.details);

  /// Values of the other kinds, so that a look at them loses nothing.
  late Money _flat = _before?.kind == CouponKind.flat ? Money(_before!.value) : Money.of(50);

  /// Typed by hand, so the page leaves them alone.
  late bool _ownCode = !_isNew;
  late bool _ownWords = _before != null && _before.details != smallPrint(_before);

  /// It was deleted from here, so it is no surprise that it is gone.
  bool _leaving = false;

  /// It is saved, so the ticket is torn off.
  bool _saved = false;

  bool get _isNew => widget.id == null;

  Coupon? _find() {
    if (widget.id case final id?) return ref.read(backendProvider).db.find(Col.coupons, id);
    final today = dayOf(ref.read(clockProvider)());
    final fresh = Coupon(
      id: '',
      code: '',
      title: '',
      kind: CouponKind.percent,
      value: 10,
      startsAt: today,
      endsAt: CouponDates.endAfter(today, 14),
    );
    return fresh.copyWith(details: smallPrint(fresh));
  }

  @override
  void dispose() {
    _title.dispose();
    _code.dispose();
    _percent.dispose();
    _details.dispose();
    super.dispose();
  }

  Set<String> get _taken => {
    for (final c in ref.read(backendProvider).db.all(Col.coupons))
      if (c.id != _draft.id) c.code,
  };

  /// Changes the rules. The code and the small print follow until somebody writes their own.
  void _edit(Coupon Function(Coupon c) change) => setState(() {
    var next = change(_draft);
    if (!_ownCode) {
      final code = next.title.trim().isEmpty ? '' : suggestCode(next, taken: _taken);
      next = next.copyWith(code: code);
      _code.text = code;
    }
    if (!_ownWords) {
      next = next.copyWith(details: smallPrint(next));
      _details.text = next.details;
    }
    _draft = next;
  });

  void _setKind(CouponKind kind) => _edit(
    (c) => c.copyWith(
      kind: kind,
      value: switch (kind) {
        CouponKind.percent => int.tryParse(_percent.text) ?? 0,
        CouponKind.flat => _flat.minor,
        CouponKind.freeDelivery => 0,
      },
      maxOff: kind == CouponKind.percent ? null : () => null,
    ),
  );

  void _suggest() {
    _ownCode = false;
    _edit((c) => c);
    Haptics.snap();
  }

  void _write() {
    _ownWords = false;
    _edit((c) => c);
    Haptics.snap();
  }

  Coupon get _finished => _draft.copyWith(
    title: _draft.title.trim(),
    code: _draft.code.trim(),
    details: _draft.details.trim(),
  );

  Future<void> _save() async {
    if (!checkForm(_form)) return;
    final coupon = _finished;
    await ref.read(apiProvider).saveCoupon(coupon);
    if (!mounted) return;
    setState(() => _leaving = _saved = true);
    Haptics.snap();
    if (FoldingHeader.fits(context) && !Motion.reduced(context)) {
      await Future<void>.delayed(TicketPrinter.tear);
      if (!mounted) return;
    }
    popIfOnTop(context);
    Toast.show(context, _savedWords(coupon), tone: Tone.good);
  }

  String _savedWords(Coupon c) => !c.active
      ? '${c.code} saved, switched off'
      : switch (c.stageOn(now)) {
          CouponStage.running => '${c.code} is running',
          CouponStage.scheduled => '${c.code} starts ${dayInside(c.startsAt, now)}',
          CouponStage.ended => '${c.code} saved, already ended',
        };

  Future<void> _delete(Coupon coupon) async {
    final banners = bannersFor(coupon, ref.read(backendProvider).db.all(Col.promos));
    final sure = await askFirst(
      context,
      title: 'Delete ${coupon.code}?',
      body: [
        'Customers can no longer use it.',
        if (banners > 0) 'Its ${banners == 1 ? 'banner goes' : 'banners go'} too.',
      ].join(' '),
      confirm: 'Delete',
      cancel: 'Keep it',
      danger: true,
    );
    if (!sure || !mounted) return;
    final gone = await attempt(context, () async {
      _leaving = true;
      await ref.read(apiProvider).deleteCoupon(coupon.id);
    });
    if (!mounted) return;
    if (!gone) return setState(() => _leaving = false);
    popIfOnTop(context);
    Toast.show(context, '${coupon.code} deleted');
  }

  bool get _dirty =>
      !_leaving && _before != null && !mapEquals(_finished.toJson(), _before.toJson());

  @override
  Widget build(BuildContext context) {
    final live = ref.row(Col.coupons, widget.id);
    if (_before == null || (!_isNew && live == null && !_leaving)) {
      return GonePage(
        title: 'Coupon',
        what: 'This coupon',
        back: 'All coupons',
        onBack: () => context.canPop() ? context.pop() : context.go(Paths.adminCoupons),
      );
    }
    return LeaveGuard(
      fields: const [],
      dirty: () => _dirty,
      child: Form(
        key: _form,
        child: AppPage(
          title: _isNew ? 'New coupon' : 'Edit coupon',
          bottom: CapsuleButton(label: 'Save', celebrate: false, onPressed: _save),
          slivers: [
            TicketPrinter(_draft, now: now, torn: _saved),
            PageSliver(top: 0, child: SliverToBoxAdapter(child: _fields(live))),
          ],
        ),
      ),
    );
  }

  /// One column, so that every field is checked, also those that are out of sight.
  Widget _fields(Coupon? live) {
    final used = live?.used ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (used > 0) ...[
          const SizedBox(height: Gap.s),
          TileRow(
            tiles: [
              StatTile(label: 'Used', value: '$used'),
              StatTile(
                label: 'This week',
                value: '${ref.watch(couponUsesProvider)[widget.id] ?? 0}',
              ),
            ],
          ),
        ],
        Ask(
          'Discount',
          child: WorthFields(
            _draft,
            percent: _percent,
            flat: _flat,
            onKind: _setKind,
            onFlat: (off) {
              _flat = off;
              _edit((c) => c.copyWith(value: off.minor));
            },
            edit: _edit,
          ),
        ),
        Ask(
          'Details',
          child: DetailFields(
            title: _title,
            code: _code,
            terms: _details,
            locked: used > 0,
            ownTerms: _draft.details.trim() != smallPrint(_draft),
            taken: _taken,
            onTitle: (title) => _edit((c) => c.copyWith(title: title)),
            onCode: (code) {
              _ownCode = code.isNotEmpty;
              setState(() => _draft = _draft.copyWith(code: code));
            },
            onTerms: (words) {
              _ownWords = true;
              setState(() => _draft = _draft.copyWith(details: words));
            },
            onSuggest: _suggest,
            onWrite: _write,
          ),
        ),
        Ask('Limits', child: LimitFields(_draft, _edit)),
        Ask(
          'Dates',
          child: CouponDates(
            coupon: _draft,
            now: now,
            onChanged: (from, to) => _edit((c) => c.copyWith(startsAt: from, endsAt: to)),
          ),
        ),
        Ask('Examples', child: CouponExamples(_draft)),
        const SizedBox(height: Gap.xl),
        PanelGroup(
          children: [
            SwitchRow(
              icon: Icons.power_settings_new_rounded,
              title: 'Active',
              value: _draft.active,
              onChanged: (on) => _edit((c) => c.copyWith(active: on)),
            ),
            if (!_isNew)
              PanelRow(
                icon: Icons.delete_rounded,
                title: 'Delete coupon',
                tone: Tone.bad,
                onTap: () => _delete(live ?? _before!),
              ),
          ],
        ),
      ],
    );
  }
}
