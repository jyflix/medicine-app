import 'package:pharmacy_core/pharmacy_core.dart' show Paths;

import 'manage/settings_draft.dart' show SettingsGroup;

/// Pages of the admin that only this app leads to. Those a notice can open are in `Paths`.
abstract final class AdminPaths {
  /// The inbox with the questions of customers, riders and shopkeepers.
  static const tickets = '/a/tickets';

  /// What all customers have in their wallets.
  static const wallets = '/a/wallets';

  /// The message that says that the shop is closed on [day].
  static String closedNews(DateTime day) =>
      '${Paths.adminBroadcast}?closed=${day.toIso8601String().split('T').first}';

  /// The settings of the shop with one group open already.
  static String settings(SettingsGroup group) => '${Paths.adminSettings}?open=${group.name}';
}
