import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'doses.dart';
import 'widgets/form_parts.dart';
import 'widgets/paper_flight.dart';
import 'widgets/people_chips.dart';
import 'widgets/photo_pages.dart';
import 'widgets/photo_tips.dart';

/// Opens the page for a new prescription, and the prescription itself once it is sent. One sent
/// again is for the same person and from the same doctor as the one it is [like].
void addPrescription(BuildContext context, {Prescription? like}) => context
    .push<void>(
      Paths.newPrescription,
      extra: {
        'then': 'open',
        if (like != null) ...{'patient': like.patientName, 'doctor': like.doctorName},
      },
    )
    .ignore();

/// Sends a prescription to the pharmacist: its photos, who it is for and what to know. Unless
/// [addPrescription] opened it, it closes with the id of the new prescription.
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
  bool _sent = false;

  /// Whether the prescription opens after it was sent. Null until the page knows.
  bool? _opensAfter;

  /// The engine takes no more for one prescription.
  static const _most = 5;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_opensAfter != null) return;
    final extra = GoRouterState.of(context).extra;
    _opensAfter = extra is Map && extra['then'] == 'open';
    // Sent again after it was not accepted, or because the old one is over.
    if (extra case {'patient': final String patient, 'doctor': final String doctor}) {
      _doctor.text = doctor;
      final me = ref.read(meProvider);
      if (me == null) return;
      _patientId = everyoneAt(me).where((p) => p.name == patient).firstOrNull?.id ?? '';
    }
  }

  @override
  void dispose() {
    _doctor.dispose();
    _note.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final photo = await Photos.pick(context, title: _photos.isEmpty ? 'Add a photo' : 'Add a page');
    if (photo == null || !mounted) return;
    if (_photos.contains(photo)) {
      Toast.show(context, 'This page is there already.', tone: Tone.warn);
      return;
    }
    Haptics.snap();
    setState(() => _photos.add(photo));
  }

  Future<void> _send() async {
    final me = ref.read(meProvider)!;
    // The first page is the one that flies, so it has to be in sight.
    final back = _scroll.hasClients && _scroll.offset > 0 && !Motion.reduced(context)
        ? _scroll.animateTo(0, duration: Motion.base, curve: Motion.travel)
        : null;
    final saved = await ref
        .read(apiProvider)
        .addPrescription(
          patientName: personOf(me, _patientId).name,
          photos: _photos,
          doctorName: _doctor.text.trim(),
          note: _note.text.trim(),
        );
    await back;
    if (!mounted) return;
    final page = _papers[_photos.first]?.currentContext;
    final flight = page == null || !page.mounted
        ? null
        : PaperFlight.send(page, photo: _photos.first);
    setState(() => _sent = true);
    await flight;
    if (!mounted) return;
    Toast.show(context, 'Sent. We tell you as soon as it is checked.', tone: Tone.good);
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
      dirty: !_sent && (!empty || _note.text.trim().isNotEmpty),
      child: Form(
        key: _form,
        child: AppPage(
          title: 'New prescription',
          bottom: Swap(
            child: empty
                ? CapsuleButton(
                    key: const ValueKey('photo'),
                    label: 'Add a photo',
                    icon: Icons.photo_camera_rounded,
                    onPressed: () => _add().ignore(),
                  )
                : CapsuleButton(
                    key: const ValueKey('send'),
                    label: 'Send to the pharmacist',
                    celebrate: false,
                    onPressed: () => checkForm(_form) ? _send() : null,
                  ),
          ),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Swap(
                  alignment: Alignment.topCenter,
                  child: empty
                      ? _Invitation(key: const ValueKey('empty'), onTap: () => _add().ignore())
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
                  'Who is it for?',
                  child: PeopleChips(
                    value: _patientId,
                    onChanged: (id) => setState(() => _patientId = id),
                  ),
                ),
                const SizedBox(height: Gap.xl),
                _doctorField(),
                const SizedBox(height: Gap.m),
                AppField(
                  label: 'Note to the pharmacist',
                  hint: 'Only the first two medicines, please',
                  icon: Icons.sticky_note_2_outlined,
                  controller: _note,
                  maxLines: 4,
                  maxLength: 500,
                  capitalization: TextCapitalization.sentences,
                  onChanged: (_) => setState(() {}),
                ),
              ],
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

/// The large place for the first photo.
class _Invitation extends StatelessWidget {
  const _Invitation({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Panel(
    color: context.pal.soft,
    onTap: onTap,
    label: 'Add a photo of the prescription',
    padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
    child: Column(
      children: [
        const Spot(SpotKind.prescription, size: 150),
        const SizedBox(height: 10),
        Text(
          'Photograph the prescription',
          textAlign: TextAlign.center,
          style: context.text.titleLarge!.copyWith(color: context.pal.onSoft),
        ),
        const SizedBox(height: 2),
        Text(
          'Up to 5 pages',
          textAlign: TextAlign.center,
          style: context.text.bodySmall!.copyWith(color: context.pal.onSoft),
        ),
      ],
    ),
  );
}
