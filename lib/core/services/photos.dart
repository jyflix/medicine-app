import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data' show BytesBuilder;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show AppFault;

import '../art/prescription_art.dart';
import '../backend/backend.dart';
import '../brand.dart';
import '../state/reads.dart';
import '../theme/app_theme.dart';
import '../widgets/capsule.dart';
import '../widgets/capsule_button.dart';
import '../widgets/motion.dart';
import '../widgets/pressable.dart';
import '../widgets/sheet.dart';
import 'haptics.dart';
import 'launch.dart';
import 'leftovers.dart';

export 'package:image_picker/image_picker.dart' show ImageSource;

/// Brings photos into the app, from the camera or the phone's gallery: a prescription, a
/// product, something to show in a chat.
///
/// ```dart
/// final id = await Photos.pick(context);
/// if (id != null) setState(() => _photos.add(id));
/// ```
abstract final class Photos {
  /// The longest side a photo keeps, in pixels. Small handwriting is still readable.
  static const longSide = 1600.0;

  /// Shrunk photos stay far below this.
  static const maxBytes = 6 * 1024 * 1024;

  @visibleForTesting
  static ImagePicker picker = ImagePicker();

  /// Whether this phone can take a photo.
  static bool get hasCamera => picker.supportsImageSource(ImageSource.camera);

  /// Lets the person take or choose one photo, and stores it. Completes with the id to put in
  /// a record and to show with `StoredPhoto`, or null when they changed their mind.
  ///
  /// Anything that goes wrong is explained in the sheet, where they can try again. In demo
  /// mode it also offers three made-up prescriptions. Turn [samples] off where those make no
  /// sense, such as for the photo of a product. A page that has buttons for the camera and the
  /// gallery itself says which one was tapped, and that opens at once: [from].
  static Future<String?> pick(
    BuildContext context, {
    String title = 'Add a photo',
    bool samples = true,
    ImageSource? from,
  }) {
    final backend = ProviderScope.containerOf(context, listen: false).read(backendProvider);
    return showAppSheet<String>(
      context,
      title: title,
      builder: (_) => _PhotoSheet(backend: backend, samples: samples && backend.isDemo, from: from),
    );
  }

  /// Checks that [bytes] are a photo the app can show, and takes out where and when it was
  /// taken. Throws an [AppFault] that says what is wrong.
  @visibleForTesting
  static Future<Uint8List> prepare(Uint8List bytes) async {
    bool starts(List<int> with_, [int at = 0]) =>
        bytes.length >= at + with_.length &&
        listEquals(bytes.sublist(at, at + with_.length), with_);
    final jpeg = starts(const [0xFF, 0xD8, 0xFF]);
    final png = starts(const [0x89, 0x50, 0x4E, 0x47]);
    final webp = starts('RIFF'.codeUnits) && starts('WEBP'.codeUnits, 8);
    if (!jpeg && !png && !webp) {
      throw const AppFault('photo', 'The app cannot show this kind of file. Choose a photo.');
    }
    if (bytes.length > maxBytes) {
      throw const AppFault('photo', 'This photo is too large. Choose a smaller one.');
    }
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      (await ui.ImageDescriptor.encoded(buffer)).dispose();
      buffer.dispose();
    } on Exception {
      throw _damaged;
    }
    // A WebP only comes from a browser, which has dropped such notes already.
    if (jpeg) return _jpegWithoutTrail(bytes);
    return png ? _pngWithoutTrail(bytes) : bytes;
  }

  static const _damaged = AppFault('photo', 'This photo is damaged. Choose another one.');

  /// A PNG is a row of parts, and some of them can hold notes, such as when and with what it was
  /// made. Copies the file without those.
  static Uint8List _pngWithoutTrail(Uint8List png) {
    const notes = {'eXIf', 'tEXt', 'iTXt', 'zTXt', 'tIME'};
    final kept = BytesBuilder(copy: false)..add(Uint8List.sublistView(png, 0, 8));
    var at = 8;
    while (at + 12 <= png.length) {
      final end = at + 12 + ByteData.sublistView(png, at).getUint32(0);
      if (end > png.length) break;
      final name = String.fromCharCodes(png, at + 4, at + 8);
      if (!notes.contains(name)) kept.add(Uint8List.sublistView(png, at, end));
      // Some phones leave parts of the uncropped picture behind the end.
      if (name == 'IEND') return kept.takeBytes();
      at = end;
    }
    throw _damaged;
  }

  /// A JPEG from a phone says where, when and with what it was taken. Keeps the picture, its
  /// colours and which way is up, and leaves the rest behind. The picture itself is copied as it
  /// is, so it loses nothing.
  static Uint8List _jpegWithoutTrail(Uint8List jpeg) {
    const exif = 0xE1, captions = 0xED, comment = 0xFE, picture = 0xDA;
    final kept = BytesBuilder(copy: false);
    var turned = 1, at = 2;
    while (at + 4 < jpeg.length && jpeg[at] == 0xFF && jpeg[at + 1] != picture) {
      final end = at + 2 + (jpeg[at + 2] << 8 | jpeg[at + 3]);
      if (end > jpeg.length) throw _damaged;
      final part = Uint8List.sublistView(jpeg, at, end);
      switch (jpeg[at + 1]) {
        case exif:
          turned = _turnIn(part) ?? turned;
        case captions || comment:
          break;
        default:
          kept.add(part);
      }
      at = end;
    }
    return (BytesBuilder(copy: false)
          ..add(const [0xFF, 0xD8])
          ..add([
            // The shortest note there is that says only which way is up.
            if (turned != 1) ...[
              ...[0xFF, exif, 0, 34, ...'Exif'.codeUnits, 0, 0, 0x4D, 0x4D, 0, 0x2A, 0, 0, 0, 8],
              ...[0, 1, 0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, turned, 0, 0, 0, 0, 0, 0],
            ],
          ])
          ..add(kept.takeBytes())
          ..add(Uint8List.sublistView(jpeg, at)))
        .takeBytes();
  }

  /// Which way is up, from 1 to 8 as the EXIF standard counts them, if [exif] says so.
  static int? _turnIn(Uint8List exif) {
    try {
      final note = ByteData.sublistView(exif, 10);
      final order = note.getUint16(0) == 0x4949 ? Endian.little : Endian.big;
      final list = note.getUint32(4, order);
      for (var i = 0; i < note.getUint16(list, order); i++) {
        final entry = list + 2 + i * 12;
        if (note.getUint16(entry, order) != 0x0112) continue;
        final turned = note.getUint16(entry + 8, order);
        return turned >= 1 && turned <= 8 ? turned : null;
      }
      // ignore: avoid_catching_errors, notes cut short are common and mean nothing
    } on RangeError {
      return null;
    }
    return null;
  }
}

/// What went wrong, and whether the phone's settings can help.
typedef _Trouble = ({String words, bool settings});

class _PhotoSheet extends StatefulWidget {
  const _PhotoSheet({required this.backend, required this.samples, required this.from});

  final Backend backend;
  final bool samples;

  /// Opens at once. Null lets the person choose here.
  final ImageSource? from;

  @override
  State<_PhotoSheet> createState() => _PhotoSheetState();
}

class _PhotoSheetState extends State<_PhotoSheet> {
  final _shaker = GlobalKey<ShakerState>();

  /// The camera or the gallery is open on top of the app.
  bool _away = false;

  /// A photo came back and is being stored.
  bool _saving = false;
  _Trouble? _trouble;

  /// A photo that Android kept while it had closed the app to make room for the camera.
  Uint8List? _found;

  @override
  void initState() {
    super.initState();
    unawaited(_begin());
  }

  Future<void> _begin() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) await _lookForLost();
    final from = widget.from;
    // One that was lost comes first, or somebody would have to take it twice.
    if (from == null || _found != null || _away || !mounted) return;
    await _open(from);
    // Whoever came back without a photo is where they started.
    if (!_saving && _trouble == null) _close();
  }

  Future<void> _lookForLost() async {
    try {
      final photo = (await Photos.picker.retrieveLostData()).files?.firstOrNull;
      final bytes = photo == null ? null : await Photos.prepare(await photo.readAsBytes());
      if (bytes != null && mounted) setState(() => _found = bytes);
    } on Object {
      // Nothing usable was left. The person can take the photo again.
    } finally {
      clearLeftovers().ignore();
    }
  }

  void _close([String? id]) {
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) Navigator.pop(context, id);
  }

  Future<void> _open(ImageSource source) async {
    if (_away || _saving) return;
    setState(() {
      _away = true;
      _trouble = null;
    });
    try {
      final photo = await Photos.picker.pickImage(
        source: source,
        maxWidth: Photos.longSide,
        maxHeight: Photos.longSide,
        imageQuality: 85,
        requestFullMetadata: false,
      );
      if (photo != null) await _store(() async => Photos.prepare(await photo.readAsBytes()));
    } on Object catch (error) {
      _refuse(error);
    } finally {
      _away = false;
      clearLeftovers().ignore();
    }
  }

  Future<void> _store(Future<Uint8List> Function() read) async {
    if (!mounted || _saving) return;
    setState(() {
      _saving = true;
      _trouble = null;
    });
    // A quick phone would close the sheet before anyone saw what it did.
    final seen = Future<void>.delayed(Motion.reduced(context) ? Duration.zero : Motion.slow);
    try {
      final photo = await read();
      if (!mounted) return;
      final id = await widget.backend.putPhoto(photo);
      await seen;
      Haptics.success();
      _close(id);
    } on Object catch (error) {
      _refuse(error);
    }
  }

  void _refuse(Object error) {
    if (!mounted) return;
    if (error is! AppFault) debugPrint('Photo: $error');
    Haptics.error();
    _shaker.currentState?.play();
    setState(() {
      _saving = false;
      _trouble = switch (error) {
        AppFault(:final message) => (words: message, settings: false),
        PlatformException(:final code) when code.startsWith('camera_access') => (
          words: '$appName may not use the camera. You can allow it in your phone’s settings.',
          settings: true,
        ),
        PlatformException(:final code) when code.startsWith('photo_access') => (
          words: '$appName may not see your photos. You can allow it in your phone’s settings.',
          settings: true,
        ),
        PlatformException(code: 'no_available_camera') => (
          words: 'No camera was found on this phone. Choose a photo from the gallery.',
          settings: false,
        ),
        // Mostly one that is only kept online. The same photo would fail again.
        PlatformException(code: 'no_valid_image_uri') => (
          words: 'Your phone could not open this photo. Choose another one or take a new one.',
          settings: false,
        ),
        _ => (words: 'This photo could not be added. Try again.', settings: false),
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final found = _found, trouble = _trouble;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: Gap.s),
        Shaker(
          key: _shaker,
          child: _Choices(busy: _saving, camera: Photos.hasCamera, onPick: _open),
        ),
        Unfold(
          child: trouble == null || _saving
              ? null
              : _TroubleNote(key: ValueKey(trouble), trouble: trouble),
        ),
        Unfold(
          child: found == null || _saving
              ? null
              : _FoundPhoto(photo: found, onUse: () => _store(() async => found)),
        ),
        if (widget.samples) Unfold(child: _saving ? null : _Samples(onPick: _close)),
      ],
    );
  }
}

/// Camera and gallery, the two halves of one capsule. While [busy] they join, shrink and
/// tumble, like every other wait in the app.
class _Choices extends StatelessWidget {
  const _Choices({required this.busy, required this.camera, required this.onPick});

  final bool busy;
  final bool camera;
  final ValueChanged<ImageSource> onPick;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    Widget halves({required bool resting}) => Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: _JoinPainter.gap,
      children: [
        if (camera)
          Expanded(
            child: _Half(
              icon: Icons.photo_camera_rounded,
              label: 'Camera',
              hint: 'Take a photo now',
              color: resting ? pal.primary : Colors.transparent,
              ink: pal.onPrimary,
              round: const (left: true, right: false),
              onTap: () => onPick(ImageSource.camera),
            ),
          ),
        Expanded(
          child: _Half(
            icon: Icons.photo_library_rounded,
            label: 'Gallery',
            hint: 'Choose a photo you already have',
            color: resting ? pal.accent : Colors.transparent,
            ink: pal.onAccent,
            round: (left: !camera, right: true),
            onTap: () => onPick(ImageSource.gallery),
          ),
        ),
      ],
    );
    return Springy(
      target: busy ? 1 : 0,
      spring: busy ? Motion.snappy : Motion.bouncy,
      builder: (context, t, _) {
        final m = t.clamp(0.0, 1.0);
        return Column(
          children: [
            if (m == 0)
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: _JoinPainter.tall),
                child: IntrinsicHeight(child: halves(resting: true)),
              )
            else
              Stack(
                children: [
                  Ambient(
                    playing: busy && m > 0.98,
                    builder: (context, seconds, _) => CustomPaint(
                      size: const Size(double.infinity, _JoinPainter.tall),
                      painter: _JoinPainter(
                        t: m,
                        beat: seconds / CapsuleLoader.period,
                        a: camera ? pal.primary : pal.accent,
                        b: pal.accent,
                        end: (pal.primary, pal.accent),
                      ),
                    ),
                  ),
                  if (m < 0.4)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: ExcludeSemantics(
                          child: Opacity(
                            opacity: 1 - m / 0.4,
                            child: Transform.scale(
                              scale: 1 - m * 0.8,
                              child: halves(resting: false),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            Unfold(
              child: busy
                  ? Padding(
                      padding: const EdgeInsets.only(top: Gap.s, bottom: Gap.s),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          'Adding your photo',
                          textAlign: TextAlign.center,
                          style: context.text.titleMedium,
                        ),
                      ),
                    )
                  : null,
            ),
          ],
        );
      },
    );
  }
}

/// One of the two choices, as half of the capsule.
class _Half extends StatelessWidget {
  const _Half({
    required this.icon,
    required this.label,
    required this.hint,
    required this.color,
    required this.ink,
    required this.round,
    required this.onTap,
  });

  final IconData icon;
  final String label, hint;
  final Color color, ink;

  /// Which ends are an end of the capsule.
  final ({bool left, bool right}) round;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    Radius side(bool outer) => Radius.circular(outer ? _JoinPainter.tall / 2 : _JoinPainter.inner);
    final shape = BorderRadius.horizontal(left: side(round.left), right: side(round.right));
    return Pressable(
      label: label,
      hint: hint,
      onTap: onTap,
      shape: RoundedRectangleBorder(borderRadius: shape),
      child: DecoratedBox(
        decoration: BoxDecoration(color: color, borderRadius: shape),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gap.l, vertical: Gap.m),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 34, color: ink),
              const SizedBox(height: Gap.s),
              // Has less and less room while the halves join.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(label, style: context.text.titleMedium!.copyWith(color: ink)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The two choices on their way to being one tumbling capsule.
class _JoinPainter extends CustomPainter {
  const _JoinPainter({
    required this.t,
    required this.beat,
    required this.a,
    required this.b,
    required this.end,
  });

  /// 0 is the two choices, 1 the small capsule.
  final double t;

  /// Tumbles since it became small.
  final double beat;
  final Color a, b;
  final (Color, Color) end;

  static const tall = 124.0, gap = 8.0, inner = 18.0;

  /// The box the small capsule sits in, and how thick it is there when tilted and shut.
  static const _box = 74.0, _aspect = 2.3;
  static final _thick = _box / ((_aspect - 1) * math.sqrt1_2 + 1);

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero);
    final (:split, :turn) = CapsuleLoader.pose(beat % 1);
    final angle = -math.pi / 4 + math.pi * (beat.floor() + turn);
    // Flat colours at first, then the shine of the real capsule fades in on top.
    final shine = ((t - 0.86) / 0.14).clamp(0.0, 1.0);
    if (shine < 1) {
      final half = ui.lerpDouble(size.width, _thick * _aspect, t)! / 2;
      final r = ui.lerpDouble(size.height, _thick, t)! / 2;
      final away = ui.lerpDouble(gap, 0, t)! / 2;
      final cap = Radius.circular(r), seam = Radius.circular(ui.lerpDouble(inner, 0, t)!);
      canvas
        ..save()
        ..translate(middle.dx, middle.dy)
        // Shrinks first and only then tilts, so a wide bar never swings about.
        ..rotate(math.pow(t, 6) * -math.pi / 4)
        ..drawRRect(
          RRect.fromLTRBAndCorners(
            -half,
            -r,
            -away,
            r,
            topLeft: cap,
            bottomLeft: cap,
            topRight: seam,
            bottomRight: seam,
          ),
          Paint()..color = Color.lerp(a, end.$1, t)!,
        )
        ..drawRRect(
          RRect.fromLTRBAndCorners(
            away,
            -r,
            half,
            r,
            topLeft: seam,
            bottomLeft: seam,
            topRight: cap,
            bottomRight: cap,
          ),
          Paint()..color = Color.lerp(b, end.$2, t)!,
        )
        ..restore();
    }
    if (shine == 0) return;
    canvas
      ..save()
      ..translate(middle.dx - _box / 2, middle.dy - _box / 2);
    CapsulePainter(
      a: end.$1,
      b: end.$2,
      split: split,
      grains: split,
      angle: angle,
      opacity: shine,
    ).paint(canvas, const Size.square(_box));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_JoinPainter old) =>
      t != old.t || beat != old.beat || a != old.a || b != old.b || end != old.end;
}

/// Says what went wrong, with a button to the phone's settings where that can help.
class _TroubleNote extends StatelessWidget {
  const _TroubleNote({super.key, required this.trouble});

  final _Trouble trouble;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Padding(
      padding: const EdgeInsets.only(top: Gap.m),
      child: DecoratedBox(
        decoration: BoxDecoration(color: pal.warnSoft, borderRadius: Corner.medium),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_rounded, size: 22, color: pal.warn),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        trouble.words,
                        style: context.text.bodyMedium!.copyWith(color: pal.ink),
                      ),
                    ),
                  ),
                ],
              ),
              if (trouble.settings) ...[
                const SizedBox(height: Gap.s),
                Align(
                  alignment: Alignment.centerRight,
                  child: CapsuleButton(
                    label: 'Open settings',
                    small: true,
                    expand: false,
                    tone: ButtonTone.light,
                    onPressed: () => Launch.settings(context).ignore(),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Offers the photo that Android kept while it had closed the app.
class _FoundPhoto extends StatelessWidget {
  const _FoundPhoto({required this.photo, required this.onUse});

  final Uint8List photo;
  final VoidCallback onUse;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Gap.l),
    child: Row(
      children: [
        ClipRRect(
          borderRadius: Corner.small,
          child: Image.memory(photo, width: 56, height: 56, cacheWidth: 224, fit: BoxFit.cover),
        ),
        const SizedBox(width: 14),
        Expanded(child: Text('The photo you just took', style: context.text.titleMedium)),
        const SizedBox(width: Gap.s),
        CapsuleButton(
          label: 'Use it',
          small: true,
          expand: false,
          tone: ButtonTone.soft,
          onPressed: onUse,
        ),
      ],
    ),
  );
}

/// Made-up prescriptions, so the demo can be tried without a real one at hand.
class _Samples extends StatelessWidget {
  const _Samples({required this.onPick});

  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Gap.xl),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Samples', style: context.text.titleMedium),
        const SizedBox(height: 2),
        Text(
          'The demo can only read these',
          style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
        ),
        const SizedBox(height: Gap.m),
        Row(
          spacing: Gap.m,
          children: [
            for (var n = 1; n <= 3; n++)
              Expanded(
                child: Arrive(
                  index: n,
                  child: Pressable(
                    label: 'Sample prescription $n',
                    onTap: () => onPick('sample:$n'),
                    shape: const RoundedRectangleBorder(borderRadius: Corner.small),
                    child: ClipRRect(
                      borderRadius: Corner.small,
                      child: AspectRatio(
                        aspectRatio: 3 / 4,
                        child: SamplePrescription('sample:$n'),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
  );
}
