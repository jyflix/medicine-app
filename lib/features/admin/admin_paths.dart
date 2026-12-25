import 'package:pillion_core/pillion_core.dart' show Paths;

import 'manage/settings_draft.dart' show SettingsGroup;

/// Pages of the admin that only this app leads to. Those a notice can open are in `Paths`.
abstract final class AdminPaths {
  static const tickets = '/a/tickets';
  static const wallets = '/a/wallets';

  /// The settings of the shop with one group open already.
  static String settings(SettingsGroup group) => '${Paths.adminSettings}?open=${group.name}';
}
