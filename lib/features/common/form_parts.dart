// What forms share: the question over a field, the words for what is wrong, the words after saving,
// the row that deletes, the page for a record that is gone, and the photo that goes along.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/kit.dart';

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
        Semantics(
          container: true,
          header: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Text(title, style: context.text.titleLarge),
              if (hint case final hint?) Text(hint, style: context.text.bodySmall),
            ],
          ),
        ),
        const SizedBox(height: Gap.s),
        child,
      ],
    ),
  );
}

/// What is wrong with something that is not a text field, in the words and colours a text
/// field would use.
class FaultNote extends StatelessWidget {
  const FaultNote(this.words, {super.key});

  final String words;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 7),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.error_rounded, size: 17, color: context.pal.bad),
        const SizedBox(width: 6),
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: Text(words, style: context.text.bodySmall!.copyWith(color: context.pal.bad)),
          ),
        ),
      ],
    ),
  );
}

/// Says what a saved reminder or plan does [next], unless the page has said so. The [first] time it
/// asks whether the phone may notify at all, and without that it says where to look instead.
Future<void> sayWhatIsNext(
  BuildContext context,
  WidgetRef ref, {
  required bool first,
  required String? next,
}) async {
  final alerts = ref.read(alertsProvider);
  final may = !first || await askForAlerts(context, AlertTopic.reminders) == AlertAccess.granted;
  if (!context.mounted) return;
  if (may) {
    if (next != null) Toast.show(context, next, tone: Tone.good);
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

/// Takes something away for good. Quiet words at the very end of its page: nobody comes for this,
/// and it can be undone.
class RemoveRow extends StatelessWidget {
  const RemoveRow(this.label, {super.key, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Center(
      child: Pressable(
        onTap: onTap,
        shape: const StadiumBorder(),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: Gap.l, vertical: Gap.s),
          alignment: Alignment.center,
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: context.text.labelLarge!.copyWith(color: pal.muted),
          ),
        ),
      ),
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

/// The photo that goes along, with a way to take it off again.
class PhotoToSend extends StatelessWidget {
  const PhotoToSend({super.key, required this.id, required this.onRemove});

  final String id;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 116,
    height: 140,
    child: Stack(
      children: [
        Positioned(
          left: 0,
          bottom: 0,
          child: Pressable(
            onTap: () => PhotoViewer.open(context, [id], 0),
            child: StoredPhoto(id, width: 96, height: 124, label: 'Your photo'),
          ),
        ),
        Positioned(
          right: 0,
          top: 0,
          child: RoundButton(icon: Icons.close_rounded, label: 'Remove photo', onTap: onRemove),
        ),
      ],
    ),
  );
}
