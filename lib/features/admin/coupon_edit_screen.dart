import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../care/widgets/form_parts.dart';
import 'manage/coupon_dates.dart';
import 'manage/coupon_examples.dart';
import 'manage/coupon_reads.dart';
import 'manage/coupon_words.dart';
import 'manage/live_ticket.dart';
import 'widgets/pulse.dart';

/// Makes a coupon, or changes one. The ticket at the top is printed while you type.
class CouponEditScreen extends ConsumerStatefulWidget {
  const CouponEditScreen({super.key, this.id});

  /// Null for a new coupon.
  final String? id;

  @override
  ConsumerState<CouponEditScreen> createState() => _CouponEditScreenState();
}

class _CouponEditScreenState extends ConsumerState<CouponEditScreen> with EveryMinute {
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
    setState(() => _leaving = true);
    Navigator.pop(context);
    Toast.show(context, _savedWords(coupon), tone: Tone.good);
  }

  String _savedWords(Coupon c) => !c.active
      ? '${c.code} is saved and switched off'
      : switch (c.stageOn(now)) {
          CouponStage.running => '${c.code} is running',
          CouponStage.scheduled => '${c.code} starts ${dayInside(c.startsAt, now)}',
          CouponStage.ended => '${c.code} is saved. Its last day is over',
        };

  Future<void> _delete(Coupon coupon) async {
    final banners = bannersFor(coupon, ref.read(backendProvider).db.all(Col.promos));
    final sure = await askFirst(
      context,
      title: 'Delete ${coupon.code}?',
      body: [
        'Nobody can use it after this.',
        if (coupon.used > 0) 'Orders that already used it keep their price.',
        if (banners > 0) 'Banners that lead to it are taken down.',
      ].join(' '),
      confirm: 'Delete coupon',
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
    Navigator.pop(context);
    Toast.show(context, '${coupon.code} is deleted');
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
        back: 'See all coupons',
        onBack: () => context.canPop() ? context.pop() : context.go(Paths.adminCoupons),
      );
    }
    final used = live?.used ?? 0;
    return LeaveGuard(
      dirty: _dirty,
      child: Form(
        key: _form,
        child: AppPage(
          title: _isNew ? 'New coupon' : 'Edit coupon',
          bottom: CapsuleButton(label: 'Save coupon', celebrate: false, onPressed: _save),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LiveTicket(_draft, now: now),
                Ask('What does it give?', child: _gives()),
                Ask(
                  'What is it called?',
                  hint: used > 0
                      ? 'It was used ${timesWord(used)}, so its code has to stay.'
                      : null,
                  child: _names(locked: used > 0),
                ),
                Ask('Who can use it?', child: _people()),
                Ask(
                  'When does it run?',
                  child: CouponDates(
                    coupon: _draft,
                    now: now,
                    onChanged: (from, to) => _edit((c) => c.copyWith(startsAt: from, endsAt: to)),
                  ),
                ),
                Ask(
                  'Words on the ticket',
                  hint: _ownWords ? null : 'They follow what you choose above.',
                  child: _words(),
                ),
                Ask('In short', child: CouponExamples(_draft, now: now)),
                const SizedBox(height: Gap.l),
                PanelGroup(
                  children: [
                    SwitchRow(
                      icon: Icons.power_settings_new_rounded,
                      title: 'Switched on',
                      subtitle: _draft.active
                          ? 'Customers can use it on the days above'
                          : 'Nobody can use it until you switch it on',
                      value: _draft.active,
                      onChanged: (on) => _edit((c) => c.copyWith(active: on)),
                    ),
                    if (!_isNew)
                      PanelRow(
                        icon: Icons.delete_rounded,
                        title: 'Delete coupon',
                        tone: Tone.bad,
                        onTap: () => _delete(live ?? _before),
                      ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _gives() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      CapsuleTabs(
        options: [for (final kind in CouponKind.values) Choice(kind, kind.label)],
        value: _draft.kind,
        onChanged: _setKind,
      ),
      Unfold(
        child: switch (_draft.kind) {
          CouponKind.percent => Padding(
            key: const ValueKey(CouponKind.percent),
            padding: const EdgeInsets.only(top: Gap.m),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppField(
                  label: 'Percent off',
                  icon: Icons.percent_rounded,
                  controller: _percent,
                  style: numberStyle(17, weight: FontWeight.w600),
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.next,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(3),
                  ],
                  validator: (text) => switch (int.tryParse(text ?? '')) {
                    null => 'Enter how much comes off.',
                    < 1 || > 100 => 'Between 1 and 100.',
                    _ => null,
                  },
                  onChanged: (text) => _edit((c) => c.copyWith(value: int.tryParse(text) ?? 0)),
                ),
                const SizedBox(height: Gap.m),
                MoneyField(
                  label: 'At most, if you like',
                  value: _draft.maxOff,
                  helper: _draft.maxOff == null
                      ? 'Without a limit, a ${Money.of(5000)} basket gets '
                            '${percentOf(Money.of(5000), _draft.value.clamp(0, 100))} off'
                      : null,
                  validator: (most) =>
                      most != null && !most.isPositive ? 'Enter an amount, or leave it out.' : null,
                  onChanged: (most) => _edit((c) => c.copyWith(maxOff: () => most)),
                ),
              ],
            ),
          ),
          CouponKind.flat => Padding(
            key: const ValueKey(CouponKind.flat),
            padding: const EdgeInsets.only(top: Gap.m),
            child: MoneyField(
              label: 'Amount off',
              value: _flat,
              textInputAction: TextInputAction.next,
              validator: (off) =>
                  off == null || !off.isPositive ? 'Enter how much comes off.' : null,
              onChanged: (off) {
                _flat = off ?? Money.zero;
                _edit((c) => c.copyWith(value: _flat.minor));
              },
            ),
          ),
          CouponKind.freeDelivery => null,
        },
      ),
    ],
  );

  Widget _names({required bool locked}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppField(
        label: 'Name',
        hint: 'Monsoon offer',
        helper: 'Only your team sees it',
        icon: Icons.label_rounded,
        controller: _title,
        capitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.next,
        maxLength: 60,
        validator: (name) => name!.trim().isEmpty ? 'Give it a name.' : null,
        onChanged: (name) => _edit((c) => c.copyWith(title: name)),
      ),
      const SizedBox(height: Gap.m),
      AppField(
        label: 'Code',
        hint: 'MONSOON10',
        helper: locked ? null : 'What customers type at the checkout',
        icon: Icons.confirmation_number_rounded,
        controller: _code,
        enabled: !locked,
        style: numberStyle(17, weight: FontWeight.w600).copyWith(letterSpacing: 0.6),
        keyboardType: TextInputType.visiblePassword,
        capitalization: TextCapitalization.characters,
        textInputAction: TextInputAction.next,
        inputFormatters: [const _CodeFormatter(), LengthLimitingTextInputFormatter(16)],
        validator: (code) => codeProblem(code!, taken: _taken),
        suffix: locked
            ? null
            : RoundButton(
                icon: Icons.auto_awesome_rounded,
                label: 'Suggest a code',
                onTap: _suggest,
              ),
        onChanged: (code) {
          _ownCode = code.isNotEmpty;
          setState(() => _draft = _draft.copyWith(code: code));
        },
      ),
    ],
  );

  static const _often = [1, 2, 3, 5, 0];

  Widget _people() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PanelGroup(
        children: [
          SwitchRow(
            icon: Icons.celebration_rounded,
            title: 'First order only',
            subtitle: 'For customers who have never ordered before',
            value: _draft.firstOrderOnly,
            onChanged: (on) => _edit((c) => c.copyWith(firstOrderOnly: on)),
          ),
        ],
      ),
      Unfold(
        child: _draft.firstOrderOnly
            ? null
            : Padding(
                key: const ValueKey('often'),
                padding: const EdgeInsets.only(top: Gap.s),
                child: ChoiceChips<int>(
                  wraps: true,
                  options: [
                    for (final n in {..._often.take(4), if (_draft.perUser > 0) _draft.perUser, 0})
                      Choice(n, n == 0 ? 'No limit' : _asLabel(timesWord(n))),
                  ],
                  value: _draft.perUser,
                  onChanged: (n) => _edit((c) => c.copyWith(perUser: n)),
                ),
              ),
      ),
      const SizedBox(height: Gap.m),
      MoneyField(
        label: 'Smallest basket',
        value: _draft.minOrder.isZero ? null : _draft.minOrder,
        helper: _draft.minOrder.isZero ? 'Empty for any basket' : null,
        onChanged: (least) => _edit((c) => c.copyWith(minOrder: least ?? Money.zero)),
      ),
    ],
  );

  static String _asLabel(String words) => words[0].toUpperCase() + words.substring(1);

  Widget _words() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      AppField(
        hint: 'What customers should know',
        controller: _details,
        capitalization: TextCapitalization.sentences,
        maxLines: 4,
        maxLength: 300,
        onChanged: (words) {
          _ownWords = true;
          setState(() => _draft = _draft.copyWith(details: words));
        },
      ),
      Unfold(
        child: _draft.details.trim() == smallPrint(_draft)
            ? null
            : Padding(
                key: const ValueKey('write'),
                padding: const EdgeInsets.only(top: Gap.s),
                child: CapsuleButton(
                  label: 'Write it for me',
                  icon: Icons.auto_awesome_rounded,
                  tone: ButtonTone.soft,
                  small: true,
                  expand: false,
                  onPressed: _write,
                ),
              ),
      ),
    ],
  );
}

/// Capital letters and digits, and nothing else.
class _CodeFormatter extends TextInputFormatter {
  const _CodeFormatter();

  static final _other = RegExp('[^A-Z0-9]');

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    String clean(String text) => text.toUpperCase().replaceAll(_other, '');
    final cursor = newValue.selection.isValid ? newValue.selection.end : newValue.text.length;
    return TextEditingValue(
      text: clean(newValue.text),
      selection: TextSelection.collapsed(offset: clean(newValue.text.substring(0, cursor)).length),
    );
  }
}
