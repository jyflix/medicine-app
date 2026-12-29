import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../staff/coupon_words.dart' show codeProblem;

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
      CapsuleTabs(
        options: const [
          Choice(CouponKind.percent, 'Percent'),
          Choice(CouponKind.flat, 'Amount'),
          Choice(CouponKind.freeDelivery, 'Free delivery'),
        ],
        value: draft.kind,
        onChanged: onKind,
      ),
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
              validator: (off) => off == null || !off.isPositive ? 'Enter an amount.' : null,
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
          null => 'Enter a percentage.',
          < 1 || > 100 => 'Between 1 and 100.',
          _ => null,
        },
        onChanged: (text) => edit((c) => c.copyWith(value: int.tryParse(text) ?? 0)),
      ),
      const SizedBox(height: Gap.m),
      MoneyField(
        label: 'Maximum discount',
        value: draft.maxOff,
        // Without one a large order may cost the shop more than it earns with it.
        helper: draft.maxOff == null
            ? '${percentOf(_large, draft.value.clamp(0, 100))} off a $_large order'
            : null,
        validator: (most) =>
            most != null && !most.isPositive ? 'Enter an amount, or leave it empty.' : null,
        onChanged: (most) => edit((c) => c.copyWith(maxOff: () => most)),
      ),
    ],
  );

  static final _large = Money.of(5000);
}

/// The name for the team, the code customers type and the terms they read.
class DetailFields extends StatelessWidget {
  const DetailFields({
    super.key,
    required this.title,
    required this.code,
    required this.terms,
    required this.locked,
    required this.ownTerms,
    required this.taken,
    required this.onTitle,
    required this.onCode,
    required this.onTerms,
    required this.onSuggest,
    required this.onWrite,
  });

  final TextEditingController title, code, terms;

  /// Whether the code has been used, so it has to stay.
  final bool locked;

  /// Whether the terms say something else than the rules would.
  final bool ownTerms;

  /// The codes of the other coupons.
  final Set<String> taken;
  final ValueChanged<String> onTitle, onCode, onTerms;

  /// Go back to the code from the name, and to the terms from the rules.
  final VoidCallback onSuggest, onWrite;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: Gap.m,
    children: [
      AppField(
        label: 'Name',
        hint: 'Monsoon offer',
        helper: 'Only your team sees it',
        controller: title,
        capitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.next,
        maxLength: 60,
        validator: (name) => name!.trim().isEmpty ? 'Enter a name.' : null,
        onChanged: onTitle,
      ),
      AppField(
        label: 'Code',
        hint: 'MONSOON10',
        helper: locked ? 'Used already, so it stays' : null,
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
      AppField(
        label: 'Terms',
        controller: terms,
        capitalization: TextCapitalization.sentences,
        maxLines: 4,
        maxLength: 300,
        suffix: ownTerms
            ? RoundButton(icon: Icons.auto_awesome_rounded, label: 'Suggest terms', onTap: onWrite)
            : null,
        onChanged: onTerms,
      ),
    ],
  );
}

/// Which orders it counts for, and how often for the same customer.
class LimitFields extends StatelessWidget {
  const LimitFields(this.draft, this.edit, {super.key});

  final Coupon draft;
  final EditCoupon edit;

  static const _often = [1, 2, 3, 5];

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      MoneyField(
        label: 'Minimum order',
        value: draft.minOrder.isZero ? null : draft.minOrder,
        onChanged: (least) => edit((c) => c.copyWith(minOrder: least ?? Money.zero)),
      ),
      const SizedBox(height: Gap.m),
      PanelGroup(
        children: [
          SwitchRow(
            icon: Icons.celebration_rounded,
            title: 'First order only',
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
                padding: const EdgeInsets.only(top: Gap.l),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: Gap.xs,
                  children: [
                    Text('Uses per customer', style: context.text.titleSmall),
                    ChoiceChips<int>(
                      // Digits, so that all of them are beside each other with every size of the
                      // letters.
                      options: [
                        for (final n in {..._often, if (draft.perUser > 0) draft.perUser})
                          Choice(n, '$n'),
                        const Choice(0, 'No limit'),
                      ],
                      value: draft.perUser,
                      onChanged: (n) => edit((c) => c.copyWith(perUser: n)),
                    ),
                  ],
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
