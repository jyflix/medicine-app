import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/leave_guard.dart';
import '../../common/tickets.dart';
import '../rides.dart';

/// Ambulance, police and fire brigade in India.
const _emergency = '112';

/// Everything a rider can do when something is wrong: call for help, call the pharmacy or
/// write to it.
Future<void> openRiderHelp(BuildContext context) async {
  // The sheet only says what was chosen, so that it is gone before the next thing opens.
  final next = await showAppSheet<Future<void> Function(BuildContext)>(
    context,
    title: 'Help',
    builder: (_) => const _Help(),
  );
  if (next != null && context.mounted) await next(context);
}

class _Help extends ConsumerWidget {
  const _Help();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal, me = ref.watch(sessionProvider)?.userId ?? '';
    final shop = ref.row(Col.settings, 'shop'), now = ref.watch(clockProvider)();
    final tickets = ref.watch(ticketsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          color: pal.badSoft,
          onTap: () => Launch.call(context, _emergency).ignore(),
          label: 'After an accident, call $_emergency first',
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'After an accident, call $_emergency',
                      style: context.text.titleLarge!.copyWith(color: pal.bad),
                    ),
                    const SizedBox(height: 2),
                    Text('You come first. The delivery can wait.', style: context.text.bodyLarge),
                  ],
                ),
              ),
              const SizedBox(width: Gap.m),
              IconWell(Icons.call_rounded, color: pal.bad, ink: pal.badSoft, size: 56),
            ],
          ),
        ),
        const SizedBox(height: Gap.m),
        PanelGroup(
          children: [
            if (shop != null && shop.phone.isNotEmpty)
              PanelRow(
                icon: Icons.call_rounded,
                title: 'Call the pharmacy',
                subtitle: phoneLabel(shop.phone),
                onTap: () => Launch.call(context, shop.phone).ignore(),
              ),
            PanelRow(
              icon: Icons.edit_rounded,
              title: 'Write to the pharmacy',
              subtitle: 'About your pay, an order or your account',
              onTap: () => Navigator.pop(context, _write),
            ),
          ],
        ),
        if (tickets.isNotEmpty) ...[
          const SizedBox(height: Gap.s),
          const SectionTitle('What you asked before'),
          const SizedBox(height: Gap.s),
          PanelGroup(
            children: [
              for (final t in tickets.take(5))
                PanelRow(
                  icon: t.state.icon,
                  title: t.subject,
                  subtitle: '${t.state.label}, ${midSentence(agoLabel(t.updatedAt, now))}',
                  trailing: t.unreadFor(me) == 0
                      ? null
                      : Tag('${t.unreadFor(me)} new', color: pal.accent, ink: pal.onAccent),
                  onTap: () => Navigator.pop(
                    context,
                    (BuildContext page) => page.push<void>(Paths.chat(t.id)),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  static Future<void> _write(BuildContext page) async {
    final thread = await showAppSheet<ChatThread>(
      page,
      title: 'Write to the pharmacy',
      builder: (_) => const _Letter(),
    );
    if (thread != null && page.mounted) await page.push<void>(Paths.chat(thread.id));
  }
}

/// A few words to the pharmacy, with the order they are about if one is under way.
class _Letter extends ConsumerStatefulWidget {
  const _Letter();

  @override
  ConsumerState<_Letter> createState() => _LetterState();
}

class _LetterState extends ConsumerState<_Letter> {
  final _form = GlobalKey<FormState>();
  final _words = TextEditingController();
  late String _topic = ref.read(jobsProvider).isEmpty ? 'Payment' : 'Delivery';
  bool _aboutJob = true;

  /// The same four words the support team sorts by.
  static const _topics = ['Delivery', 'Payment', 'Order', 'Account'];

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  Future<void> _send(Order? job) async {
    final words = _words.text.trim();
    final thread = await ref
        .read(apiProvider)
        .openTicket(
          subject: _subject(words),
          text: words,
          topic: _topic,
          orderId: _aboutJob ? job?.id : null,
        );
    if (mounted) popIfOnTop(context, thread);
  }

  /// The first sentence says what it is about, so nobody has to type a heading as well. A dot after
  /// only a few letters does not end one, because it may belong to "Rs." or "St.".
  static String _subject(String words) {
    final line = words.split('\n').first.trim();
    final first = RegExp(r'^.{8,}?(?=[.!?]+(\s|$))').stringMatch(line) ?? line;
    if (first.length <= 60) return first;
    final cut = first.substring(0, 60), space = cut.lastIndexOf(' ');
    return '${space > 30 ? cut.substring(0, space) : cut}…';
  }

  @override
  Widget build(BuildContext context) {
    final job = ref.watch(jobsProvider).firstOrNull;
    return LeaveGuard(
      fields: [_words],
      dirty: () => _words.text.trim().isNotEmpty,
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ChoiceChips(
              value: _topic,
              wraps: true,
              options: [for (final t in _topics) Choice(t, t)],
              onChanged: (t) => setState(() => _topic = t),
            ),
            const SizedBox(height: Gap.m),
            if (job != null)
              SwitchRow(
                title: 'About ${job.number}',
                subtitle: 'Your delivery under way',
                value: _aboutJob,
                onChanged: (on) => setState(() => _aboutJob = on),
              ),
            AppField(
              label: 'What happened?',
              controller: _words,
              autofocus: true,
              maxLines: 6,
              maxLength: 1000,
              capitalization: TextCapitalization.sentences,
              validator: (words) =>
                  words!.trim().isEmpty ? 'Write a few words about what happened.' : null,
            ),
            const SizedBox(height: Gap.l),
            CapsuleButton(
              label: 'Send',
              icon: Icons.send_rounded,
              celebrate: false,
              onPressed: () => checkForm(_form) ? _send(job) : null,
            ),
          ],
        ),
      ),
    );
  }
}
