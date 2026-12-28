import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/doses.dart';

/// Chooses who something is for. Somebody who is not there yet can be added on the way.
class PeopleChips extends ConsumerStatefulWidget {
  const PeopleChips({super.key, required this.value, required this.onChanged});

  /// Id of a family member, or empty for the account holder.
  final String value;
  final ValueChanged<String> onChanged;

  @override
  ConsumerState<PeopleChips> createState() => _PeopleChipsState();
}

class _PeopleChipsState extends ConsumerState<PeopleChips> {
  /// Who was there before somebody was added, to recognise the new one when it arrives.
  Set<String>? _before;

  Future<void> _add() async {
    _before = {...?ref.read(meProvider)?.patients.map((p) => p.id)};
    final added = await showAppSheet<bool>(
      context,
      title: 'Who is it for?',
      builder: (_) => const _NewPerson(),
    );
    if (added != true) return _before = null;
    _choose(ref.read(meProvider));
  }

  void _choose(AppUser? me) {
    final before = _before;
    final fresh = before == null || me == null
        ? null
        : me.patients.where((p) => !before.contains(p.id)).firstOrNull;
    if (fresh == null || !mounted) return;
    _before = null;
    widget.onChanged(fresh.id);
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider);
    // From a pharmacy somewhere else the new person may take a moment to come back.
    ref.listen(meProvider, (_, me) => _choose(me));
    if (me == null) return const SizedBox.shrink();
    final chosen = personOf(me, widget.value).id;
    return Wrap(
      spacing: Gap.s,
      children: [
        for (final p in everyoneAt(me))
          _PersonChip(
            label: p.isMe ? 'You' : givenNameOf(p.name),
            spoken: p.isMe ? 'You' : p.name,
            leading: Avatar(name: p.name, tint: p.tint, size: 30),
            chosen: p.id == chosen,
            onTap: () {
              Haptics.tick();
              widget.onChanged(p.id);
            },
          ),
        _PersonChip(
          label: 'Someone else',
          spoken: 'Someone else',
          leading: SizedBox.square(
            dimension: 30,
            child: Icon(Icons.person_add_alt_1_rounded, size: 19, color: context.pal.primaryText),
          ),
          onTap: _add,
        ),
      ],
    );
  }
}

class _PersonChip extends StatelessWidget {
  const _PersonChip({
    required this.label,
    required this.spoken,
    required this.leading,
    required this.onTap,
    this.chosen,
  });

  final String label, spoken;
  final Widget leading;
  final VoidCallback onTap;

  /// Null for a chip that does something instead.
  final bool? chosen;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, on = chosen ?? false;
    return Pressable(
      onTap: onTap,
      label: spoken,
      selected: chosen,
      haptic: false,
      depth: 0.94,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: AnimatedContainer(
          duration: Motion.reduced(context) ? Duration.zero : Motion.quick,
          curve: Motion.out,
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.fromLTRB(5, 4, 15, 4),
          decoration: BoxDecoration(
            color: on ? pal.primary : pal.surface,
            borderRadius: Corner.large,
            border: Border.all(color: on ? pal.primary : pal.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              ExcludeSemantics(child: leading),
              Flexible(
                child: Text(
                  label,
                  style: context.text.titleSmall!.copyWith(color: on ? pal.onPrimary : pal.ink),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The two things worth asking on the way to something else. The rest is on the family page.
class _NewPerson extends ConsumerStatefulWidget {
  const _NewPerson();

  @override
  ConsumerState<_NewPerson> createState() => _NewPersonState();
}

class _NewPersonState extends ConsumerState<_NewPerson> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  String _relation = '';

  static const _relations = [
    'Mother',
    'Father',
    'Wife',
    'Husband',
    'Daughter',
    'Son',
    'Grandmother',
    'Grandfather',
    'Friend',
  ];

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await ref
        .read(apiProvider)
        .savePatient(Patient(id: '', name: _name.text.trim(), relation: _relation));
    if (mounted) popIfOnTop(context, true);
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppField(
          label: 'Full name',
          icon: Icons.person_rounded,
          controller: _name,
          autofocus: true,
          maxLength: 60,
          capitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          validator: (name) => name!.trim().isEmpty ? 'Please enter a name.' : null,
        ),
        const SizedBox(height: Gap.m),
        ChoiceChips(
          wraps: true,
          value: _relation,
          onChanged: (r) => setState(() => _relation = r),
          options: [for (final r in _relations) Choice(r, r)],
        ),
        const SizedBox(height: Gap.xl),
        CapsuleButton(
          label: 'Add to family',
          celebrate: false,
          onPressed: () => checkForm(_form) ? _save() : null,
        ),
      ],
    ),
  );
}
