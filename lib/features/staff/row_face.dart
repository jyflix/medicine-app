import 'package:material_ui/material_ui.dart';

import '../../core/kit.dart';

/// The avatar at the start of a row that says the name itself. Very large letters need its
/// room, as they do with the icons of other rows.
Widget? rowFace(
  BuildContext context, {
  required String name,
  required int tint,
  bool? online,
  double size = 44,
}) => context.roomy
    ? ExcludeSemantics(
        child: Avatar(name: name, tint: tint, online: online, size: size),
      )
    : null;
