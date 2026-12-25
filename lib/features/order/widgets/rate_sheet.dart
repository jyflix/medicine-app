import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/order_words.dart';

/// Asks for stars for the pharmacy and the rider. Both start at [stars], which is what the
/// person tapped on the way here.
Future<void> rateOrder(BuildContext context, Order order, {required int stars}) =>
    showAppSheet<void>(
      context,
      title: 'How was it?',
      builder: (_) => _RateForm(order: order, stars: stars),
    );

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

  @override
  void dispose() {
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
    if (!mounted) return;
    Navigator.pop(context);
    Toast.show(context, 'Thank you for telling us', icon: Icons.favorite_rounded);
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
          value: _shop,
          onChanged: (stars) => setState(() => _shop = stars),
        ),
        if (name != null) ...[
          const SizedBox(height: Gap.xl),
          _Stars(
            who: name,
            what: bill.tip.isPositive
                ? 'Your tip of ${bill.tip} is theirs, whatever you say here'
                : 'How the bag was brought to you',
            value: _rider,
            onChanged: (stars) => setState(() => _rider = stars),
          ),
        ],
        const SizedBox(height: Gap.xl),
        AppField(
          label: 'Anything to add?',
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
