import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// The pages of a prescription, as large as the screen allows. A tap opens one for a closer
/// look, a swipe turns to the next.
class RxPhotos extends StatefulWidget {
  const RxPhotos(this.photos, {super.key});

  final List<String> photos;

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
    final photos = widget.photos, pal = context.pal;
    return Column(
      children: [
        LayoutBuilder(
          builder: (context, box) => ClipRRect(
            borderRadius: Corner.large,
            child: ColoredBox(
              color: pal.sunken,
              child: SizedBox(
                height: math.min(box.maxWidth * 1.25, MediaQuery.sizeOf(context).height * 0.5),
                child: photos.isEmpty
                    ? const EmptyState(title: 'No photo', body: 'It was sent without one.')
                    : PageView.builder(
                        controller: _pages,
                        itemCount: photos.length,
                        onPageChanged: (page) => setState(() => _page = page),
                        itemBuilder: (context, i) => _Page(photos: photos, index: i),
                      ),
              ),
            ),
          ),
        ),
        if (photos.length > 1) ...[
          const SizedBox(height: Gap.m),
          _Dots(count: photos.length, current: _page),
        ],
      ],
    );
  }
}

class _Page extends StatelessWidget {
  const _Page({required this.photos, required this.index});

  final List<String> photos;
  final int index;

  @override
  Widget build(BuildContext context) {
    final name = photos.length == 1
        ? 'Photo of the prescription'
        : 'Page ${index + 1} of ${photos.length}';
    return Pressable(
      onTap: () => PhotoViewer.open(context, photos, index).ignore(),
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

/// A rubber stamp that comes down on the paper: the decision, seen without reading.
class RxStamp extends StatefulWidget {
  const RxStamp({super.key, required this.approved});

  final bool approved;

  /// How long it takes to land and to be seen before the paper goes away.
  static const stay = Duration(milliseconds: 780);

  @override
  State<RxStamp> createState() => _RxStampState();
}

class _RxStampState extends State<RxStamp> with SingleTickerProviderStateMixin {
  late final _run = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  bool _thumped = false;

  @override
  void initState() {
    super.initState();
    _run.addListener(() {
      if (_thumped || _run.value < _lands) return;
      _thumped = true;
      widget.approved ? Haptics.success() : Haptics.snap();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_run.isAnimating || _run.isCompleted) return;
    Motion.reduced(context) ? _run.value = 1 : _run.forward();
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  /// The share of the time after which it touches the paper. Then it gives a little.
  static const _lands = 0.45;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final ink = widget.approved ? pal.good : pal.bad;
    final words = widget.approved ? 'Approved' : 'Not accepted';
    return Semantics(
      liveRegion: true,
      label: words,
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: _run,
        builder: (context, child) {
          final falls = Curves.easeInQuad.transform(part(_run.value, 0, _lands));
          final gives = part(_run.value, _lands, 1);
          return Opacity(
            opacity: part(falls, 0, 0.4),
            child: Transform.rotate(
              angle: -0.13 - 0.12 * (1 - falls),
              child: Transform.scale(
                scale: 2.1 - 1.1 * falls + 0.07 * wobble(gives, speed: 9, fade: 5),
                child: child,
              ),
            ),
          );
        },
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: pal.surface.withValues(alpha: 0.94),
            borderRadius: Corner.medium,
            border: Border.all(color: ink, width: 5),
          ),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: Corner.small,
                border: Border.all(color: ink, width: 1.5),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 22, 10),
                child: MediaQuery.withNoTextScaling(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        widget.approved ? Icons.check_rounded : Icons.close_rounded,
                        size: 34,
                        color: ink,
                      ),
                      const SizedBox(width: 8),
                      Text(words, style: numberStyle(28, color: ink)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
