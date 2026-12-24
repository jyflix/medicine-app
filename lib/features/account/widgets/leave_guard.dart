import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// Asks before a page or sheet with unsaved changes is closed.
class LeaveGuard extends StatelessWidget {
  const LeaveGuard({super.key, required this.fields, required this.dirty, required this.child});

  /// What can be typed in. Each letter may turn the guard on or off.
  final List<Listenable> fields;
  final bool Function() dirty;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge(fields),
    builder: (context, child) => PopScope<Object?>(
      canPop: !dirty(),
      onPopInvokedWithResult: (gone, _) async {
        if (gone) return;
        final leave = await askFirst(
          context,
          title: 'Leave without saving?',
          body: 'What you changed here will be lost.',
          confirm: 'Leave',
          cancel: 'Keep editing',
          danger: true,
        );
        if (leave && context.mounted) Navigator.pop(context);
      },
      child: child!,
    ),
    child: child,
  );
}
