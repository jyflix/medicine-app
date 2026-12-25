import 'package:material_ui/material_ui.dart';

import '../../core/kit.dart';

/// The photo the pharmacy took of a product. It stands beside the drawn pack and opens on tap.
class PackPhoto extends StatelessWidget {
  const PackPhoto(this.photo, {super.key});

  final String photo;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: () => PhotoViewer.open(context, [photo]).ignore(),
    label: 'Photo of the pack',
    hint: 'Look closer',
    shape: const RoundedRectangleBorder(borderRadius: Corner.small),
    child: DecoratedBox(
      decoration: BoxDecoration(color: context.pal.surface, borderRadius: Corner.small),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: StoredPhoto(photo, width: 46, height: 46),
      ),
    ),
  );
}
