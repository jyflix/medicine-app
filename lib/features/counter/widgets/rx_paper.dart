import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../../common/rx_stamp.dart';

/// The pages of a prescription. A tap opens one for a closer look, a swipe turns to the next.
class RxPhotos extends StatefulWidget {
  const RxPhotos(this.photos, {super.key, this.share = 0.5, this.beside = '', this.approved});

  final List<String> photos;

  /// How much of the screen's height they may take.
  final double share;

  /// What to compare them with. It stays beside a page that was opened.
  final String beside;

  /// The decision that was stamped on it. Null for a paper that waits for one.
  final bool? approved;

  @override
  State<RxPhotos> createState() => _RxPhotosState();
}

class _RxPhotosState extends State<RxPhotos> {
  final _pages = PageController();
  int _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final photos = widget.photos;
    final well = LayoutBuilder(
      builder: (context, box) => ClipRRect(
        borderRadius: Corner.large,
        child: ColoredBox(
          color: context.pal.sunken,
          child: AnimatedContainer(
            duration: Motion.reduced(context) ? Duration.zero : Motion.slow,
            curve: Motion.out,
            height: math.min(box.maxWidth * 1.25, MediaQuery.sizeOf(context).height * widget.share),
            child: photos.isEmpty
                ? const EmptyState(title: 'No photo', body: 'It was sent without one.')
                : PageView.builder(
                    controller: _pages,
                    itemCount: photos.length,
                    onPageChanged: (page) => setState(() => _page = page),
                    itemBuilder: (context, i) =>
                        _Page(photos: photos, index: i, beside: widget.beside),
                  ),
          ),
        ),
      ),
    );
    return Column(
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            well,
            if (widget.approved case final approved?)
              Positioned(
                left: -6,
                bottom: 22,
                child: _OnFirstPage(
                  pages: _pages,
                  child: RxStamp(approved: approved, width: RxStamp.kept, still: true),
                ),
              ),
          ],
        ),
        if (photos.length > 1) ...[
          const SizedBox(height: Gap.m),
          _Dots(count: photos.length, current: _page),
        ],
      ],
    );
  }
}

/// Goes away with the first page when somebody turns to the next.
class _OnFirstPage extends StatelessWidget {
  const _OnFirstPage({required this.pages, required this.child});

  final PageController pages;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnimatedBuilder(
      animation: pages,
      builder: (context, child) {
        final at = pages.hasClients && pages.position.haveDimensions ? pages.page ?? 0.0 : 0.0;
        return Opacity(
          opacity: (1 - at.abs() * 2.5).clamp(0, 1),
          child: Transform.translate(offset: Offset(-160 * at, 0), child: child),
        );
      },
      child: child,
    ),
  );
}

class _Page extends StatelessWidget {
  const _Page({required this.photos, required this.index, required this.beside});

  final List<String> photos;
  final int index;
  final String beside;

  @override
  Widget build(BuildContext context) {
    final name = photos.length == 1
        ? 'Photo of the prescription'
        : 'Page ${index + 1} of ${photos.length}';
    return Pressable(
      onTap: () => PhotoViewer.read(context, photos, index, beside: beside).ignore(),
      depth: 0.985,
      label: name,
      hint: 'Opens it large',
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Stack(
          fit: StackFit.expand,
          children: [
            StoredPhoto(photos[index], fit: BoxFit.contain, label: name),
            Align(
              alignment: Alignment.bottomRight,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  shape: const CircleBorder(),
                  color: context.pal.surface,
                ),
                child: SizedBox.square(
                  dimension: 44,
                  child: Icon(Icons.zoom_in_rounded, color: context.pal.primaryText),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.current});

  final int count, current;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 6,
      children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: Motion.reduced(context) ? Duration.zero : Motion.base,
            curve: Motion.out,
            width: i == current ? 22 : 8,
            height: 8,
            decoration: ShapeDecoration(
              shape: const StadiumBorder(),
              color: i == current ? context.pal.primary : context.pal.line,
            ),
          ),
      ],
    ),
  );
}
