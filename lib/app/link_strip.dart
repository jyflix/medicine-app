import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/backend/backend.dart';
import '../core/state/reads.dart';
import '../core/theme/app_theme.dart';
import '../core/widgets/capsule.dart';

/// A slim strip above the app while a server cannot be reached. What was last synced
/// stays on screen underneath, so nobody loses their place.
class LinkStrip extends ConsumerWidget {
  const LinkStrip({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final link = ref.watch(linkProvider);
    final signedIn = ref.watch(sessionProvider.select((s) => s != null));
    final show = signedIn && link != Link.online;
    final pal = context.pal;
    final top = MediaQuery.paddingOf(context).top;
    return ColoredBox(
      color: pal.ink,
      child: Column(
        children: [
          AnimatedSize(
            duration: Motion.reduced(context) ? Duration.zero : Motion.base,
            curve: Motion.out,
            child: !show
                ? const SizedBox(width: double.infinity)
                : Semantics(
                    liveRegion: true,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(20, top + 4, 20, 10),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (link == Link.connecting)
                            CapsuleLoader(size: 20, a: pal.bg, b: pal.accent, label: '')
                          else
                            Icon(Icons.cloud_off_rounded, size: 18, color: pal.bg),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              link == Link.connecting
                                  ? 'Connecting'
                                  : 'You are offline. Showing the last update.',
                              style: context.text.labelMedium!.copyWith(color: pal.bg),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
          Expanded(
            child: MediaQuery.removePadding(context: context, removeTop: show, child: child),
          ),
        ],
      ),
    );
  }
}
