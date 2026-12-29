import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/form_parts.dart' show FaultNote;
import '../../common/pickers.dart';
import '../../staff/settings_parts.dart';
import 'days_off.dart';
import 'hours_strip.dart';
import 'settings_draft.dart';

/// Who the shop is, how to reach it and where its money goes.
class ShopFields extends StatefulWidget {
  const ShopFields(this.draft, this.edit, {super.key});

  final SettingsDraft draft;
  final EditSettings edit;

  @override
  State<ShopFields> createState() => _ShopFieldsState();
}

class _ShopFieldsState extends State<ShopFields> {
  /// Whether somebody asked for the test code. It also shows when the UPI ID has changed.
  bool _test = false;

  static String _digits(String phone) => phone.replaceAll(RegExp('[^0-9+]'), '');

  /// The number as it was saved, when the same one is typed again.
  static String _phone(String typed, String saved) =>
      _digits(typed) == _digits(saved) ? saved : typed;

  @override
  Widget build(BuildContext context) {
    final now = widget.draft.now, saved = widget.draft.saved, edit = widget.edit;
    final canPay = now.upiId.isNotEmpty && isUpiId(now.upiId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Gap.m,
      children: [
        Following(
          now.name,
          builder: (text) => AppField(
            label: 'Name',
            icon: Icons.storefront_rounded,
            controller: text,
            capitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            maxLength: 60,
            validator: SettingsRules.name,
            onChanged: (name) => edit((s) => s.copyWith(name: name)),
          ),
        ),
        Following(
          now.tagline,
          builder: (text) => AppField(
            label: 'Tagline',
            icon: Icons.short_text_rounded,
            controller: text,
            capitalization: TextCapitalization.sentences,
            maxLines: 2,
            maxLength: 120,
            onChanged: (tagline) => edit((s) => s.copyWith(tagline: tagline)),
          ),
        ),
        Following(
          now.phone,
          show: phoneLabel,
          builder: (text) => PhoneField(
            label: 'Phone',
            helper: 'Customers and riders call it',
            controller: text,
            textInputAction: TextInputAction.next,
            validator: SettingsRules.phone,
            onChanged: (phone) => edit((s) => s.copyWith(phone: _phone(phone, saved.phone))),
          ),
        ),
        Following(
          now.whatsapp,
          show: phoneLabel,
          builder: (text) => PhoneField(
            label: 'WhatsApp',
            helper: 'Leave it empty if the shop does not use it',
            controller: text,
            textInputAction: TextInputAction.next,
            validator: SettingsRules.whatsapp,
            onChanged: (phone) => edit((s) => s.copyWith(whatsapp: _phone(phone, saved.whatsapp))),
          ),
        ),
        Following(
          now.email,
          builder: (text) => AppField(
            label: 'Email',
            icon: Icons.mail_rounded,
            controller: text,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            maxLength: 254,
            validator: SettingsRules.email,
            onChanged: (email) => edit((s) => s.copyWith(email: email)),
          ),
        ),
        Following(
          now.addressLine,
          builder: (text) => AppField(
            label: 'Address',
            icon: Icons.place_rounded,
            controller: text,
            capitalization: TextCapitalization.words,
            maxLines: 3,
            maxLength: 200,
            validator: SettingsRules.address,
            onChanged: (address) => edit((s) => s.copyWith(addressLine: address)),
          ),
        ),
        Following(
          now.licenceNo,
          builder: (text) => AppField(
            label: 'Drug licence',
            icon: Icons.verified_rounded,
            controller: text,
            capitalization: TextCapitalization.characters,
            textInputAction: TextInputAction.next,
            maxLength: 60,
            onChanged: (licence) => edit((s) => s.copyWith(licenceNo: licence)),
          ),
        ),
        Following(
          now.gstin,
          builder: (text) => AppField(
            label: 'GSTIN',
            helper: 'Printed on every invoice, like the licence',
            icon: Icons.receipt_long_rounded,
            controller: text,
            capitalization: TextCapitalization.characters,
            textInputAction: TextInputAction.next,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9-]')),
              TextInputFormatter.withFunction(
                (_, next) => next.copyWith(text: next.text.toUpperCase()),
              ),
              LengthLimitingTextInputFormatter(20),
            ],
            onChanged: (gstin) => edit((s) => s.copyWith(gstin: gstin)),
          ),
        ),
        Following(
          now.upiId,
          builder: (text) => AppField(
            label: 'UPI ID',
            hint: 'yourshop@bank',
            helper: 'Customers pay to it at the door and at the counter',
            icon: Icons.qr_code_rounded,
            controller: text,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            maxLength: 100,
            validator: SettingsRules.upi,
            onChanged: (upi) => edit((s) => s.copyWith(upiId: upi.trim())),
          ),
        ),
        Unfold(
          child: !canPay
              ? null
              : _test || now.upiId != saved.upiId
              ? _UpiTest(now, key: const ValueKey('test'))
              : Center(
                  key: const ValueKey('ask'),
                  child: CapsuleButton(
                    label: 'Try it with a test code',
                    icon: Icons.qr_code_2_rounded,
                    tone: ButtonTone.soft,
                    small: true,
                    expand: false,
                    onPressed: () => setState(() => _test = true),
                  ),
                ),
        ),
        Following(
          now.privacyUrl,
          builder: (text) => AppField(
            label: 'Privacy policy',
            hint: 'yourshop.com/privacy',
            helper:
                'A web page that says what you do with people’s details. Both app stores ask '
                'for one. Without it, the app shows a page of its own.',
            icon: Icons.policy_rounded,
            controller: text,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            maxLength: 300,
            validator: SettingsRules.privacy,
            onChanged: (page) => edit((s) => s.copyWith(privacyUrl: page.trim())),
          ),
        ),
      ],
    );
  }
}

/// A code to scan with one's own phone, to see where the money would go.
class _UpiTest extends StatelessWidget {
  const _UpiTest(this.shop, {super.key});

  final ShopSettings shop;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      UpiQr(
        upiUri(upiId: shop.upiId, name: shop.name, amount: Money.of(1), note: 'Test'),
        size: 208,
        label: 'Test code for ${shop.upiId}',
      ),
      const SizedBox(height: Gap.s),
      Text(
        'Scan it with your own UPI app. It asks for ${Money.of(1)}, and the name it shows has '
        'to be yours.',
        textAlign: TextAlign.center,
        style: context.text.bodySmall,
      ),
    ],
  );
}

/// When the shop is open.
class HoursFields extends ConsumerWidget {
  const HoursFields(this.draft, this.edit, {super.key, required this.at});

  final SettingsDraft draft;
  final EditSettings edit;

  /// The time now.
  final DateTime at;

  /// The rows reach from edge to edge, so the rest keeps its own distance.
  static const _side = EdgeInsets.symmetric(horizontal: 18);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = draft.now, allDay = isAllDay(now);
    final problem = SettingsRules.hours(now);
    Future<void> pick(int start, ShopSettings Function(ShopSettings s, int minute) set) async {
      final minute = await pickMinute(context, start % (24 * 60));
      if (minute != null) edit((s) => set(s, minute));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: _side,
          child: HoursStrip(shop: now, now: at),
        ),
        const SizedBox(height: Gap.s),
        Column(
          children: [
            SwitchRow(
              title: 'Open day and night',
              value: allDay,
              onChanged: (on) => edit(
                (s) => on
                    ? s.copyWith(opensAt: 0, closesAt: 24 * 60)
                    : isAllDay(draft.saved)
                    ? s.copyWith(opensAt: 8 * 60, closesAt: 22 * 60)
                    : s.copyWith(opensAt: draft.saved.opensAt, closesAt: draft.saved.closesAt),
              ),
            ),
            const _Line(),
            if (!allDay) ...[
              PanelRow(
                title: 'Opens',
                value: minuteLabel(now.opensAt),
                onTap: () => pick(now.opensAt, (s, m) => s.copyWith(opensAt: m)),
              ),
              const _Line(),
              PanelRow(
                title: 'Closes',
                value: minuteLabel(now.closesAt),
                // Midnight at the end of the day is 24:00, not the 0:00 it began with.
                onTap: () => pick(now.closesAt, (s, m) => s.copyWith(closesAt: m == 0 ? 1440 : m)),
              ),
              const _Line(),
            ],
            SwitchRow(
              title: 'Taking orders for right now',
              subtitle: 'Switch it off for a break. This works at once',
              value: draft.saved.shutterUpOn(at),
              onChanged: (on) => ref.read(apiProvider).setShopOpen(on),
            ),
          ],
        ),
        if (problem == null && !allDay)
          Padding(
            padding: _side + const EdgeInsets.only(top: Gap.s),
            child: InWords(
              '${hoursNote(now)} Outside these hours customers can still order for a later time.',
            ),
          ),
        DaysOffFields(draft, edit, at: at),
        FormField<void>(
          validator: (_) => problem,
          builder: (field) => Padding(
            padding: _side,
            child: Unfold(
              child: problem == null ? null : FaultNote(problem, key: const ValueKey('no')),
            ),
          ),
        ),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line();

  @override
  Widget build(BuildContext context) => const Divider(indent: 18, endIndent: 18);
}
