import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// Moves the page along while [child] grows, so what unfolds at the bottom of a screen does
/// not unfold below it.
class KeepInView extends StatelessWidget {
  const KeepInView({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => NotificationListener<SizeChangedLayoutNotification>(
    onNotification: (_) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        final box = context.findRenderObject()! as RenderBox;
        final below = MediaQuery.paddingOf(context).bottom + Gap.l;
        box.showOnScreen(rect: Offset.zero & Size(box.size.width, box.size.height + below));
      });
      return true;
    },
    child: SizeChangedLayoutNotifier(child: child),
  );
}
