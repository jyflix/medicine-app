import 'dart:math' as math;

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/form_parts.dart';
import '../../common/leave_guard.dart';
import '../../staff/leads.dart';
import 'banner_paint.dart';
import 'folding_header.dart';

/// Opens the banner [id] for changes, or an empty one that goes to the place [sort].
Future<void> editBanner(BuildContext context, {String? id, int sort = 0}) => showAppSheet<void>(
  context,
  title: id == null ? 'New banner' : 'Edit banner',
  tall: true,
  padding: EdgeInsets.zero,
  builder: (_) => _Editor(id: id, sort: sort),
);

class _Editor extends ConsumerStatefulWidget {
  const _Editor({required this.id, required this.sort});

  final String? id;
  final int sort;

  @override
  ConsumerState<_Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<_Editor> {
  final _form = GlobalKey<FormState>();
  late final Promo _before =
      ref.read(backendProvider).db.find(Col.promos, widget.id) ??
      Promo(
        id: '',
        title: '',
        body: '',
        target: LeadKind.offers.target,
        colorB: BannerColors.second.first.$1,
        sort: widget.sort,
      );
  late Promo _draft = _before;
  late final _title = TextEditingController(text: _before.title);
  late final _body = TextEditingController(text: _before.body);
  late final _cta = TextEditingController(text: _before.cta);
  bool _leaving = false;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _cta.dispose();
    super.dispose();
  }

  void _edit(Promo Function(Promo p) change) => setState(() => _draft = change(_draft));

  Promo get _finished =>
      _draft.copyWith(title: _title.text.trim(), body: _body.text.trim(), cta: _cta.text.trim());

  bool get _dirty => !_leaving && !mapEquals(_finished.toJson(), _before.toJson());

  Future<void> _save() async {
    if (!checkForm(_form)) return;
    final live = ref.read(backendProvider).db.find(Col.promos, widget.id);
    // The order may have changed on another phone while this sheet was open.
    final banner = _finished.copyWith(sort: live?.sort);
    await ref.read(apiProvider).savePromo(banner);
    if (!mounted) return;
    setState(() => _leaving = true);
    popIfOnTop(context);
    Toast.show(
      context,
      banner.active ? 'Banner saved' : 'Banner saved, switched off',
      tone: Tone.good,
    );
  }

  Future<void> _delete() async {
    final sure = await askFirst(
      context,
      title: 'Delete banner?',
      body: 'Switch it off to hide it for a while.',
      confirm: 'Delete',
      cancel: 'Keep it',
      danger: true,
    );
    if (!sure || !mounted) return;
    if (!await attempt(context, () => ref.read(apiProvider).deletePromo(_before.id))) return;
    if (!mounted) return;
    setState(() => _leaving = true);
    popIfOnTop(context);
    Toast.show(context, 'Banner deleted');
  }

  @override
  Widget build(BuildContext context) => LeaveGuard(
    fields: [_title, _body, _cta],
    dirty: () => _dirty,
    child: Column(
      children: [
        Expanded(
          child: Form(
            key: _form,
            child: LayoutBuilder(
              builder: (context, box) => CustomScrollView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  _preview(context, box),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(Gap.page, 0, Gap.page, Gap.xl),
                    sliver: SliverToBoxAdapter(child: _fields(context)),
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Gap.page, Gap.s, Gap.page, 0),
          child: CapsuleButton(label: 'Save', celebrate: false, onPressed: _save),
        ),
      ],
    ),
  );

  /// The banner as customers will see it. It stays in sight, and gets smaller where there is little
  /// room, such as while somebody types.
  Widget _preview(BuildContext context, BoxConstraints box) {
    final wide = box.maxWidth - 2 * Gap.page;
    final shown = _draft.copyWith(
      title: _title.text.trim().isEmpty ? 'Your title' : _title.text.trim(),
      body: _body.text.trim().isEmpty ? 'Your text' : _body.text.trim(),
      cta: _cta.text.trim().isEmpty ? 'Shop now' : _cta.text.trim(),
    );
    final high = PromoCard.heightFor(context, wide, [shown]);
    final height = FoldingHeader.fits(context)
        // One field with its helper always has its place under it.
        ? math.min(box.maxHeight * 0.44, box.maxHeight - 140).clamp(56.0, high)
        : high;
    return FoldingHeader(
      full: height,
      least: height,
      ground: context.pal.surface,
      builder: (context, height, _) => SizedBox(
        height: height,
        child: FittedBox(
          child: SizedBox(width: wide, height: high, child: PaintedBanner(shown)),
        ),
      ),
    );
  }

  /// One column, so that fields further down are checked as well.
  Widget _fields(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppField(
        label: 'Title',
        hint: 'Vitamins for every day',
        controller: _title,
        capitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.next,
        maxLength: 60,
        validator: (text) => text!.trim().isEmpty ? 'Enter a title' : null,
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: Gap.m),
      AppField(
        label: 'Text',
        controller: _body,
        capitalization: TextCapitalization.sentences,
        maxLines: 3,
        maxLength: 160,
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: Gap.m),
      AppField(
        label: 'Button',
        controller: _cta,
        capitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        maxLength: 24,
        validator: (text) => text!.trim().isEmpty ? 'Enter the button text' : null,
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: Gap.m),
      LeadPicker(
        kinds: const [
          LeadKind.offers,
          LeadKind.category,
          LeadKind.product,
          LeadKind.coupon,
          LeadKind.prescription,
        ],
        target: _draft.target.isEmpty ? LeadKind.offers.target : _draft.target,
        onChanged: (target) => _edit((p) => p.copyWith(target: target)),
      ),
      Ask(
        'Picture',
        child: _Pictures(_draft, onChanged: (art) => _edit((p) => p.copyWith(art: art))),
      ),
      Ask(
        'Background',
        child: ColorGrid(
          label: 'Background',
          colors: BannerColors.main,
          value: _draft.colorA,
          onChanged: (color) => _edit((p) => p.copyWith(colorA: color)),
        ),
      ),
      Ask(
        'Accent',
        child: ColorGrid(
          label: 'Accent',
          colors: BannerColors.second,
          value: _draft.colorB,
          onChanged: (color) => _edit((p) => p.copyWith(colorB: color)),
        ),
      ),
      const SizedBox(height: Gap.xl),
      DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: context.pal.line),
          borderRadius: Corner.large,
        ),
        child: Column(
          children: [
            SwitchRow(
              icon: Icons.visibility_rounded,
              title: 'Active',
              value: _draft.active,
              onChanged: (on) => _edit((p) => p.copyWith(active: on)),
            ),
            if (_before.id.isNotEmpty) ...[
              const Divider(indent: 74, endIndent: 18),
              PanelRow(
                icon: Icons.delete_rounded,
                title: 'Delete banner',
                tone: Tone.bad,
                onTap: _delete,
              ),
            ],
          ],
        ),
      ),
    ],
  );
}

/// The pictures to choose from, in the colours of the banner.
class _Pictures extends StatelessWidget {
  const _Pictures(this.promo, {required this.onChanged});

  final Promo promo;
  final ValueChanged<String> onChanged;

  static const _names = {
    'scooter': 'Scooter',
    'prescription': 'Prescription',
    'capsule': 'Capsule',
    'vitamins': 'Vitamins',
    'device': 'Blood pressure monitor',
    'heart': 'Heart',
  };

  /// How many are beside each other, and the room for the ring around each.
  static const _across = 3, _ring = 6.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = (math.min(box.maxWidth, 400) - (_across - 1) * Gap.m) / _across;
      return Wrap(
        spacing: Gap.m,
        runSpacing: Gap.m,
        children: [for (final art in PromoArt.keys) _picture(context, art, size)],
      );
    },
  );

  Widget _picture(BuildContext context, String art, double size) => Pressable(
    onTap: () => onChanged(art),
    label: _names[art] ?? art,
    selected: art == promo.art,
    shape: const CircleBorder(),
    depth: 0.92,
    child: Springy(
      target: art == promo.art ? 1 : 0,
      spring: Motion.bouncy,
      builder: (context, t, child) => DecoratedBox(
        decoration: ShapeDecoration(
          shape: CircleBorder(
            side: BorderSide(
              color: context.pal.primaryText.withValues(alpha: t.clamp(0, 1)),
              width: 3,
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(_ring),
          child: Transform.scale(scale: 0.94 + 0.06 * t, child: child),
        ),
      ),
      child: PromoArt(art, size: size - 2 * _ring, a: Color(promo.colorA), b: Color(promo.colorB)),
    ),
  );
}
