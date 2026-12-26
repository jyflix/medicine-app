import 'package:cupertino_ui/cupertino_ui.dart' show DefaultCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../core/backend/local_backend.dart';
import '../core/brand.dart';
import '../core/format.dart';
import '../core/services/haptics.dart';
import '../core/state/mine.dart';
import '../core/state/reads.dart';
import '../core/state/settings.dart';
import '../core/theme/app_theme.dart';
import '../core/widgets/phone_bars.dart';
import '../features/common/every_minute.dart';
import '../features/ride/ride_tracker.dart';
import '../features/staff/riders_here.dart';
import 'ask_at_work.dart';
import 'link_strip.dart';
import 'live_notices.dart';
import 'new_work.dart';
import 'reveal.dart';
import 'router.dart';

class PharmacyApp extends ConsumerStatefulWidget {
  const PharmacyApp({super.key});

  @override
  ConsumerState<PharmacyApp> createState() => _PharmacyAppState();
}

class _PharmacyAppState extends ConsumerState<PharmacyApp> {
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    if (ref.read(backendProvider) case final LocalBackend b) {
      b.lively = ref.read(settingsProvider).lively;
    }
    _life = AppLifecycleListener(
      onShow: () => ref.read(backendProvider).setActive(true),
      onHide: () => ref.read(backendProvider).setActive(false),
    );
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final role = ref.watch(roleProvider) ?? Role.customer;
    Haptics.enabled = settings.haptics;
    ref
      ..listen(backendProvider, (_, backend) {
        if (backend is LocalBackend) backend.lively = settings.lively;
      })
      ..listen(settingsProvider.select((s) => s.lively), (_, lively) {
        if (ref.read(backendProvider) case final LocalBackend b) b.lively = lively;
      })
      // Nobody closes the tablet of a shop in the evening.
      ..listen(minuteProvider.select(dayOf), (_, _) => ref.invalidate(clockProvider));
    // It has to be there to clear up when somebody signs out.
    ref.listen(myStoreProvider, (_, _) {});
    // Customers follow the rider whatever page the rider is looking at.
    if (role == Role.rider) ref.listen(rideTrackerProvider, (_, _) {});
    // Prices everywhere follow the shop's currency, and packs their expiry dates.
    Money.symbol = ref.watch(currencyProvider);
    ProductRules.clock = ref.watch(clockProvider);
    return MaterialApp.router(
      title: appName,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(role, Brightness.light),
      darkTheme: buildTheme(role, Brightness.dark),
      themeMode: settings.theme,
      // RevealHost animates theme changes itself.
      themeAnimationDuration: Duration.zero,
      routerConfig: ref.watch(routerProvider),
      localizationsDelegates: const [
        ...GlobalMaterialLocalizations.delegates,
        DefaultCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en', 'IN'), Locale('en')],
      builder: (context, child) {
        final media = MediaQuery.of(context);
        use24HourClock = media.alwaysUse24HourFormat;
        return MediaQuery(
          data: media.copyWith(
            // An iPhone asks for less motion under a name of its own.
            disableAnimations: media.disableAnimations || media.reduceMotion || settings.lessMotion,
            textScaler: _larger(media.textScaler, settings.textScale),
          ),
          // For words that are not on a page: they fly above it, or are stamped on it.
          child: DefaultTextStyle(
            style: Theme.of(context).textTheme.bodyMedium!,
            child: PhoneBars(
              child: RevealHost(
                child: LinkStrip(
                  child: WorkBell(
                    child: RidersHere(
                      router: ref.read(routerProvider),
                      child: LiveNotices(child: AskAtWork(child: child!)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// The phone's own text size, times the choice made in the app.
  static TextScaler _larger(TextScaler system, double factor) =>
      factor == 1 ? system : TextScaler.linear((system.scale(16) / 16 * factor).clamp(0.8, 2.4));
}
