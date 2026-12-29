import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/leave_guard.dart';
import '../../staff/pulse.dart';
import 'days_off.dart';
import 'save_bar.dart';
import 'settings_draft.dart';
import 'settings_money.dart';
import 'settings_shop.dart';
import 'shop_place.dart' show askShopAddress;

/// How a group of settings is called, and its icon.
extension SettingsGroupLook on SettingsGroup {
  String get title => switch (this) {
    SettingsGroup.shop => 'Shop details',
    SettingsGroup.hours => 'Opening hours',
    SettingsGroup.holidays => 'Holidays',
    SettingsGroup.invoice => 'Invoice & licence',
    SettingsGroup.area => 'Delivery area',
    SettingsGroup.fees => 'Delivery fees',
    SettingsGroup.riders => 'Rider pay',
    SettingsGroup.payments => 'UPI payments',
    SettingsGroup.points => 'Points & invites',
    SettingsGroup.currency => 'Currency',
  };

  IconData get icon => switch (this) {
    SettingsGroup.shop => Icons.storefront_rounded,
    SettingsGroup.hours => Icons.schedule_rounded,
    SettingsGroup.holidays => Icons.event_rounded,
    SettingsGroup.invoice => Icons.receipt_long_rounded,
    SettingsGroup.area => Icons.map_rounded,
    SettingsGroup.fees => Icons.local_shipping_rounded,
    SettingsGroup.riders => Icons.two_wheeler_rounded,
    SettingsGroup.payments => Icons.qr_code_rounded,
    SettingsGroup.points => Icons.card_giftcard_rounded,
    SettingsGroup.currency => Icons.payments_rounded,
  };
}

/// One group of the shop's settings. The bar with the two buttons comes up as soon as something is
/// different.
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage(this.group, {super.key});

  final SettingsGroup group;

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> with MinutePage {
  final _form = GlobalKey<FormState>();
  late final _draft = SettingsDraft(ref.read(shopProvider));

  void _edit(ShopSettings Function(ShopSettings now) change) => setState(() => _draft.edit(change));

  Future<void> _save() async {
    if (!checkForm(_form)) return;
    // Nothing is saved without an address, and a new shop may not have one yet.
    if (widget.group != SettingsGroup.shop && _draft.now.addressLine.trim().isEmpty) {
      final address = await askShopAddress(context);
      if (address == null || !mounted) return;
      _edit((s) => s.copyWith(addressLine: address));
    }
    final before = _draft.saved, after = _draft.now;
    await ref.read(apiProvider).saveSettings(after);
    if (!mounted) return;
    setState(() => _draft.settle(before, after));
    Toast.show(
      context,
      'Saved',
      tone: Tone.good,
      action: 'Undo',
      onAction: () => _putBack(before, after),
      stay: const Duration(seconds: 5),
    );
  }

  /// Takes back what was saved, and nothing that others have changed since.
  Future<void> _putBack(ShopSettings before, ShopSettings after) async {
    final live = ref.read(shopProvider);
    await attempt(
      context,
      () => ref.read(apiProvider).saveSettings(SettingsDraft.merged(live, from: after, to: before)),
      done: 'Changes undone',
    );
  }

  @override
  Widget build(BuildContext context) {
    if (ref.row(Col.settings, 'shop') case final live?) _draft.follow(live);
    return LeaveGuard(
      fields: const [],
      dirty: () => !_draft.isEmpty,
      child: Form(
        key: _form,
        child: AppPage(
          title: widget.group.title,
          bottom: _draft.isEmpty
              ? null
              : SaveBar(onSave: _save, onUndo: () => setState(_draft.reset)),
          // In one piece, so that every field is there when the form is checked.
          children: [Arrive(child: _fields())],
        ),
      ),
    );
  }

  Widget _fields() => switch (widget.group) {
    SettingsGroup.shop => ShopFields(_draft, _edit),
    SettingsGroup.hours => HoursFields(_draft, _edit, at: now),
    SettingsGroup.holidays => HolidayFields(_draft, _edit, at: now),
    SettingsGroup.invoice => InvoiceFields(_draft, _edit),
    SettingsGroup.area => AreaFields(_draft, _edit, today: dayOf(now)),
    SettingsGroup.fees => FeeFields(_draft, _edit),
    SettingsGroup.riders => RiderFields(_draft, _edit),
    SettingsGroup.payments => UpiFields(_draft, _edit),
    SettingsGroup.points => PointsFields(_draft, _edit),
    SettingsGroup.currency => CurrencyFields(_draft, _edit),
  };
}
