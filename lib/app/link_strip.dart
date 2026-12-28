import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/backend/backend.dart';
import '../core/state/reads.dart';
import '../core/theme/app_theme.dart';
import '../core/widgets/capsule.dart';
import '../core/widgets/motion.dart';
import '../core/widgets/phone_bars.dart';

/// A slim strip above the app while a server cannot be reached, or is too new for this app. What
/// was last synced stays on screen underneath, so nobody loses their place.
class LinkStrip extends ConsumerStatefulWidget {
  const LinkStrip({super.key, required this.child});

  /// Every start and every return to the app takes a moment to connect. Only a link that
  /// stays away longer than this is worth a word.
  static const patience = Duration(milliseconds: 1200);

  final Widget child;

  @override
  ConsumerState<LinkStrip> createState() => _LinkStripState();
}

class _LinkStripState extends ConsumerState<LinkStrip> {
  Timer? _wait;

  /// Whether the link has been away for longer than [LinkStrip.patience].
  var _late = false;

  @override
  void initState() {
    super.initState();
    ref.listenManual(linkProvider, (_, link) => _watch(link), fireImmediately: true);
  }

  void _watch(Link link) {
    if (link == Link.online) {
      _wait?.cancel();
      _wait = null;
      if (_late) setState(() => _late = false);
    } else {
      _wait ??= Timer(LinkStrip.patience, () => setState(() => _late = true));
    }
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final link = ref.watch(linkProvider);
    final signedIn = ref.watch(sessionProvider.select((s) => s != null));
    final show = signedIn && _late;
    final pal = context.pal;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final top = MediaQuery.paddingOf(context).top;
    return ColoredBox(
      color: pal.ink,
      child: Column(
        children: [
          Unfold(
            child: !show
                ? null
                : PhoneBars(
                    on: dark ? Brightness.light : Brightness.dark, // As the letters on a page.
                    child: Semantics(
                      liveRegion: true,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(20, top + 4, 20, 10),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (link == Link.connecting)
                              CapsuleLoader(size: 20, a: pal.bg, b: pal.accent, label: '')
                            else
                              Icon(
                                link == Link.outdated
                                    ? Icons.system_update_rounded
                                    : Icons.cloud_off_rounded,
                                size: 18,
                                color: pal.bg,
                              ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(switch (link) {
                                Link.connecting => 'Connecting',
                                Link.outdated =>
                                  'This app needs an update.\n'
                                      'Your pharmacy has a newer version. Update the app to go on.',
                                _ => 'You are offline. Showing the last update.',
                              }, style: context.text.labelMedium!.copyWith(color: pal.bg)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
          Expanded(
            child: MediaQuery.removePadding(context: context, removeTop: show, child: widget.child),
          ),
        ],
      ),
    );
  }
}
