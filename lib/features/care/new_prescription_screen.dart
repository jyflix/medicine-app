import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/doses.dart';
import '../common/form_parts.dart';
import '../common/leave_guard.dart';
import 'widgets/letters.dart';
import 'widgets/paper_flight.dart';
import 'widgets/people_chips.dart';
import 'widgets/photo_pages.dart';
import 'widgets/photo_tips.dart';
import 'widgets/small_button.dart';

/// Opens the page for a new prescription. Sent [instead] of another one it is for the same person
/// and from the same doctor, and orders that are stuck on the other one go on with it.
void addPrescription(BuildContext context, {Prescription? instead}) =>
    context.push<void>(Paths.newPrescription, extra: {'instead': ?instead?.id}).ignore();

/// Uploads a prescription for the pharmacist: its photos, who it is for and what to know. Then it
/// opens the prescription. Whoever needs it for something else opens this page with
/// `extra: {'then': 'back'}`, and it closes with the id of the new prescription.
class NewPrescriptionScreen extends ConsumerStatefulWidget {
  const NewPrescriptionScreen({super.key});

  @override
  ConsumerState<NewPrescriptionScreen> createState() => _NewPrescriptionScreenState();
}

class _NewPrescriptionScreenState extends ConsumerState<NewPrescriptionScreen> {
  final _form = GlobalKey<FormState>();
  final _doctor = TextEditingController(), _note = TextEditingController();
  final _scroll = ScrollController();
  final _photos = <String>[];

  /// Finds each page on the screen, from where the first one flies off.
  final _papers = <String, GlobalKey>{};
  String _patientId = '';

  /// The one it takes the place of. Empty when there is none.
  String _instead = '';

  /// Set as soon as the pharmacy has it. Trying again then only helps the orders that wait.
  Prescription? _saved;

  /// The paper is on its way.
  bool _sent = false;

  /// Whether the prescription opens after it was sent. Null until the page knows.
  bool? _opensAfter;

  /// The most pages that one prescription can have.
  static const _most = 5;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_opensAfter != null) return;
    final extra = GoRouterState.of(context).extra;
    _opensAfter = extra is! Map || extra['then'] != 'back';
    if (extra case {'instead': final String id}) {
      _instead = id;
      final me = ref.read(meProvider);
      final other = ref.read(papersProvider).where((rx) => rx.id == id).firstOrNull;
      if (me == null || other == null) return;
      _doctor.text = other.doctorName;
      _patientId = everyoneAt(me).where((p) => p.name == other.patientName).firstOrNull?.id ?? '';
    }
  }

  @override
  void dispose() {
    _doctor.dispose();
    _note.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _add([ImageSource? from]) async {
    final photo = await Photos.pick(
      context,
      title: _photos.isEmpty ? 'Add photo' : 'Add page',
      from: from,
    );
    if (photo == null || !mounted) return;
    if (_photos.contains(photo)) {
      Toast.show(context, 'This page is already added', tone: Tone.warn);
      return;
    }
    Haptics.snap();
    setState(() => _photos.add(photo));
  }

  Future<void> _send() async {
    final me = ref.read(meProvider)!, api = ref.read(apiProvider);
    final stuck = ref.read(stuckOrdersProvider(_instead));
    // The first page is the one that flies, so it has to be in sight.
    final back = _scroll.hasClients && _scroll.offset > 0 && !Motion.reduced(context)
        ? _scroll.animateTo(0, duration: Motion.base, curve: Motion.travel)
        : null;
    final saved =
        _saved ??
        await api.addPrescription(
          patientName: personOf(me, _patientId).name,
          photos: _photos,
          doctorName: _doctor.text.trim(),
          note: _note.text.trim(),
        );
    if (mounted) setState(() => _saved = saved);
    for (final order in stuck) {
      await api.swapPrescription(order.id, saved.id);
    }
    await back;
    if (!mounted) return;
    final page = _papers[_photos.first]?.currentContext;
    final flight = page == null || !page.mounted
        ? null
        : PaperFlight.send(page, photo: _photos.first);
    setState(() => _sent = true);
    await flight;
    if (!mounted || !isOnTop(context)) return;
    final itself = Paths.customerPrescription(saved.id);
    if (!context.canPop()) {
      context.go(itself);
    } else if (_opensAfter!) {
      context.pushReplacement(itself);
    } else {
      context.pop(saved.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final empty = _photos.isEmpty;
    return LeaveGuard(
      fields: [_note],
      dirty: () => _saved == null && (_photos.isNotEmpty || _note.text.trim().isNotEmpty),
      child: Form(
        key: _form,
        child: AppPage(
          title: 'Upload prescription',
          bottom: CapsuleButton(
            label: 'Upload',
            icon: Icons.upload_rounded,
            celebrate: false,
            onPressed: empty ? null : () => checkForm(_form) ? _send() : null,
          ),
          children: [
            // What was sent stays as it was sent.
            AbsorbPointer(
              absorbing: _saved != null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Swap(
                    alignment: Alignment.topCenter,
                    child: empty
                        ? _FirstPhoto(
                            key: const ValueKey('empty'),
                            onAdd: (from) => _add(from).ignore(),
                          )
                        : PhotoPages(
                            key: const ValueKey('pages'),
                            photos: _photos,
                            papers: _papers,
                            scroll: _scroll,
                            sent: _sent,
                            onAdd: _photos.length < _most ? () => _add().ignore() : null,
                            onRemove: (i) => setState(() => _photos.removeAt(i)),
                            onMove: (from, to) =>
                                setState(() => _photos.insert(to, _photos.removeAt(from))),
                          ),
                  ),
                  Unfold(
                    child: empty
                        ? const Padding(
                            key: ValueKey('tips'),
                            padding: EdgeInsets.only(top: Gap.xl),
                            child: PhotoTips(),
                          )
                        : null,
                  ),
                  Ask(
                    'Patient',
                    child: PeopleChips(
                      value: _patientId,
                      onChanged: (id) => setState(() => _patientId = id),
                    ),
                  ),
                  const SizedBox(height: Gap.xl),
                  _doctorField(),
                  const SizedBox(height: Gap.m),
                  AppField(
                    label: context.largeLetters ? 'Note' : 'Note for pharmacist',
                    hint: 'Only the first two medicines',
                    icon: Icons.sticky_note_2_outlined,
                    controller: _note,
                    maxLines: 4,
                    maxLength: 500,
                    capitalization: TextCapitalization.sentences,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _doctorField() {
    final known = {
      for (final rx in ref.watch(papersProvider))
        if (rx.doctorName.isNotEmpty) rx.doctorName,
    }.take(3);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppField(
          label: 'Doctor',
          hint: 'As on the letterhead',
          icon: Icons.medical_information_outlined,
          controller: _doctor,
          maxLength: 60,
          capitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          onChanged: (_) => setState(() {}),
        ),
        Unfold(
          child: known.isEmpty || _doctor.text.isNotEmpty
              ? null
              : Padding(
                  key: const ValueKey('known'),
                  padding: const EdgeInsets.only(top: Gap.xs),
                  child: ChoiceChips<String>(
                    value: null,
                    wraps: true,
                    onChanged: (name) => setState(() => _doctor.text = name),
                    options: [for (final name in known) Choice(name, name)],
                  ),
                ),
        ),
      ],
    );
  }
}

/// The large place for the first photo, with the camera and the gallery as the two halves of a
/// capsule.
class _FirstPhoto extends ConsumerWidget {
  const _FirstPhoto({super.key, required this.onAdd});

  /// Null for somebody who wants a sample.
  final ValueChanged<ImageSource?> onAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal, camera = Photos.hasCamera;
    return Panel(
      color: pal.soft,
      child: Column(
        children: [
          const Spot(SpotKind.prescription, size: 150),
          const SizedBox(height: Gap.xs),
          Text(
            'Up to 5 pages',
            textAlign: TextAlign.center,
            style: context.text.bodySmall!.copyWith(color: pal.onSoft),
          ),
          const SizedBox(height: Gap.l),
          Row(
            spacing: 6,
            children: [
              if (camera)
                Expanded(
                  child: _Half(
                    'Camera',
                    icon: Icons.photo_camera_rounded,
                    color: pal.primary,
                    ink: pal.onPrimary,
                    round: const (left: true, right: false),
                    onTap: () => onAdd(ImageSource.camera),
                  ),
                ),
              Expanded(
                child: _Half(
                  'Gallery',
                  icon: Icons.photo_library_rounded,
                  color: pal.accent,
                  ink: pal.onAccent,
                  round: (left: !camera, right: true),
                  onTap: () => onAdd(ImageSource.gallery),
                ),
              ),
            ],
          ),
          if (ref.watch(backendProvider).isDemo)
            Padding(
              padding: const EdgeInsets.only(top: Gap.m),
              child: SmallButton(
                'Use a sample',
                icon: Icons.description_outlined,
                tone: ButtonTone.light,
                onPressed: () => onAdd(null),
              ),
            ),
        ],
      ),
    );
  }
}

/// One of two choices, as half of a capsule.
class _Half extends StatelessWidget {
  const _Half(
    this.label, {
    required this.icon,
    required this.color,
    required this.ink,
    required this.round,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color, ink;

  /// Which ends are an end of the capsule.
  final ({bool left, bool right}) round;
  final VoidCallback onTap;

  static const _tall = 60.0;

  @override
  Widget build(BuildContext context) {
    Radius side(bool outer) => Radius.circular(outer ? _tall / 2 : 12);
    final shape = BorderRadius.horizontal(left: side(round.left), right: side(round.right));
    return Pressable(
      onTap: onTap,
      label: label,
      shape: RoundedRectangleBorder(borderRadius: shape),
      child: Container(
        height: _tall,
        padding: const EdgeInsets.symmetric(horizontal: Gap.m),
        decoration: BoxDecoration(color: color, borderRadius: shape),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              spacing: Gap.s,
              children: [
                Icon(icon, size: 24, color: ink),
                Text(label, style: context.text.titleMedium!.copyWith(color: ink)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
