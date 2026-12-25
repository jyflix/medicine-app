import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// The pages of a new prescription, in the order the pharmacist reads them. Hold one to move
/// it, tap it to see it large.
class PhotoPages extends StatelessWidget {
  const PhotoPages({
    super.key,
    required this.photos,
    required this.papers,
    required this.scroll,
    required this.sent,
    required this.onAdd,
    required this.onRemove,
    required this.onMove,
  });

  final List<String> photos;

  /// Keeps a key for every page, to find it on the screen.
  final Map<String, GlobalKey> papers;
  final ScrollController scroll;

  /// The pages gather behind the first one, which takes all of them along.
  final bool sent;

  /// Null when there is no room for more.
  final VoidCallback? onAdd;
  final ValueChanged<int> onRemove;
  final void Function(int from, int to) onMove;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LayoutBuilder(
        builder: (context, box) {
          // Two pages and a bit of what follows, so that nobody misses that there is more.
          final width = ((box.maxWidth - 2 * Gap.m) / 2.36).clamp(112.0, 220.0);
          final size = Size(width, width * 4 / 3);
          return SizedBox(
            height: size.height + 12,
            child: ReorderableListView.builder(
              scrollController: scroll,
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              buildDefaultDragHandles: false,
              padding: const EdgeInsets.only(top: 12),
              itemCount: photos.length,
              onReorderStart: (_) => Haptics.snap(),
              onReorderItem: onMove,
              proxyDecorator: (child, _, lift) => AnimatedBuilder(
                animation: lift,
                builder: (_, child) => Transform.scale(scale: 1 + lift.value * 0.05, child: child),
                child: child,
              ),
              footer: onAdd == null ? null : _AddPage(width: width, onTap: onAdd!),
              itemBuilder: (context, i) => ReorderableDelayedDragStartListener(
                key: ValueKey(photos[i]),
                index: i,
                child: Padding(
                  padding: const EdgeInsets.only(right: Gap.m),
                  child: _Gathered(
                    sent: sent,
                    behind: i,
                    child: _Page(
                      photo: photos[i],
                      number: i + 1,
                      of: photos.length,
                      size: size,
                      paperKey: papers[photos[i]] ??= GlobalKey(),
                      onOpen: () => PhotoViewer.open(context, photos, i).ignore(),
                      onRemove: () => onRemove(i),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
      Unfold(
        child: photos.length < 2
            ? null
            : Padding(
                key: const ValueKey('order'),
                padding: const EdgeInsets.only(top: Gap.s),
                child: Text('Hold a page to move it.', style: context.text.bodySmall),
              ),
      ),
    ],
  );
}

class _AddPage extends StatelessWidget {
  const _AddPage({required this.width, required this.onTap});

  final double width;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Pressable(
      onTap: onTap,
      label: 'Add a page',
      shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
      child: Container(
        width: width,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(color: pal.soft, borderRadius: Corner.medium),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          // Next to two pages only the beginning of this is in sight.
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Icon(Icons.add_a_photo_outlined, size: 28, color: pal.onSoft),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                'Add a page',
                style: context.text.labelMedium!.copyWith(color: pal.onSoft),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Page extends StatelessWidget {
  const _Page({
    required this.photo,
    required this.number,
    required this.of,
    required this.size,
    required this.paperKey,
    required this.onOpen,
    required this.onRemove,
  });

  final String photo;
  final int number, of;
  final Size size;
  final GlobalKey paperKey;
  final VoidCallback onOpen, onRemove;

  static final _figures = numberStyle(13, weight: FontWeight.w700, color: Colors.white);

  @override
  Widget build(BuildContext context) => Semantics(
    // The list puts its ways to move a page here, so this is what has to have the name.
    button: true,
    label: of == 1 ? 'Photo of the prescription' : 'Page $number of $of',
    hint: 'Opens it large',
    onTap: onOpen,
    child: SizedBox.fromSize(size: size, child: _paper()),
  );

  Widget _paper() => Stack(
    clipBehavior: Clip.none,
    children: [
      ExcludeSemantics(
        child: Pressable(
          onTap: onOpen,
          shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
          child: KeyedSubtree(
            key: paperKey,
            child: StoredPhoto(photo, width: size.width, height: size.height, radius: Corner.m),
          ),
        ),
      ),
      if (of > 1)
        Positioned(
          left: 8,
          bottom: 8,
          child: ExcludeSemantics(
            child: _Badge(child: Text('$number', style: _figures)),
          ),
        ),
      Positioned(
        right: -8,
        top: -12,
        child: Pressable(
          onTap: onRemove,
          label: of == 1 ? 'Remove the photo' : 'Remove page $number',
          shape: const CircleBorder(),
          child: const SizedBox.square(
            dimension: 48,
            child: Center(
              child: _Badge(child: Icon(Icons.close_rounded, size: 17, color: Colors.white)),
            ),
          ),
        ),
      ),
    ],
  );
}

/// A page that slips behind the first one when they are sent. The first is gone at once,
/// because its double is folding in the same place.
class _Gathered extends StatelessWidget {
  const _Gathered({required this.sent, required this.behind, required this.child});

  final bool sent;
  final int behind;
  final Widget child;

  @override
  Widget build(BuildContext context) => behind == 0 || Motion.reduced(context)
      ? Opacity(opacity: sent ? 0 : 1, child: child)
      : AnimatedSlide(
          offset: Offset(sent ? -behind * 1.08 : 0, 0),
          duration: Motion.base,
          curve: Motion.travel,
          child: AnimatedOpacity(
            opacity: sent ? 0 : 1,
            duration: Motion.base,
            curve: Motion.exit,
            child: child,
          ),
        );
}

/// Dark on any photo, so what is on it can be read.
class _Badge extends StatelessWidget {
  const _Badge({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: 28,
    height: 28,
    alignment: Alignment.center,
    decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xD90E1F19)),
    child: child,
  );
}
