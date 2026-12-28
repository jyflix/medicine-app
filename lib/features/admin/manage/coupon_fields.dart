import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../staff/coupon_words.dart';

// The parts of the form for a coupon. Each one shows the coupon as it stands and tells the page
// about every change.

/// Changes one or more rules of the coupon.
typedef EditCoupon = void Function(Coupon Function(Coupon now) change);

/// How much comes off, and of what kind.
class WorthFields extends StatelessWidget {
  const WorthFields(
    this.draft, {
    super.key,
    required this.percent,
    required this.flat,
    required this.onKind,
    required this.onFlat,
    required this.edit,
  });

  final Coupon draft;
  final TextEditingController percent;

  /// The amount, also while another kind is chosen.
  final Money flat;
  final ValueChanged<CouponKind> onKind;
  final ValueChanged<Money> onFlat;
  final EditCoupon edit;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _Kinds(draft.kind, onKind),
      Unfold(
        child: switch (draft.kind) {
          CouponKind.percent => Padding(
            key: const ValueKey(CouponKind.percent),
            padding: const EdgeInsets.only(top: Gap.m),
            child: _percent(),
          ),
          CouponKind.flat => Padding(
            key: const ValueKey(CouponKind.flat),
            padding: const EdgeInsets.only(top: Gap.m),
            child: MoneyField(
              label: 'Amount off',
              value: flat,
              textInputAction: TextInputAction.next,
              validator: (off) =>
                  off == null || !off.isPositive ? 'Enter how much comes off.' : null,
              onChanged: (off) => onFlat(off ?? Money.zero),
            ),
          ),
          CouponKind.freeDelivery => null,
        },
      ),
    ],
  );

  Widget _percent() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppField(
        label: 'Percent off',
        icon: Icons.percent_rounded,
        controller: percent,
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
        onChanged: (text) => edit((c) => c.copyWith(value: int.tryParse(text) ?? 0)),
      ),
      const SizedBox(height: Gap.m),
      MoneyField(
        label: 'At most, if you like',
        value: draft.maxOff,
        helper: draft.maxOff == null
            ? 'Without a limit, a ${Money.of(5000)} basket gets '
                  '${percentOf(Money.of(5000), draft.value.clamp(0, 100))} off'
            : null,
        validator: (most) =>
            most != null && !most.isPositive ? 'Enter an amount, or leave it out.' : null,
        onChanged: (most) => edit((c) => c.copyWith(maxOff: () => most)),
      ),
    ],
  );
}

/// The kinds beside each other. Without enough room they take as many lines as they need,
/// because nobody chooses what is out of sight.
class _Kinds extends StatelessWidget {
  const _Kinds(this.value, this.onChanged);

  final CouponKind value;
  final ValueChanged<CouponKind> onChanged;

  @override
  Widget build(BuildContext context) {
    final options = [for (final kind in CouponKind.values) Choice(kind, kind.label)];
    return LayoutBuilder(
      builder: (context, box) => box.maxWidth >= 312 * MediaQuery.textScalerOf(context).scale(1)
          ? CapsuleTabs(options: options, value: value, onChanged: onChanged)
          : ChoiceChips(options: options, value: value, onChanged: onChanged, wraps: true),
    );
  }
}

/// The name for the team, and the code customers type.
class NameFields extends StatelessWidget {
  const NameFields({
    super.key,
    required this.title,
    required this.code,
    required this.locked,
    required this.taken,
    required this.onTitle,
    required this.onCode,
    required this.onSuggest,
  });

  final TextEditingController title, code;

  /// Whether the code has been used, so it has to stay.
  final bool locked;

  /// The codes of the other coupons.
  final Set<String> taken;
  final ValueChanged<String> onTitle, onCode;
  final VoidCallback onSuggest;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppField(
        label: 'Name',
        hint: 'Monsoon offer',
        helper: 'Only your team sees it',
        icon: Icons.label_rounded,
        controller: title,
        capitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.next,
        maxLength: 60,
        validator: (name) => name!.trim().isEmpty ? 'Give it a name.' : null,
        onChanged: onTitle,
      ),
      const SizedBox(height: Gap.m),
      AppField(
        label: 'Code',
        hint: 'MONSOON10',
        helper: locked ? null : 'What customers type at the checkout',
        icon: Icons.confirmation_number_rounded,
        controller: code,
        enabled: !locked,
        style: numberStyle(17, weight: FontWeight.w600).copyWith(letterSpacing: 0.6),
        keyboardType: TextInputType.visiblePassword,
        capitalization: TextCapitalization.characters,
        textInputAction: TextInputAction.next,
        inputFormatters: [const _CodeFormatter(), LengthLimitingTextInputFormatter(16)],
        validator: (code) => codeProblem(code!, taken: taken),
        suffix: locked
            ? null
            : RoundButton(
                icon: Icons.auto_awesome_rounded,
                label: 'Suggest a code',
                onTap: onSuggest,
              ),
        onChanged: onCode,
      ),
    ],
  );
}

/// Whose orders it counts for, and how often.
class PeopleFields extends StatelessWidget {
  const PeopleFields(this.draft, this.edit, {super.key});

  final Coupon draft;
  final EditCoupon edit;

  static const _often = [1, 2, 3, 5];

  static String _label(int times) {
    if (times == 0) return 'No limit';
    final words = timesWord(times);
    return words[0].toUpperCase() + words.substring(1);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PanelGroup(
        children: [
          SwitchRow(
            icon: Icons.celebration_rounded,
            title: 'First order only',
            subtitle: 'For customers who have never ordered before',
            value: draft.firstOrderOnly,
            onChanged: (on) => edit((c) => c.copyWith(firstOrderOnly: on)),
          ),
        ],
      ),
      Unfold(
        child: draft.firstOrderOnly
            ? null
            : Padding(
                key: const ValueKey('often'),
                padding: const EdgeInsets.only(top: Gap.s),
                child: ChoiceChips<int>(
                  wraps: true,
                  options: [
                    for (final n in {..._often, if (draft.perUser > 0) draft.perUser, 0})
                      Choice(n, _label(n)),
                  ],
                  value: draft.perUser,
                  onChanged: (n) => edit((c) => c.copyWith(perUser: n)),
                ),
              ),
      ),
      const SizedBox(height: Gap.m),
      MoneyField(
        label: 'Smallest basket',
        value: draft.minOrder.isZero ? null : draft.minOrder,
        helper: draft.minOrder.isZero ? 'Empty for any basket' : null,
        onChanged: (least) => edit((c) => c.copyWith(minOrder: least ?? Money.zero)),
      ),
    ],
  );
}

/// The small print, and a way back to the words that follow the rules.
class SmallPrintField extends StatelessWidget {
  const SmallPrintField({
    super.key,
    required this.text,
    required this.own,
    required this.onChanged,
    required this.onWrite,
  });

  final TextEditingController text;

  /// Whether it says something else than the rules would.
  final bool own;
  final ValueChanged<String> onChanged;
  final VoidCallback onWrite;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      AppField(
        label: 'What customers should know',
        controller: text,
        capitalization: TextCapitalization.sentences,
        maxLines: 4,
        maxLength: 300,
        onChanged: onChanged,
      ),
      Unfold(
        child: !own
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
                  onPressed: onWrite,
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
