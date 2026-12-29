import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../common/address_words.dart';

/// Minutes for [km] as the crow flies, in steps of five. Along the streets it is at most as far as
/// two sides of a square instead of its diagonal, so nobody waits longer than they are told here.
int _minutes(double km) => (etaMinutes(km * math.sqrt2) / 5).ceil() * 5;

/// What people ask most, answered from what this pharmacy really does.
List<({IconData icon, String question, String answer})> commonQuestions(
  ShopSettings shop, {
  required bool onThisPhone,
}) => [
  (
    icon: Icons.two_wheeler_rounded,
    question: 'How long does delivery take?',
    answer: [
      'About ${_minutes(1)} minutes if you live close by, and up to ${_minutes(shop.radiusKm)} '
          'at the edge of our area, counted from when the pharmacy accepts your order.',
      'You can also choose a two-hour window in the next three days'
          '${shop.expressFee.isPositive ? ', which saves the ${shop.expressFee} for coming at once' : ''}.',
      'We deliver up to ${shop.reach} from the pharmacy.',
    ].join('\n\n'),
  ),
  (
    icon: Icons.description_rounded,
    question: 'When do I need a prescription?',
    answer:
        'For every medicine marked Rx. Take a photo of the paper, or choose one you have '
        'sent before.\n\nA pharmacist reads it before anything is packed, and writes to you if '
        'something is not clear.',
  ),
  (
    icon: Icons.payments_rounded,
    question: 'How can I pay?',
    answer:
        'With cash, UPI or card when the order is at your door, or from your wallet when '
        'you order.\n\nThe bill is shown before you order. It only changes if something turns '
        'out to be missing. Then it gets smaller, or we ask you whether something else will do. '
        'You see what that costs before you say yes.',
  ),
  (
    icon: Icons.undo_rounded,
    question: 'Can I cancel an order?',
    answer:
        'Yes, until it is packed. Open the order to do it.\n\nWhat you have paid is back in '
        'your wallet at once. The same happens if we have to cancel it.',
  ),
  (
    icon: Icons.assignment_return_rounded,
    question: 'Can I give medicines back?',
    answer:
        'Not once they have been delivered. We cannot know how they were kept, so nobody '
        'else could safely take them.\n\nIf something is wrong, damaged or missing, write to us '
        'with a photo and we put it right.',
  ),
  (
    icon: Icons.lock_rounded,
    question: 'Who sees what I write down here?',
    answer: [
      onThisPhone
          ? 'This is a demo, so everything stays on this phone.'
          : 'Everything is kept by ${shop.name}, and goes nowhere else.',
      'Whoever checks and packs your orders sees prescriptions, allergies and conditions. The '
          'help team sees your orders and what you write in messages, also in a question to the '
          'pharmacist. A rider sees your address and phone number, and only while bringing your '
          'order. Your reminders are yours alone.',
      'If you delete your account, all of this goes with it, and so do your reviews. For medicines '
          'on prescription, the pharmacy has to keep the names of the patient and the doctor.',
    ].join('\n\n'),
  ),
];

/// Questions that unfold into their answers.
class Questions extends StatefulWidget {
  const Questions(this.all, {super.key});

  final List<({IconData icon, String question, String answer})> all;

  @override
  State<Questions> createState() => _QuestionsState();
}

class _QuestionsState extends State<Questions> {
  final _open = <int>{};

  void _toggle(int i) => setState(() => _open.contains(i) ? _open.remove(i) : _open.add(i));

  @override
  Widget build(BuildContext context) => PanelGroup(
    children: [
      for (final (i, q) in widget.all.indexed)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PanelRow(
              icon: q.icon,
              title: q.question,
              open: _open.contains(i),
              trailing: _Fold(open: _open.contains(i)),
              onTap: () => _toggle(i),
            ),
            Unfold(
              child: !_open.contains(i)
                  ? null
                  : Padding(
                      key: ValueKey(i),
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                      child: Text(q.answer, style: context.text.bodyMedium),
                    ),
            ),
          ],
        ),
    ],
  );
}

/// A plus that turns into a minus.
class _Fold extends StatelessWidget {
  const _Fold({required this.open});

  final bool open;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Springy(
      target: open ? 1 : 0,
      builder: (context, t, _) => CustomPaint(
        size: const Size.square(22),
        painter: _FoldPainter(color: context.pal.muted, t: t),
      ),
    ),
  );
}

class _FoldPainter extends CustomPainter {
  const _FoldPainter({required this.color, required this.t});

  final Color color;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    final c = size.center(Offset.zero);
    const reach = 6.5;
    canvas.drawLine(c - const Offset(reach, 0), c + const Offset(reach, 0), line);
    final up = reach * (1 - t).clamp(0.0, 1.0);
    if (up > 0.2) canvas.drawLine(c - Offset(0, up), c + Offset(0, up), line);
  }

  @override
  bool shouldRepaint(_FoldPainter old) => color != old.color || t != old.t;
}
