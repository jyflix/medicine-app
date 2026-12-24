import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';

/// Asks before something half filled in is thrown away.
class LeaveGuard extends StatelessWidget {
  const LeaveGuard({super.key, required this.dirty, required this.child});

  /// Whether there is anything to lose.
  final bool dirty;
  final Widget child;

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: !dirty,
    onPopInvokedWithResult: (gone, _) async {
      if (gone) return;
      final leave = await askFirst(
        context,
        title: 'Leave without saving?',
        body: 'What you filled in here will be lost.',
        confirm: 'Leave',
        cancel: 'Keep editing',
        danger: true,
      );
      if (leave && context.mounted) Navigator.pop(context);
    },
    child: child,
  );
}

/// The question over a part of a form.
class Ask extends StatelessWidget {
  const Ask(this.title, {super.key, this.hint, required this.child, this.top = Gap.xl});

  final String title;
  final String? hint;
  final Widget child;
  final double top;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: top),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(header: true, child: Text(title, style: context.text.titleLarge)),
        if (hint case final hint?)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(hint, style: context.text.bodySmall),
          ),
        const SizedBox(height: Gap.s),
        child,
      ],
    ),
  );
}

/// Says what a saved reminder or plan does [next]. The [first] time it asks whether the phone
/// may notify at all, and without that it says where to look instead.
Future<void> sayWhatIsNext(
  BuildContext context,
  WidgetRef ref, {
  required bool first,
  required String next,
}) async {
  final alerts = ref.read(alertsProvider);
  final may = !first || await askForAlerts(context, AlertTopic.reminders) == AlertAccess.granted;
  if (!context.mounted) return;
  if (may) {
    Toast.show(context, next, tone: Tone.good);
  } else {
    Toast.show(
      context,
      'Saved. With notifications off it only shows inside the app.',
      icon: Icons.notifications_off_rounded,
      action: 'Settings',
      onAction: () => alerts.openSettings().ignore(),
      stay: const Duration(seconds: 5),
    );
  }
}

/// What stands where a record was that somebody deleted, here or on another phone.
class GonePage extends StatelessWidget {
  const GonePage({
    super.key,
    required this.title,
    required this.what,
    required this.back,
    required this.onBack,
  });

  /// Of the page.
  final String title;

  /// "This reminder".
  final String what;

  /// What the button says, and where it leads.
  final String back;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => AppPage(
    title: title,
    slivers: [
      SliverFillRemaining(
        hasScrollBody: false,
        child: EmptyState(
          art: const Spot(SpotKind.search, size: 170),
          title: '$what is not here any more',
          body: 'It was deleted, perhaps on another phone.',
          action: back,
          onAction: onBack,
        ),
      ),
    ],
  );
}
