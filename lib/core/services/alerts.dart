// Notifications on the phone, in three parts: what they say and when they come, how the phone is
// given them, and how people are asked whether they want them.

import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:timezone/timezone.dart' as tz;

import '../art/spot_art.dart';
import '../brand.dart';
import '../dose_languages.dart';
import '../state/reads.dart';
import '../state/settings.dart';
import '../state/store.dart';
import '../theme/app_theme.dart';
import '../widgets/capsule_button.dart';
import '../widgets/motion.dart';
import '../widgets/sheet.dart';
import '../widgets/toast.dart';
import 'haptics.dart';

/// The app's notifications. Tests override this with [SilentAlerts].
final alertsProvider = Provider<Alerts>(
  (ref) => switch (defaultTargetPlatform) {
    TargetPlatform.android || TargetPlatform.iOS when !kIsWeb => PhoneAlerts(),
    _ => SilentAlerts(),
  },
);

/// Keeps the phone's medicine reminders equal to those of the person who is signed in, and
/// clears them when nobody is.
///
/// Watch it once, at the root of the app. Invalidate it each time the app comes back to the
/// front: that moves the 7 days along, and picks up a new time zone.
final reminderAlertsProvider = Provider<void>((ref) {
  final alerts = ref.watch(alertsProvider);
  final person = ref.watch(sessionProvider.select((s) => s?.userId));
  final last = ref.watch(_lastPersonProvider);
  // Nothing about one person stays on the phone for the next.
  if (person == null || (last.value != null && last.value != person)) alerts.clear().ignore();
  last.value = person;
  final me = ref.watch(meProvider);
  if (person == null || me == null) return; // Signed out, or still loading.
  alerts
      .syncReminders(
        [...ref.rows(Col.reminders).where((r) => r.userId == me.id)],
        ref.watch(clockProvider)(),
        logs: ref.rows(Col.doses),
        names: {for (final p in me.patients) p.id: p.name},
        reads: readersOf(me),
        private: ref.watch(settingsProvider.select((s) => s.privateAlerts)),
      )
      .ignore();
});

/// Whose news the phone may be showing.
final _lastPersonProvider = Provider((ref) => ValueNotifier<String?>(null));

/// What the phone says about notifications from this app.
enum AlertAccess {
  granted,

  /// Not now. The phone may be asked again.
  denied,

  /// The phone no longer asks. Only its settings can turn them on.
  blocked,
}

/// Whether this phone may show notifications. Invalidate it each time the app comes back to the
/// front, because it can be changed in the settings of the phone.
final alertAccessProvider = FutureProvider<AlertAccess>(
  (ref) => ref.watch(alertsProvider).access(),
);

/// Notifications on the phone itself: news while the app is out of sight, and reminders to
/// take a medicine that ring even when the app is closed.
///
/// Nothing here throws. A phone that cannot notify never gets in the way of the app.
/// To ask for permission, use [askForAlerts], which says why first.
abstract interface class Alerts {
  /// Call once when the app starts. [onOpen] gets the route of a notification that was
  /// tapped, also when that tap is what started the app.
  Future<void> init({required void Function(String route) onOpen});

  /// Whether notifications may be shown. With [ask] the phone puts the question to the
  /// person, if it still can. Without it, a no is always [AlertAccess.denied].
  Future<AlertAccess> access({bool ask = false});

  /// Whether reminders may come on the exact minute. Some Android phones hold them back to
  /// save battery until the person allows it, on a settings page that [ask] opens.
  Future<bool> exact({bool ask = false});

  /// Opens this app's notification settings on the phone.
  Future<void> openSettings();

  /// Shows [notice], unless the app is on screen, where it shows its own news. With
  /// [private] the words give away no medicine and no message, see [noticeWords].
  ///
  /// With [rings] it comes with the sound of the bell for new work, and rings again each time
  /// it is shown.
  Future<void> show(Notice notice, {bool private = false, bool rings = false});

  /// Takes down what the phone still shows of the notices with these [ids], because they were
  /// read by now, here or elsewhere.
  Future<void> settle(Iterable<String> ids);

  /// Makes the reminders the phone holds equal to the doses of the next 7 days, see
  /// [planReminders]. Call it whenever something about them may have changed: only the
  /// differences are sent to the phone.
  ///
  /// A reminder that is on show goes away once its doses are taken or skipped, so that
  /// nobody takes a medicine twice because of it.
  Future<void> syncReminders(
    List<Reminder> reminders,
    DateTime now, {
    List<DoseLog> logs = const [],
    Map<String, String> names = const {},
    Map<String, DoseLanguage> reads = const {},
    bool private = false,
  });

  /// Takes away every notification and reminder. For when someone signs out.
  Future<void> clear();
}

// ── What to say, and when ───────────────────────────────────────────────────

/// One reminder for the phone to show. Its `at` is a local time.
typedef PlannedAlert = ({int id, DateTime at, String title, String body});

/// Works out which reminders the phone should hold from [now] on: every dose of the next
/// [days] days, soonest first, at most [limit] of them, because an iPhone keeps only 64.
///
/// Doses in the same minute share one reminder. [logs] leaves out doses that were already
/// taken or skipped. [names] maps the ids of family members to their names, and [reads] to the
/// language that their doses are written in once more. With [private] no medicine and no person is
/// named.
List<PlannedAlert> planReminders(
  List<Reminder> reminders,
  DateTime now, {
  List<DoseLog> logs = const [],
  Map<String, String> names = const {},
  Map<String, DoseLanguage> reads = const {},
  bool private = false,
  int days = 7,
  int limit = 60,
}) {
  final due = SplayTreeMap<DateTime, List<Reminder>>();
  // Looks a week further than asked, to know whether anything follows.
  for (final (r, at) in _openDoses(reminders, logs, now, from: 0, to: days + 7)) {
    if (at.isAfter(now)) due.update(at, (all) => all..add(r), ifAbsent: () => [r]);
  }
  final end = DateTime(now.year, now.month, now.day + days, now.hour, now.minute, now.second);
  final moments = due.keys.takeWhile((at) => !at.isAfter(end)).take(limit).toList();
  return [
    for (final at in moments)
      _remind(
        at,
        due[at]!,
        names,
        reads,
        private: private,
        // The phone runs dry after this one, unless the app is opened before.
        last: at == moments.last && due.length > moments.length,
      ),
  ];
}

/// The ids of reminders that rang in the last day and still ask for something.
///
/// Any other one is out of date: its doses are taken or skipped, or the reminder was changed.
Set<int> ringingReminders(
  List<Reminder> reminders,
  DateTime now, {
  List<DoseLog> logs = const [],
}) => {
  for (final (_, at) in _openDoses(reminders, logs, now, from: -1, to: 0))
    if (!at.isAfter(now) && now.difference(at).inHours < 24) _idAt(at),
};

/// The doses that were not taken or skipped, [from] so many days after [now] until [to].
Iterable<(Reminder, DateTime)> _openDoses(
  List<Reminder> reminders,
  List<DoseLog> logs,
  DateTime now, {
  required int from,
  required int to,
}) sync* {
  final answers = <(String, DateTime), List<DoseLog>>{};
  for (final l in logs) {
    (answers[(l.reminderId, dayOf(l.dueAt))] ??= []).add(l);
  }
  for (var i = from; i <= to; i++) {
    final day = DateTime(now.year, now.month, now.day + i);
    for (final r in reminders) {
      for (final at in r.openOn(day, answers[(r.id, day)] ?? const [])) {
        yield (r, at);
      }
    }
  }
}

/// Reminders count up from here by the minute they are for, so the same dose always has the
/// same number. Notices stay below it.
const _firstDose = 0x40000000;

/// Counts the minutes on the clock, so it stays the same in another time zone.
int _idAt(DateTime at) =>
    _firstDose +
    DateTime.utc(at.year, at.month, at.day, at.hour, at.minute).millisecondsSinceEpoch ~/
        Duration.millisecondsPerMinute;

PlannedAlert _remind(
  DateTime at,
  List<Reminder> due,
  Map<String, String> names,
  Map<String, DoseLanguage> reads, {
  required bool private,
  required bool last,
}) {
  const keep = 'keep your reminders coming';
  String details(Reminder r) => [
    r.dose.trim(),
    if (r.meal != MealTiming.any) r.meal.label.toLowerCase(),
  ].where((s) => s.isNotEmpty).join(', ');
  // The same once more, for somebody who is not sure in English.
  String? again(Reminder r) => switch (reads[r.patientId]) {
    null => null,
    final language => dueNowIn(language, r),
  };
  String called(Reminder r) => switch (names[r.patientId]) {
    final name? => '${r.medicine} for $name',
    null => r.medicine,
  };

  final (title, lines) = switch (due) {
    _ when private => (
      due.length == 1 ? 'Time for your medicine' : 'Time for your medicines',
      ['Open the app to see what to take${last ? ', and to $keep' : ''}.'],
    ),
    [final r] => ('Time for ${called(r)}', [details(r), ?again(r)]),
    _ => (
      'Time for ${due.length} medicines',
      [
        for (final r in due) ...[
          [called(r), details(r)].where((s) => s.isNotEmpty).join(', '),
          ?again(r),
        ],
      ],
    ),
  };
  return (
    id: _idAt(at),
    at: at,
    title: title,
    body: [
      for (final line in lines)
        if (line.isNotEmpty) line,
      if (last && !private) 'Open the app to $keep.',
    ].join('\n'),
  );
}

/// What a notice says on the lock screen. When [private], nothing that could name a medicine
/// or quote a message is left.
({String title, String body}) noticeWords(Notice notice, {bool private = false}) {
  if (!private) return (title: notice.title, body: notice.body);
  final title = switch (notice.kind) {
    // A recall. Nobody may take it for one more step of an order.
    NoticeKind.order when notice.title.contains(' from batch ') =>
      'Important news about a medicine you bought',
    // The order's number, or a rider at the door, says nothing about what is in the bag. The
    // numbers begin at P-1001, while a medicine may well be called B-12.
    NoticeKind.order when !notice.title.contains(RegExp(r'\bP-\d{4}|at your door')) =>
      'News about your order',
    NoticeKind.reminder => 'News about your medicines',
    NoticeKind.chat => 'You have a new message',
    NoticeKind.stock => 'News about the stock',
    _ => notice.title,
  };
  return (title: title, body: '');
}

/// The kinds of notifications. In the settings of an Android phone people can switch each of them
/// off by itself, and an iPhone stacks those of one kind.
enum _Channel {
  doses(
    'Medicine reminders',
    'When to take a medicine',
    Importance.max,
    AndroidNotificationCategory.reminder,
    InterruptionLevel.timeSensitive,
  ),
  refills(
    'Refills',
    'When a medicine is running out, and when it is time to order it again',
    Importance.high,
    AndroidNotificationCategory.reminder,
    InterruptionLevel.active,
  ),

  /// Apart from the orders below, so that the phone of a customer never rings.
  work(
    'New orders and jobs',
    'Rings for the people at work when an order, a prescription or a delivery waits for them',
    Importance.max,
    AndroidNotificationCategory.status,
    InterruptionLevel.timeSensitive,
    // Made by tool/bell.py.
    sound: 'new_work',
  ),
  orders(
    'Orders and deliveries',
    'Each step of an order, and prescriptions',
    Importance.high,
    AndroidNotificationCategory.status,
    InterruptionLevel.active,
  ),
  messages(
    'Messages',
    'Replies from the pharmacy, customers and riders',
    Importance.high,
    AndroidNotificationCategory.message,
    InterruptionLevel.active,
  ),
  stock(
    'Stock',
    'Products that are running low on the shelf',
    Importance.defaultImportance,
    AndroidNotificationCategory.status,
    InterruptionLevel.active,
  ),
  account(
    'Wallet and account',
    'Refunds, payments, and news for the team',
    Importance.defaultImportance,
    AndroidNotificationCategory.status,
    InterruptionLevel.active,
  ),
  offers(
    'Offers',
    'Discounts and news from the pharmacy',
    Importance.low,
    AndroidNotificationCategory.recommendation,
    InterruptionLevel.passive,
  );

  const _Channel(this.title, this.about, this.importance, this.category, this.level, {this.sound});

  factory _Channel.of(NoticeKind kind) => switch (kind) {
    // The doses themselves are no notices, the phone keeps those by itself.
    NoticeKind.reminder => refills,
    NoticeKind.order || NoticeKind.prescription => orders,
    NoticeKind.chat => messages,
    NoticeKind.stock => stock,
    NoticeKind.wallet || NoticeKind.account || NoticeKind.system => account,
    NoticeKind.offer => offers,
  };

  final String title, about;
  final Importance importance;
  final AndroidNotificationCategory category;
  final InterruptionLevel level;

  /// A sound file of the app. Null for the sound that the phone gives every app.
  final String? sound;

  NotificationDetails details(String body) => NotificationDetails(
    android: AndroidNotificationDetails(
      name,
      title,
      channelDescription: about,
      importance: importance,
      priority: importance.value < Importance.high.value ? Priority.defaultPriority : Priority.high,
      category: category,
      color: Pal.of(Role.customer, Brightness.light).primary,
      sound: sound == null ? null : RawResourceAndroidNotificationSound(sound),
      // Opens up to show every line when several medicines are due.
      styleInformation: body.isEmpty ? null : BigTextStyleInformation(body),
    ),
    iOS: DarwinNotificationDetails(
      threadIdentifier: name,
      interruptionLevel: level,
      sound: sound == null ? null : '$sound.wav',
    ),
  );
}

// ── The phone ───────────────────────────────────────────────────────────────

/// The real thing, for Android and iPhone.
final class PhoneAlerts implements Alerts {
  final _plugin = FlutterLocalNotificationsPlugin();
  void Function(String route)? _onOpen;
  Future<void>? _started;

  /// Work on what the phone holds waits its turn here. Reminders that are no longer the
  /// newest by then are skipped.
  Future<void> _line = Future.value();
  int _turn = 0;

  /// Whether the phone's own list of what it holds can be relied on.
  late bool _sure = defaultTargetPlatform == TargetPlatform.iOS;

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation();
  IOSFlutterLocalNotificationsPlugin? get _iphone =>
      _plugin.resolvePlatformSpecificImplementation();

  static Future<T> _safely<T>(Future<T> Function() work, {required T or}) async {
    try {
      return await work();
    } on Object catch (error) {
      debugPrint('Notifications: $error');
      return or;
    }
  }

  @override
  Future<void> init({required void Function(String route) onOpen}) {
    _onOpen = onOpen;
    return _start();
  }

  Future<void> _start() => _started ??= _safely(() async {
    Future<void> use(String icon) => _plugin.initialize(
      settings: InitializationSettings(
        android: AndroidInitializationSettings(icon),
        // Asking comes later, together with a reason.
        iOS: const DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: _open,
    );
    try {
      await use('ic_notification');
    } on PlatformException {
      // Left out of this build. The app's own icon always exists.
      await use('@mipmap/ic_launcher');
    }
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch case NotificationAppLaunchDetails(
      didNotificationLaunchApp: true,
      :final notificationResponse?,
    )) {
      _open(notificationResponse);
    }
  }, or: null);

  void _open(NotificationResponse tapped) {
    final route = tapped.payload?.split('|').first ?? '';
    if (route.isNotEmpty) _onOpen?.call(route);
  }

  @override
  Future<AlertAccess> access({bool ask = false}) => _safely(() async {
    final allowed = switch (_android) {
      final android? => await android.areNotificationsEnabled(),
      null => (await _iphone?.checkPermissions())?.isEnabled,
    };
    if (allowed ?? false) return AlertAccess.granted;
    if (!ask) return AlertAccess.denied;
    final asked = Stopwatch()..start();
    final yes = switch (_android) {
      final android? => await android.requestNotificationsPermission(),
      null => await _iphone?.requestPermissions(alert: true, badge: true, sound: true),
    };
    if (yes ?? false) return AlertAccess.granted;
    // A phone that has stopped asking says no by itself, faster than anyone could.
    return asked.elapsedMilliseconds < 600 ? AlertAccess.blocked : AlertAccess.denied;
  }, or: AlertAccess.denied);

  @override
  Future<bool> exact({bool ask = false}) => _safely(() async {
    final android = _android;
    if (android == null) return true;
    if (await android.canScheduleExactNotifications() ?? false) return true;
    return ask && (await android.requestExactAlarmsPermission() ?? false);
  }, or: false);

  @override
  Future<void> openSettings() => _safely(() async {
    await _android?.openAppNotificationSettings();
    await _iphone?.openAppNotificationSettings();
  }, or: null);

  @override
  Future<void> show(Notice notice, {bool private = false, bool rings = false}) async {
    switch (WidgetsBinding.instance.lifecycleState) {
      case null || AppLifecycleState.resumed || AppLifecycleState.inactive:
        return;
      case AppLifecycleState.hidden || AppLifecycleState.paused || AppLifecycleState.detached:
    }
    await _start();
    final (:title, :body) = noticeWords(notice, private: private);
    await _safely(
      () => _plugin.show(
        id: _numberOf(notice.id),
        title: title,
        body: body.isEmpty ? null : body,
        notificationDetails: (rings ? _Channel.work : _Channel.of(notice.kind)).details(body),
        payload: notice.route,
      ),
      or: null,
    );
  }

  @override
  Future<void> settle(Iterable<String> ids) => _safely(() async {
    final settled = {...ids.map(_numberOf)};
    await _start();
    for (final ActiveNotification(:id) in await _plugin.getActiveNotifications()) {
      if (settled.contains(id)) await _plugin.cancel(id: id!);
    }
  }, or: null);

  /// The same number for the same notice each time the app runs, which a hash code is not.
  static int _numberOf(String id) {
    var n = 0x811C9DC5;
    for (final unit in id.codeUnits) {
      n = ((n ^ unit) * 0x01000193) & 0xFFFFFFFF;
    }
    return n % _firstDose;
  }

  @override
  Future<void> syncReminders(
    List<Reminder> reminders,
    DateTime now, {
    List<DoseLog> logs = const [],
    Map<String, String> names = const {},
    Map<String, DoseLanguage> reads = const {},
    bool private = false,
  }) {
    final plan = planReminders(
      reminders,
      now,
      logs: logs,
      names: names,
      reads: reads,
      private: private,
    );
    final ringing = ringingReminders(reminders, now, logs: logs);
    final turn = ++_turn;
    bool late() => turn != _turn;
    return _line = _line.then((_) async {
      await _start();
      if (!late()) await _safely(() => _match(plan, ringing, late), or: null);
    });
  }

  @override
  Future<void> clear() {
    _turn++; // Reminders still on their way are not wanted any more.
    return _line = _line.then((_) async {
      await _start();
      await _safely(_plugin.cancelAll, or: null);
    });
  }

  /// Sends the phone the difference between what it holds and [plan], and leaves what is
  /// [ringing].
  Future<void> _match(List<PlannedAlert> plan, Set<int> ringing, bool Function() late) async {
    // Read each time, because people travel.
    final zone = (await FlutterTimezone.getLocalTimezone()).identifier;
    final onTheMinute = await exact();
    // Part of the message, so that a change of either sends every reminder again.
    final payload = '${Paths.customerCare}|$zone|${onTheMinute ? 'exact' : 'about'}';
    final held = {
      for (final p in await _plugin.pendingNotificationRequests())
        p.id: (p.title, p.body, p.payload),
    };
    final onShow = await _safely(_plugin.getActiveNotifications, or: const <ActiveNotification>[]);
    final wanted = {...ringing, for (final a in plan) a.id};
    for (final id in {...held.keys, for (final n in onShow) ?n.id}) {
      if (late()) return;
      if (id >= _firstDose && !wanted.contains(id)) await _plugin.cancel(id: id);
    }
    for (final alert in plan) {
      if (late()) return;
      if (_sure && held[alert.id] == (alert.title, alert.body, payload)) continue;
      await _safely(
        () => _plugin.zonedSchedule(
          id: alert.id,
          scheduledDate: _inZone(alert.at, zone),
          title: alert.title,
          body: alert.body,
          notificationDetails: _Channel.doses.details(alert.body),
          androidScheduleMode: onTheMinute
              ? AndroidScheduleMode.exactAllowWhileIdle
              : AndroidScheduleMode.inexactAllowWhileIdle,
          payload: payload,
        ),
        or: null,
      );
      // Android writes its whole list each time. Short rests keep the app's start smooth.
      if (!_sure) await Future<void>.delayed(const Duration(milliseconds: 24));
    }
    // Android forgets its alarms when the app is force-stopped, but not its list of them.
    // So the first time everything is sent, and after that only what changed.
    _sure = true;
  }

  /// The phone knows its own time zone. Naming it is enough, without shipping a database of
  /// all of them.
  static tz.TZDateTime _inZone(DateTime at, String zone) => tz.TZDateTime(
    tz.Location(zone, const [], const [], [
      tz.TimeZone(at.timeZoneOffset, isDst: false, abbreviation: ''),
    ]),
    at.year,
    at.month,
    at.day,
    at.hour,
    at.minute,
  );
}

/// Shows nothing. Stands in on the web, and in tests, which can read back what a phone would
/// have been given.
final class SilentAlerts implements Alerts {
  SilentAlerts([this.answer = AlertAccess.granted]);

  /// What [access] says.
  AlertAccess answer;
  final List<Notice> shown = [];

  /// Those of [shown] that came with the sound of the bell, each as often as it rang.
  final List<Notice> rung = [];

  /// The ids of what was taken down again, because it was read.
  final Set<String> settled = {};
  List<PlannedAlert> planned = const [];

  /// Call this to act as if a notification was tapped.
  void Function(String route)? onOpen;

  @override
  Future<void> init({required void Function(String route) onOpen}) async => this.onOpen = onOpen;
  @override
  Future<AlertAccess> access({bool ask = false}) async => answer;
  @override
  Future<bool> exact({bool ask = false}) async => true;
  @override
  Future<void> openSettings() async {}
  @override
  Future<void> show(Notice notice, {bool private = false, bool rings = false}) async {
    shown.add(notice);
    if (rings) rung.add(notice);
  }

  @override
  Future<void> settle(Iterable<String> ids) async => settled.addAll(ids);
  @override
  Future<void> syncReminders(
    List<Reminder> reminders,
    DateTime now, {
    List<DoseLog> logs = const [],
    Map<String, String> names = const {},
    Map<String, DoseLanguage> reads = const {},
    bool private = false,
  }) async => planned = planReminders(
    reminders,
    now,
    logs: logs,
    names: names,
    reads: reads,
    private: private,
  );
  @override
  Future<void> clear() async {
    shown.clear();
    planned = const [];
  }
}

// ── Asking ──────────────────────────────────────────────────────────────────

/// Why the app would like to notify.
///
/// The phone holds the reminders itself. All other news only comes in while the app runs, and an
/// iPhone stops it seconds after somebody leaves it, Android a little later. So the words must
/// not promise more than that.
enum AlertTopic {
  /// After the first medicine reminder is saved.
  reminders(
    SpotKind.reminders,
    'Shall we remind you?',
    'Your phone tells you when it is time for a medicine, even with the app closed.',
    'Turn on reminders',
  ),

  /// After someone's first order.
  orders(
    SpotKind.orders,
    'Follow your order',
    'Your phone tells you when it is packed, on its way and at your door. That only works for a '
        'short while after you leave $appName, so look in again now and then.',
    'Keep me posted',
  ),

  /// For the people at work: the shop, riders and support.
  work(
    SpotKind.messages,
    'Hear about new work',
    'Your phone tells you about new orders, deliveries and messages. That only works for a short '
        'while after you leave $appName, so keep it on the screen while you work.',
    'Turn on notifications',
  );

  const AlertTopic(this.art, this.title, this.body, this.yes);

  final SpotKind art;
  final String title, body, yes;
}

/// Says why, then lets the phone ask whether the app may notify. Completes at once when it
/// already may, so it is safe to call every time.
///
/// Call it when the reason is fresh, such as right after the first reminder is saved.
/// Someone the phone no longer asks is shown the way to its settings instead.
Future<AlertAccess> askForAlerts(BuildContext context, AlertTopic topic) async {
  final app = ProviderScope.containerOf(context, listen: false);
  final alerts = app.read(alertsProvider);
  if (await alerts.access() == AlertAccess.granted) return AlertAccess.granted;
  if (!context.mounted) return AlertAccess.denied;
  if (topic == AlertTopic.work) app.read(storeProvider).write(_askedAtWork(app), 'yes');
  final said = await showAppSheet<AlertAccess>(
    context,
    builder: (_) => _Question(alerts: alerts, topic: topic),
  );
  app.invalidate(alertAccessProvider);
  // The answer counts, not how the sheet was closed.
  if (await alerts.access() == AlertAccess.granted) {
    app.invalidate(reminderAlertsProvider);
    return AlertAccess.granted;
  }
  if (said == AlertAccess.denied && topic == AlertTopic.reminders && context.mounted) {
    Toast.show(
      context,
      'Reminders will only show inside the app.',
      icon: Icons.notifications_off_rounded,
      action: 'Settings',
      onAction: alerts.openSettings,
      stay: const Duration(seconds: 5),
    );
  }
  return said ?? AlertAccess.denied;
}

/// [askForAlerts] about new work, unless this phone has put that question before.
Future<void> askAtWork(BuildContext context) async {
  final app = ProviderScope.containerOf(context, listen: false);
  if (app.read(storeProvider).read(_askedAtWork(app)) != null) return;
  await askForAlerts(context, AlertTopic.work);
}

/// Whoever said no in the demo is asked again once they really work with it.
String _askedAtWork(ProviderContainer app) =>
    app.read(backendProvider).isDemo ? 'asked_at_work.demo' : 'asked_at_work';

/// What the question is about: why the app would like to notify, whether alarms may come on the
/// exact minute, or the way to the phone's settings when it no longer asks.
enum _Step { reason, onTheMinute, settings }

/// The sheet of [askForAlerts], which goes from one [_Step] to the next. It closes with the answer.
class _Question extends StatefulWidget {
  const _Question({required this.alerts, required this.topic});

  final Alerts alerts;
  final AlertTopic topic;

  @override
  State<_Question> createState() => _QuestionState();
}

class _QuestionState extends State<_Question> {
  _Step _step = _Step.reason;
  late final _life = AppLifecycleListener(onResume: _look);

  @override
  void initState() {
    super.initState();
    _life; // Listens from the start.
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  void _close(AlertAccess said) {
    // It may be on its way out already.
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) Navigator.pop(context, said);
  }

  void _show(_Step step) {
    if (mounted) setState(() => _step = step);
  }

  Future<void> _ask() async {
    switch (await widget.alerts.access(ask: true)) {
      case AlertAccess.granted:
        await _granted();
      case AlertAccess.denied:
        _close(AlertAccess.denied);
      case AlertAccess.blocked:
        _show(_Step.settings);
    }
  }

  Future<void> _granted() async {
    Haptics.success();
    if (widget.topic != AlertTopic.reminders || await widget.alerts.exact()) {
      _close(AlertAccess.granted);
    } else {
      _show(_Step.onTheMinute);
    }
  }

  Future<void> _allowExact() async {
    await widget.alerts.exact(ask: true);
    _close(AlertAccess.granted);
  }

  /// Back from the phone's settings: go on if they were turned on there.
  Future<void> _look() async {
    if (_step != _Step.settings) return;
    if (await widget.alerts.access() == AlertAccess.granted) await _granted();
  }

  @override
  Widget build(BuildContext context) {
    final topic = widget.topic;
    final (art, title, body, yes, go, no) = switch (_step) {
      _Step.reason => (topic.art, topic.title, topic.body, topic.yes, _ask, 'Not now'),
      _Step.onTheMinute => (
        SpotKind.waiting,
        'Right on the minute?',
        'To save battery, your phone may hold a reminder back for a while. '
            'Allow alarms for $appName and it comes on time.',
        'Allow alarms',
        _allowExact,
        'A little late is fine',
      ),
      _Step.settings => (
        topic.art,
        'Notifications are switched off',
        'Your phone no longer asks about them. Switch them on for $appName in its settings.',
        'Open settings',
        widget.alerts.openSettings,
        'Not now',
      ),
    };
    return Unfold(
      child: AnimatedSwitcher(
        // One leaves before the next arrives. Two texts on top of each other read as a mess.
        duration: Motion.base,
        switchInCurve: const Interval(0.3, 1, curve: Motion.out),
        switchOutCurve: const Interval(0.7, 1),
        layoutBuilder: (current, previous) =>
            Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
        transitionBuilder: (child, shown) => FadeTransition(
          opacity: shown,
          child: Motion.reduced(context)
              ? child
              // Grows into its place, so no button sticks out while the sheet still grows.
              : ScaleTransition(scale: shown.drive(Tween(begin: 0.95, end: 1)), child: child),
        ),
        child: Column(
          key: ValueKey(_step),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(child: Spot(art, size: 148)),
            const SizedBox(height: Gap.l),
            Semantics(
              header: true,
              child: Text(title, textAlign: TextAlign.center, style: context.text.headlineMedium),
            ),
            const SizedBox(height: Gap.s),
            Text(
              body,
              textAlign: TextAlign.center,
              style: context.text.bodyLarge!.copyWith(color: context.pal.muted),
            ),
            const SizedBox(height: Gap.xl),
            CapsuleButton(label: yes, celebrate: false, onPressed: go),
            const SizedBox(height: 10),
            CapsuleButton(
              label: no,
              tone: ButtonTone.soft,
              onPressed: () => Navigator.maybePop(context),
            ),
          ],
        ),
      ),
    );
  }
}
