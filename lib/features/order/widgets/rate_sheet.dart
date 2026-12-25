import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/help_sheet.dart';
import '../../common/order_words.dart';

/// So few stars for the pharmacy mean that something is wrong with what came.
const _unhappy = 2;

/// Asks for stars for the pharmacy and the rider. Both run up to [stars], which is what the
/// person tapped on the way here. Whoever is not happy with the pharmacy gets to the help from
/// here. Completes with whether anything was sent.
Future<bool> rateOrder(BuildContext context, Order order, {required int stars}) async {
  // The stars that were tapped leave the page as soon as they are given.
  final overlay = Navigator.of(context, rootNavigator: true).overlay!;
  final given = await showAppSheet<int>(
    context,
    title: 'How was it?',
    builder: (_) => _RateForm(order: order, stars: stars),
  );
  if (given == null || !overlay.mounted) return given != null;
  if (given <= _unhappy) {
    await askForHelp(overlay.context, order: order, title: 'What went wrong?');
  } else {
    Toast.show(
      overlay.context,
      'Thank you for telling us',
      icon: Icons.favorite_rounded,
      on: overlay,
    );
  }
  return true;
}

class _RateForm extends ConsumerStatefulWidget {
  const _RateForm({required this.order, required this.stars});

  final Order order;
  final int stars;

  @override
  ConsumerState<_RateForm> createState() => _RateFormState();
}

class _RateFormState extends ConsumerState<_RateForm> {
  final _words = TextEditingController();
  late int _shop = widget.stars, _rider = widget.stars;

  /// How many rows have their stars yet. They light up once the sheet is up, one row after the
  /// other, so that people see their own stars arrive.
  int _lit = 0;
  Timer? _next;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_lit > 0 || _next != null) return;
    if (Motion.reduced(context)) {
      _lit = 2;
    } else {
      _next = Timer(Motion.base, _light);
    }
  }

  void _light() {
    setState(() => _lit++);
    if (_lit < 2) _next = Timer(const Duration(milliseconds: 120), _light);
  }

  @override
  void dispose() {
    _next?.cancel();
    _words.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    await ref
        .read(apiProvider)
        .rateOrder(
          widget.order.id,
          shopStars: _shop,
          riderStars: _rider,
          comment: _words.text.trim(),
        );
    if (mounted) Navigator.pop(context, _shop);
  }

  @override
  Widget build(BuildContext context) {
    final Order(:rider, :bill) = widget.order;
    final name = rider == null ? null : firstNameOf(rider.name);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Stars(
          who: 'The pharmacy',
          what: 'What you got and how it was packed',
          value: _lit < 1 ? 0 : _shop,
          onChanged: (stars) => setState(() => _shop = stars),
        ),
        if (name != null) ...[
          const SizedBox(height: Gap.xl),
          _Stars(
            who: name,
            what: bill.tip.isPositive
                ? 'Your tip of ${bill.tip} is theirs, whatever you say here'
                : 'How the bag was brought to you',
            value: _lit < 2 ? 0 : _rider,
            onChanged: (stars) => setState(() => _rider = stars),
          ),
        ],
        const SizedBox(height: Gap.xl),
        AppField(
          label: 'Anything else?',
          controller: _words,
          maxLines: 4,
          maxLength: 500,
          capitalization: TextCapitalization.sentences,
        ),
        const SizedBox(height: Gap.l),
        CapsuleButton(label: 'Send', onPressed: _send),
      ],
    );
  }
}

class _Stars extends StatelessWidget {
  const _Stars({
    required this.who,
    required this.what,
    required this.value,
    required this.onChanged,
  });

  final String who;
  final String what;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(who, style: context.text.titleMedium, textAlign: TextAlign.center),
      Text(what, style: context.text.bodySmall, textAlign: TextAlign.center),
      const SizedBox(height: 4),
      StarPicker(value: value, label: 'Rating for $who', onChanged: onChanged),
    ],
  );
}
