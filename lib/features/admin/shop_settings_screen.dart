import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../staff/pulse.dart';
import '../staff/section.dart';
import 'admin_paths.dart';
import 'manage/delivery_area.dart';
import 'manage/hours_strip.dart';
import 'manage/pin_map.dart';
import 'manage/settings_draft.dart';
import 'manage/settings_page.dart';
import 'manage/settings_words.dart';
import 'manage/shop_place.dart';

/// Everything about the shop that can be tuned. Each group of settings has a page of its own, and
/// the hours and the area show what is set in a picture.
class ShopSettingsScreen extends StatelessWidget {
  const ShopSettingsScreen({super.key, this.open = ''});

  /// The name of the group that somebody came for. Any other word opens the list of all groups.
  final String open;

  @override
  Widget build(BuildContext context) => switch (SettingsGroup.values.asNameMap()[open]) {
    final group? => SettingsPage(group),
    null => const _AllSettings(),
  };
}

class _AllSettings extends ConsumerStatefulWidget {
  const _AllSettings();

  @override
  ConsumerState<_AllSettings> createState() => _AllSettingsState();
}

class _AllSettingsState extends ConsumerState<_AllSettings> with MinutePage {
  void _go(SettingsGroup group) => context.push<void>(AdminPaths.settings(group)).ignore();

  @override
  Widget build(BuildContext context) {
    final shop = ref.watch(shopProvider), doors = ref.watch(recentDoorsProvider(dayOf(now)));
    Widget rows(List<SettingsGroup> groups) => PanelGroup(
      children: [
        for (final group in groups)
          PanelRow(
            icon: group.icon,
            title: group.title,
            value: shop.valueOf(group, now),
            onTap: () => _go(group),
          ),
      ],
    );
    return AppPage(
      title: 'Shop settings',
      gap: Gap.xl,
      children: [
        // Nothing else matters before customers can order at all.
        if (!shop.onTheMap)
          Arrive(child: NotOnMap(onTap: () => placeShop(context, ref).ignore()))
        else
          Arrive(
            child: PanelGroup(
              children: [
                SwitchRow(
                  icon: Icons.shopping_bag_rounded,
                  title: 'Accept orders',
                  value: shop.shutterUpOn(now),
                  onChanged: (on) => ref.read(apiProvider).setShopOpen(on),
                ),
              ],
            ),
          ),
        Arrive(
          index: 1,
          child: Section(
            'Shop',
            child: Column(
              spacing: Gap.m,
              children: [
                _Pictured(
                  SettingsGroup.hours,
                  value: shop.valueOf(SettingsGroup.hours, now),
                  onTap: _go,
                  child: HoursStrip(shop: shop, now: now),
                ),
                rows(const [SettingsGroup.shop, SettingsGroup.holidays, SettingsGroup.invoice]),
              ],
            ),
          ),
        ),
        Arrive(
          index: 2,
          child: Section(
            'Delivery',
            child: Column(
              spacing: Gap.m,
              children: [
                if (shop.onTheMap)
                  _Pictured(
                    SettingsGroup.area,
                    value: shop.valueOf(SettingsGroup.area, now),
                    onTap: _go,
                    child: ClipRRect(
                      borderRadius: Corner.medium,
                      child: SizedBox(
                        // So high that the streets are still large enough to be drawn.
                        height: 180,
                        child: IgnorePointer(
                          child: DeliveryArea(shop: shop.at, radiusKm: shop.radiusKm, doors: doors),
                        ),
                      ),
                    ),
                  ),
                rows([
                  if (!shop.onTheMap) SettingsGroup.area,
                  SettingsGroup.fees,
                  SettingsGroup.riders,
                ]),
              ],
            ),
          ),
        ),
        Arrive(
          index: 3,
          child: Section(
            'Payments',
            child: rows(const [
              SettingsGroup.payments,
              SettingsGroup.points,
              SettingsGroup.currency,
            ]),
          ),
        ),
      ],
    );
  }
}

/// A group of settings with a picture of what is set in it.
class _Pictured extends StatelessWidget {
  const _Pictured(this.group, {required this.value, required this.onTap, required this.child});

  final SettingsGroup group;
  final String? value;
  final ValueChanged<SettingsGroup> onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Panel(
    onTap: () => onTap(group),
    label: [group.title, ?value].join(', '),
    padding: const EdgeInsets.only(top: 6, bottom: 18),
    child: Column(
      children: [
        PanelRow(
          icon: group.icon,
          title: group.title,
          subtitle: value,
          trailing: Icon(Icons.chevron_right_rounded, color: context.pal.muted, size: 22),
        ),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 18), child: child),
      ],
    ),
  );
}
