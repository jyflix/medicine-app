import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/form_parts.dart';
import '../common/leave_guard.dart';
import '../common/living_list.dart';
import '../staff/leads.dart';
import '../staff/pulse.dart';
import 'manage/audience.dart';
import 'manage/phones.dart';

/// Writes a message to everybody at once. While you type, it is already there on the phones
/// of the people who get it.
class BroadcastScreen extends ConsumerStatefulWidget {
  const BroadcastScreen({super.key, this.closedOn});

  /// The holiday that the message is about. It is written already then.
  final DateTime? closedOn;

  @override
  ConsumerState<BroadcastScreen> createState() => _BroadcastScreenState();
}

class _BroadcastScreenState extends ConsumerState<BroadcastScreen> with EveryMinute {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController(), _body = TextEditingController();
  Set<Role> _to = {Role.customer};
  String _lead = '';

  /// How many messages were sent from here.
  int _sent = 0;

  /// Whether somebody has said yes to the message on the page. Only then may the button say
  /// that it worked.
  bool _sure = false;

  /// The message on the page is on its way, so there is nothing to lose.
  bool _gone = false;

  @override
  void initState() {
    super.initState();
    final day = widget.closedOn;
    if (day == null) return;
    _title.text = 'We are closed on ${weekdayLabel(day.weekday)}, ${dateLabel(day, now)}';
    _body.text = 'Please order a day earlier, so that you have what you need.';
    _offered = _words;
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  (String, String) get _words => (_title.text.trim(), _body.text.trim());

  /// What was there when the page opened. Nobody has to be asked before they leave that behind.
  (String, String) _offered = ('', '');

  bool get _dirty => !_gone && _words != ('', '') && _words != _offered;

  /// The chosen roles that still have somebody in them.
  Set<Role> _roles(Map<Role, int> audience) => {
    for (final role in _to)
      if (audience.containsKey(role)) role,
  };

  Future<void> _send() async {
    setState(() => _sure = false);
    final audience = ref.read(audienceProvider), roles = _roles(audience);
    final people = count(roles.fold(0, (n, r) => n + audience[r]!), 'person', 'people');
    final sure = await askFirst(
      context,
      title: 'Send this to $people?',
      body: 'It lands on their phones at once and cannot be taken back.',
      confirm: 'Send it',
      cancel: 'Not yet',
    );
    if (!sure || !mounted) return;
    setState(() => _sure = true);
    final title = _title.text.trim(), body = _body.text.trim();
    final sending = ref
        .read(apiProvider)
        .broadcast(
          title: title,
          body: body,
          roles: roles,
          route: roles.contains(Role.customer) ? routeOf(_lead) : '',
        );
    // The question has gone by then, so everybody sees the phones buzz.
    await Future.wait<void>([sending, Future.delayed(Motion.base)]);
    if (!mounted) return;
    setState(() {
      _sent++;
      _gone = true;
    });
    Toast.show(context, 'Sent to $people', tone: Tone.good);
    _startOver(title, body).ignore();
  }

  /// Makes the page ready for the next message. The last one stays on the phones until
  /// everybody has seen it land.
  Future<void> _startOver(String title, String body) async {
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (!mounted) return;
    final isNext = _title.text.trim() != title || _body.text.trim() != body;
    setState(() {
      _gone = false;
      // Somebody quick is already writing the next one.
      if (isNext) return;
      _title.clear();
      _body.clear();
      _lead = '';
    });
    if (!isNext) FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final audience = ref.watch(audienceProvider), roles = _roles(audience);
    if (audience.isEmpty) return const _Nobody();
    final people = roles.fold(0, (n, r) => n + audience[r]!);
    return LeaveGuard(
      fields: [_title, _body],
      dirty: () => _dirty,
      child: Form(
        key: _form,
        child: AppPage(
          title: 'Message everyone',
          bottom: CapsuleButton(
            label: people == 0
                ? 'Send'
                : people == 1
                ? 'Send to 1 person'
                : 'Send to $people people',
            icon: Icons.send_rounded,
            celebrate: _sure,
            onPressed: () => checkForm(_form) ? _send() : null,
          ),
          slivers: [
            PhonesPreview(
              roles: roles,
              shop: ref.watch(shopProvider).name,
              title: _title.text.trim(),
              body: _body.text.trim(),
              now: now,
              sent: _sent,
            ),
            PageSliver(top: 0, child: SliverToBoxAdapter(child: _fields(audience, roles))),
          ],
        ),
      ),
    );
  }

  /// One column, so that fields that are out of sight are checked as well.
  Widget _fields(Map<Role, int> audience, Set<Role> roles) {
    final before = ref.watch(sentMessagesProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppField(
          label: 'Title',
          hint: 'We are open on Sunday',
          controller: _title,
          capitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          maxLength: 80,
          validator: (text) => text!.trim().isEmpty ? 'Write a title.' : null,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: Gap.m),
        AppField(
          label: 'Message',
          controller: _body,
          capitalization: TextCapitalization.sentences,
          maxLines: 4,
          maxLength: 300,
          onChanged: (_) => setState(() {}),
        ),
        Ask('Who gets it?', child: _receivers(audience, roles)),
        Unfold(
          child: !roles.contains(Role.customer)
              ? null
              : Ask(
                  key: const ValueKey('lead'),
                  'Where does it lead?',
                  hint: roles.length > 1 ? 'For customers' : null,
                  child: LeadPicker(
                    kinds: const [
                      LeadKind.nowhere,
                      LeadKind.offers,
                      LeadKind.category,
                      LeadKind.product,
                      LeadKind.prescription,
                    ],
                    target: _lead,
                    onChanged: (lead) => setState(() => _lead = lead),
                  ),
                ),
        ),
        if (before.isNotEmpty) ...[
          const SizedBox(height: Gap.xl),
          const SectionTitle('Sent before'),
          const SizedBox(height: Gap.s),
          LivingList<SentMessage>(
            items: before.take(12).toList(),
            idOf: (message) => message.id,
            gap: Gap.s,
            builder: (context, message) => _Sent(message, now: now),
          ),
        ],
      ],
    );
  }

  Widget _receivers(Map<Role, int> audience, Set<Role> roles) => FormField<void>(
    validator: (_) => roles.isEmpty ? 'Choose who gets it.' : null,
    builder: (field) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChoiceChips<Role>.multi(
          wraps: true,
          options: [
            for (final MapEntry(key: role, value: n) in audience.entries)
              Choice(role, role.people, icon: role.icon, badge: n),
          ],
          values: roles,
          onChanged: (roles) {
            setState(() => _to = roles);
            field.reset();
          },
        ),
        Unfold(
          child: field.hasError ? FaultNote(field.errorText!, key: const ValueKey('no')) : null,
        ),
      ],
    ),
  );
}

/// The page of a shop on its first day.
class _Nobody extends StatelessWidget {
  const _Nobody();

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Message everyone',
    children: [
      EmptyState(
        art: const Spot(SpotKind.messages),
        title: 'Nobody to write to yet',
        body: 'Customers can get your messages as soon as they have signed up.',
        action: 'Add a team member',
        onAction: () => context.push<void>(Paths.newStaff).ignore(),
      ),
    ],
  );
}

/// A message that went out earlier.
class _Sent extends StatelessWidget {
  const _Sent(this.message, {required this.now});

  final SentMessage message;
  final DateTime now;

  @override
  Widget build(BuildContext context) => Panel(
    padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(message.title, style: context.text.titleSmall),
        const SizedBox(height: 1),
        Text(
          '${message.to}, by ${message.by}, ${midSentence(agoLabel(message.at, now))}',
          style: context.text.bodySmall,
        ),
      ],
    ),
  );
}
