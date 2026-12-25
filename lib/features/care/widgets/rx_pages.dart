import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../../common/rx_stamp.dart';

/// The photos, large enough to recognise. Tap one to read it.
class RxPages extends StatelessWidget {
  const RxPages(this.photos, {super.key, required this.stamp});

  final List<String> photos;

  /// Lies half on the first page and half beside it, so that nothing written there is covered.
  final RxStamp? stamp;

  @override
  Widget build(BuildContext context) {
    if (photos.isEmpty) return const SizedBox.shrink();
    // Large letters below it need the room more than something that is only to be recognised.
    final share = context.roomy ? 0.32 : 0.22;
    final height = (MediaQuery.sizeOf(context).height * share).clamp(150.0, 340.0);
    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, box) {
          final width = height * 3 / 4, all = photos.length * (width + Gap.m) - Gap.m;
          final beside = math.max(0, box.maxWidth - all) / 2 + Gap.page - Gap.s;
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: box.maxWidth),
              child: Row(
                mainAxisAlignment: all < box.maxWidth
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.start,
                spacing: Gap.m,
                children: [
                  for (final (i, photo) in photos.indexed)
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Pressable(
                          onTap: () => PhotoViewer.open(context, photos, i).ignore(),
                          label: photos.length == 1
                              ? 'Photo of the prescription'
                              : 'Page ${i + 1} of ${photos.length}',
                          hint: 'Opens it large',
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: Corner.medium,
                              boxShadow: [
                                BoxShadow(
                                  color: context.pal.shadow.withValues(alpha: 0.18),
                                  blurRadius: 24,
                                  offset: const Offset(0, 12),
                                ),
                              ],
                            ),
                            child: StoredPhoto(
                              photo,
                              height: height,
                              width: width,
                              radius: Corner.m,
                            ),
                          ),
                        ),
                        if (i == 0 && stamp != null)
                          Positioned(
                            left: -math.min(RxStamp.kept / 2, beside),
                            bottom: height * 0.12,
                            // The steps below say it as well.
                            child: IgnorePointer(child: ExcludeSemantics(child: stamp)),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
