import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/form_parts.dart';
import '../common/leave_guard.dart';
import '../staff/leads.dart';
import '../staff/pulse.dart';
import 'manage/audience.dart';
import 'manage/audience_picker.dart';
import 'manage/phones.dart';
import 'manage/sent_sheet.dart';

/// Writes a notification to everyone, or to some of the roles. While you type, it is already
/// there on the phones of the people who get it.
class BroadcastScreen extends ConsumerStatefulWidget {
  const BroadcastScreen({super.key, this.closedOn});

  /// The holiday that the notification is about. It is written already then, for the customers.
  final DateTime? closedOn;

  @override
  ConsumerState<BroadcastScreen> createState() => _BroadcastScreenState();
}

class _BroadcastScreenState extends ConsumerState<BroadcastScreen> with MinutePage {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController(), _body = TextEditingController();
  final _scroll = ScrollController();

  /// Null is everyone.
  late Set<Role>? _to = widget.closedOn == null ? null : {Role.customer};
  String _lead = '';

  /// How many notifications were sent from here.
  int _sent = 0;

  /// Whether somebody has said yes to what is on the page. Only then may the button say that it
  /// worked.
  bool _sure = false;

  /// What is on the page is on its way, so there is nothing to lose.
  bool _gone = false;

  @override
  void initState() {
    super.initState();
    final day = widget.closedOn;
    if (day == null) return;
    _title.text = 'Closed on ${weekdayShort(day.weekday)}, ${dateLabel(day, now)}';
    _body.text = 'Order a day early to get your medicines in time.';
    _offered = _words;
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _scroll.dispose();
    super.dispose();
  }

  (String, String) get _words => (_title.text.trim(), _body.text.trim());

  /// What was there when the page opened. Nobody has to be asked before they leave that behind.
  (String, String) _offered = ('', '');

  bool get _dirty => !_gone && _words != ('', '') && _words != _offered;

  /// The chosen roles that still have somebody in them.
  Set<Role> _roles(Map<Role, int> audience) => {
    for (final role in audience.keys)
      if (_to?.contains(role) ?? true) role,
  };

  Future<void> _send() async {
    setState(() => _sure = false);
    final audience = ref.read(audienceProvider), roles = _roles(audience);
    final people = count(roles.fold(0, (n, r) => n + audience[r]!), 'person', 'people');
    final sure = await askFirst(
      context,
      title: 'Send to $people?',
      body: 'You cannot take it back.',
      confirm: 'Send',
      cancel: 'Not now',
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
    Toast.show(
      context,
      'Sent to $people',
      tone: Tone.good,
      action: 'View',
      onAction: () => showSent(context).ignore(),
    );
    _startOver(title, body).ignore();
  }

  /// Makes the page ready for the next one. The last one stays on the phones until everybody has
  /// seen it land.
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
    if (isNext) return;
    FocusScope.of(context).unfocus();
    Motion.reduced(context)
        ? _scroll.jumpTo(0)
        : _scroll.animateTo(0, duration: Motion.slow, curve: Motion.out).ignore();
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
          title: 'Send notification',
          controller: _scroll,
          actions: [
            RoundButton(
              icon: Icons.history_rounded,
              label: 'Sent',
              onTap: () => showSent(context).ignore(),
            ),
          ],
          bottom: CapsuleButton(
            label: people == 0 ? 'Send' : 'Send to ${count(people, 'person', 'people')}',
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
  Widget _fields(Map<Role, int> audience, Set<Role> roles) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppField(
        label: 'Title',
        hint: 'Open on Sunday',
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
      Ask('Send to', child: _receivers(audience, roles)),
      // Only customers have the pages that a tap can open.
      Unfold(
        child: !roles.contains(Role.customer)
            ? null
            : Padding(
                key: const ValueKey('lead'),
                padding: const EdgeInsets.only(top: Gap.l),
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
    ],
  );

  Widget _receivers(Map<Role, int> audience, Set<Role> roles) => FormField<void>(
    validator: (_) => roles.isEmpty ? 'Choose who gets it.' : null,
    builder: (field) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AudiencePicker(
          audience: audience,
          value: _to,
          onChanged: (to) {
            setState(() => _to = to);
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
    title: 'Send notification',
    children: [
      EmptyState(
        art: const Spot(SpotKind.messages),
        title: 'Nobody to notify yet',
        body: 'Customers appear here once they sign up.',
        action: 'Add staff',
        onAction: () => context.push<void>(Paths.newStaff).ignore(),
      ),
    ],
  );
}
