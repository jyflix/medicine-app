import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../../common/doses.dart';

/// A picture with the small face of whoever it is for in its corner.
class Faced extends StatelessWidget {
  const Faced({super.key, required this.person, required this.child});

  /// Null leaves the face out, for somebody who only looks after themselves.
  final Person? person;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      child,
      if (person case final person?)
        Positioned(
          left: -4,
          bottom: -4,
          child: Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(shape: BoxShape.circle, color: context.pal.surface),
            child: Avatar(name: person.name, tint: person.tint, size: 22),
          ),
        ),
    ],
  );
}
