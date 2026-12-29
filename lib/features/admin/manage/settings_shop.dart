import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../common/form_parts.dart' show FaultNote;
import '../../common/pickers.dart';
import '../../staff/section.dart';
import '../../staff/settings_parts.dart';
import '../admin_paths.dart';
import '../widgets/bill_head.dart';
import 'days_off.dart';
import 'hours_strip.dart';
import 'settings_draft.dart';

/// Who the shop is and how to reach it.
class ShopFields extends StatelessWidget {
  const ShopFields(this.draft, this.edit, {super.key});

  final SettingsDraft draft;
  final EditSettings edit;

  static String _digits(String phone) => phone.replaceAll(RegExp('[^0-9+]'), '');

  /// The number as it was saved, when the same one is typed again.
  static String _phone(String typed, String saved) =>
      _digits(typed) == _digits(saved) ? saved : typed;

  @override
  Widget build(BuildContext context) {
    final now = draft.now, saved = draft.saved;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Gap.m,
      children: [
        // The name is written on the sign over the door while it is typed.
        Center(child: ShopFront(open: 1, name: now.name, height: 150)),
        const SizedBox(height: Gap.xs),
        Following(
          now.name,
          builder: (text) => AppField(
            label: 'Shop name',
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
          now.privacyUrl,
          builder: (text) => AppField(
            label: 'Privacy policy',
            hint: 'yourshop.com/privacy',
            helper: 'Needed for both app stores',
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

/// What the law wants on every bill, below the top of the bill it is printed on.
class InvoiceFields extends StatelessWidget {
  const InvoiceFields(this.draft, this.edit, {super.key});

  final SettingsDraft draft;
  final EditSettings edit;

  @override
  Widget build(BuildContext context) {
    final now = draft.now;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Gap.m,
      children: [
        BillHead(now, color: context.pal.surface),
        const SizedBox(height: Gap.xs),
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
            icon: Icons.receipt_long_rounded,
            controller: text,
            capitalization: TextCapitalization.characters,
            textInputAction: TextInputAction.done,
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
        const SizedBox(height: Gap.xs),
        PanelGroup(
          children: [
            PanelRow(
              icon: Icons.storefront_rounded,
              title: 'Name & address',
              onTap: () => context.push<void>(AdminPaths.settings(SettingsGroup.shop)).ignore(),
            ),
          ],
        ),
      ],
    );
  }
}

/// When the shop is open: the hours of a day, and the days of a week.
class HoursFields extends StatelessWidget {
  const HoursFields(this.draft, this.edit, {super.key, required this.at});

  final SettingsDraft draft;
  final EditSettings edit;

  /// The time now.
  final DateTime at;

  Future<void> _pick(
    BuildContext context,
    int start,
    ShopSettings Function(ShopSettings s, int minute) set,
  ) async {
    final minute = await pickMinute(context, start % (24 * 60));
    if (minute != null) edit((s) => set(s, minute));
  }

  ShopSettings _allDay(ShopSettings s, {required bool on}) => on
      ? s.copyWith(opensAt: 0, closesAt: 24 * 60)
      : isAllDay(draft.saved)
      ? s.copyWith(opensAt: 8 * 60, closesAt: 22 * 60)
      : s.copyWith(opensAt: draft.saved.opensAt, closesAt: draft.saved.closesAt);

  @override
  Widget build(BuildContext context) {
    final now = draft.now, allDay = isAllDay(now), problem = SettingsRules.hours(now);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          child: HoursStrip(shop: now, now: at),
        ),
        const SizedBox(height: Gap.m),
        PanelGroup(
          children: [
            SwitchRow(
              title: 'Open 24 hours',
              value: allDay,
              onChanged: (on) => edit((s) => _allDay(s, on: on)),
            ),
          ],
        ),
        Unfold(
          child: allDay
              ? null
              : Padding(
                  key: const ValueKey('times'),
                  padding: const EdgeInsets.only(top: Gap.m),
                  child: Row(
                    spacing: Gap.m,
                    children: [
                      Expanded(
                        child: _Time(
                          'Opens',
                          now.opensAt,
                          onTap: () => _pick(
                            context,
                            now.opensAt,
                            (s, m) => s.copyWith(opensAt: m),
                          ).ignore(),
                        ),
                      ),
                      Expanded(
                        child: _Time(
                          now.closesAt < now.opensAt ? 'Closes next day' : 'Closes',
                          now.closesAt,
                          // Midnight at the end of the day is 24:00, not the 0:00 it began with.
                          onTap: () => _pick(
                            context,
                            now.closesAt,
                            (s, m) => s.copyWith(closesAt: m == 0 ? 1440 : m),
                          ).ignore(),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
        const SizedBox(height: Gap.l),
        Section(
          'Open on',
          child: Panel(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: Gap.m),
            child: WeekShutters(
              closed: now.closedWeekdays,
              onChanged: (days) => edit((s) => s.copyWith(closedWeekdays: days)),
            ),
          ),
        ),
        FormField<void>(
          validator: (_) => problem,
          builder: (_) =>
              Unfold(child: problem == null ? null : FaultNote(problem, key: const ValueKey('no'))),
        ),
        PromisedOrders(now, at: at),
      ],
    );
  }
}

/// A time of day in large figures. A tap changes it.
class _Time extends StatelessWidget {
  const _Time(this.label, this.minute, {required this.onTap});

  final String label;
  final int minute;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, time = minuteLabel(minute);
    return Panel(
      onTap: onTap,
      label: '$label, $time',
      padding: const EdgeInsets.fromLTRB(18, 14, 14, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.bodySmall,
                ),
              ),
              Icon(Icons.edit_rounded, size: 18, color: pal.primaryText),
            ],
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(time, style: numberStyle(28, color: pal.ink)),
          ),
        ],
      ),
    );
  }
}
