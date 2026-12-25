import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/leave_guard.dart';
import '../staff/pulse.dart';
import '../staff/settings_parts.dart';
import '../staff/words.dart';
import 'manage/save_bar.dart';
import 'manage/settings_draft.dart';
import 'manage/settings_money.dart';
import 'manage/settings_shop.dart';
import 'manage/settings_words.dart';

/// Everything about the shop that can be tuned, in groups that say what is set. The button to
/// save comes up as soon as something is different, and saves all of it at once.
class ShopSettingsScreen extends ConsumerStatefulWidget {
  const ShopSettingsScreen({super.key, this.open = ''});

  /// The name of the group that somebody came for.
  final String open;

  @override
  ConsumerState<ShopSettingsScreen> createState() => _ShopSettingsScreenState();
}

class _ShopSettingsScreenState extends ConsumerState<ShopSettingsScreen> with EveryMinute {
  final _form = GlobalKey<FormState>();
  late final _draft = SettingsDraft(ref.read(shopProvider));

  /// A new shop begins with the group that it cannot do without.
  late final _open = {
    ?SettingsGroup.values.asNameMap()[widget.open] ??
        (_draft.now.onTheMap ? null : SettingsGroup.delivery),
  };

  /// Whether the bar with the button is on the page. It stays until it has gone down.
  bool _barIsUp = false;

  void _edit(ShopSettings Function(ShopSettings now) change) => setState(() => _draft.edit(change));

  void _toggle(SettingsGroup group) =>
      setState(() => _open.contains(group) ? _open.remove(group) : _open.add(group));

  Future<void> _save() async {
    final wrong = SettingsRules.firstWrong(_draft.now);
    if (wrong != null && !_open.contains(wrong)) {
      _toggle(wrong);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
    if (!checkForm(_form)) return;
    final before = _draft.saved, after = _draft.now, words = _draft.words;
    await ref.read(apiProvider).saveSettings(after);
    if (!mounted) return;
    Toast.show(
      context,
      words.length > 3 ? '${words.length} changes saved' : '${asLine(joinWords(words))} saved',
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
      done: 'It is as it was before',
    );
  }

  @override
  Widget build(BuildContext context) {
    if (ref.row(Col.settings, 'shop') case final live?) _draft.follow(live);
    final shop = _draft.now, changed = _draft.groups;
    if (changed.isNotEmpty) _barIsUp = true;
    return LeaveGuard(
      fields: const [],
      dirty: () => !_draft.isEmpty,
      child: Form(
        key: _form,
        child: AppPage(
          title: 'Shop settings',
          bottom: !_barIsUp
              ? null
              : SaveBar(
                  words: _draft.words,
                  onSave: _save,
                  onReset: () => setState(_draft.reset),
                  onGone: () => setState(() => _barIsUp = false),
                ),
          children: [
            // One column, so that every field stays alive while it is out of sight.
            Column(
              children: [
                for (final (i, group) in SettingsGroup.values.indexed)
                  Padding(
                    key: ValueKey(group),
                    padding: const EdgeInsets.only(bottom: Gap.m),
                    child: Arrive(
                      index: i,
                      child: SettingsCard(
                        icon: _icon(group),
                        title: _title(group),
                        summary: shop.summaryOf(group),
                        changed: changed.contains(group),
                        open: _open.contains(group),
                        onTap: () => _toggle(group),
                        side: group == SettingsGroup.hours ? 0 : 18,
                        child: _fields(group),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static IconData _icon(SettingsGroup group) => switch (group) {
    SettingsGroup.shop => Icons.storefront_rounded,
    SettingsGroup.hours => Icons.schedule_rounded,
    SettingsGroup.delivery => Icons.map_rounded,
    SettingsGroup.riders => Icons.two_wheeler_rounded,
    SettingsGroup.points => Icons.card_giftcard_rounded,
    SettingsGroup.currency => Icons.payments_rounded,
  };

  static String _title(SettingsGroup group) => switch (group) {
    SettingsGroup.shop => 'Shop',
    SettingsGroup.hours => 'Hours',
    SettingsGroup.delivery => 'Delivery',
    SettingsGroup.riders => 'Rider pay',
    SettingsGroup.points => 'Points and invites',
    SettingsGroup.currency => 'Currency',
  };

  Widget _fields(SettingsGroup group) => switch (group) {
    SettingsGroup.shop => ShopFields(_draft, _edit),
    SettingsGroup.hours => HoursFields(_draft, _edit, at: now),
    SettingsGroup.delivery => DeliveryFields(_draft, _edit, today: dayOf(now)),
    SettingsGroup.riders => RiderFields(_draft, _edit),
    SettingsGroup.points => PointsFields(_draft, _edit),
    SettingsGroup.currency => CurrencyFields(_draft, _edit),
  };
}
