import 'dart:math' as math;

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/form_parts.dart';
import '../../common/leave_guard.dart';
import '../../staff/leads.dart';
import 'banner_paint.dart';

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
    Navigator.pop(context);
    Toast.show(
      context,
      banner.active ? 'Customers see it now' : 'Saved. It is switched off',
      tone: Tone.good,
    );
  }

  Future<void> _delete() async {
    final sure = await askFirst(
      context,
      title: 'Delete this banner?',
      body: 'To take it away for a while, switch it off instead.',
      confirm: 'Delete banner',
      cancel: 'Keep it',
      danger: true,
    );
    if (!sure || !mounted) return;
    if (!await attempt(context, () => ref.read(apiProvider).deletePromo(_before.id))) return;
    if (!mounted) return;
    setState(() => _leaving = true);
    Navigator.pop(context);
    Toast.show(context, 'The banner is deleted');
  }

  @override
  Widget build(BuildContext context) => LeaveGuard(
    fields: [_title, _body, _cta],
    dirty: () => _dirty,
    child: LayoutBuilder(
      builder: (context, box) {
        // While somebody types there is little room, so the preview steps back.
        final wide = box.maxWidth - 2 * Gap.page;
        final shown = _draft.copyWith(
          title: _title.text.trim().isEmpty ? 'Your title' : _title.text.trim(),
          body: _body.text.trim().isEmpty ? 'A few words about it' : _body.text.trim(),
          cta: _cta.text.trim().isEmpty ? 'Shop now' : _cta.text.trim(),
        );
        final high = PromoCard.heightFor(context, wide, [shown]);
        final pinned = MediaQuery.textScalerOf(context).scale(10) < 15;
        // The button and one field with its helper always have their place.
        final room = math.min(box.maxHeight * 0.38, box.maxHeight - 200);
        final share = pinned ? (math.max(room, 56) / high).clamp(0.0, 1.0) : 1.0;
        final preview = AnimatedContainer(
          duration: Motion.reduced(context) ? Duration.zero : Motion.base,
          curve: Motion.out,
          height: high * share,
          alignment: Alignment.center,
          child: FittedBox(
            child: SizedBox(width: wide, height: high, child: PaintedBanner(shown)),
          ),
        );
        return Column(
          children: [
            if (pinned) preview,
            Expanded(
              child: Form(
                key: _form,
                child: ListView(
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(Gap.page, Gap.l, Gap.page, Gap.xl),
                  children: [
                    if (!pinned) ...[preview, const SizedBox(height: Gap.l)],
                    _fields(context),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.page, Gap.s, Gap.page, 0),
              child: CapsuleButton(label: 'Save banner', celebrate: false, onPressed: _save),
            ),
          ],
        );
      },
    ),
  );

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
        validator: (text) => text!.trim().isEmpty ? 'Give the banner a title.' : null,
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: Gap.m),
      AppField(
        label: 'Words under it',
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
        validator: (text) => text!.trim().isEmpty ? 'Say what the button does.' : null,
        onChanged: (_) => setState(() {}),
      ),
      Ask(
        'Where does it lead?',
        child: LeadPicker(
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
      ),
      Ask(
        'Picture',
        child: _Pictures(_draft, onChanged: (art) => _edit((p) => p.copyWith(art: art))),
      ),
      Ask(
        'Colours',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ColorRow(
              label: 'Background',
              colors: BannerColors.main,
              value: _draft.colorA,
              onChanged: (color) => _edit((p) => p.copyWith(colorA: color)),
            ),
            const SizedBox(height: Gap.m),
            ColorRow(
              label: 'Button and details',
              colors: BannerColors.second,
              value: _draft.colorB,
              onChanged: (color) => _edit((p) => p.copyWith(colorB: color)),
            ),
          ],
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
              title: 'Switched on',
              subtitle: _draft.active ? 'Customers see it' : 'Nobody sees it',
              value: _draft.active,
              onChanged: (on) => _edit((p) => p.copyWith(active: on)),
            ),
            if (_before.id.isNotEmpty) ...[
              const Divider(indent: 18, endIndent: 18),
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

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Wrap(
      spacing: Gap.s,
      runSpacing: Gap.s,
      children: [
        for (final art in PromoArt.keys)
          Pressable(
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
                      color: pal.primaryText.withValues(alpha: t.clamp(0, 1)),
                      width: 3,
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Transform.scale(scale: 0.94 + 0.06 * t, child: child),
                ),
              ),
              child: PromoArt(art, size: 78, a: Color(promo.colorA), b: Color(promo.colorB)),
            ),
          ),
      ],
    );
  }
}
