import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../recalls.dart';

/// Calls a batch back: what is wrong with it, and what happens the moment the button is pressed.
/// Stands in a sheet, which it closes when it is done.
class RecallForm extends ConsumerStatefulWidget {
  const RecallForm({super.key, required this.product, required this.batchNo});

  final Product product;

  /// May be sold out by now.
  final String batchNo;

  @override
  ConsumerState<RecallForm> createState() => _RecallFormState();
}

class _RecallFormState extends ConsumerState<RecallForm> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();

  /// What it mostly is, one tap away. Customers read these words too.
  static const _usual = [
    'Recalled by the maker',
    'May be too weak',
    'May be contaminated',
    'Wrong label',
  ];

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _pick(String words) => setState(
    () => _reason.value = TextEditingValue(
      text: words,
      selection: TextSelection.collapsed(offset: words.length),
    ),
  );

  Future<void>? _recall() => checkForm(_form) ? _send() : null;

  Future<void> _send() async {
    await ref.read(apiProvider).recallBatch(widget.product.id, widget.batchNo, _reason.text.trim());
    // The page below stamps the batch, which says more than a message on top of it.
    if (mounted) popIfOnTop(context);
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Reason', style: context.text.titleMedium),
        const SizedBox(height: Gap.xs),
        ListenableBuilder(
          listenable: _reason,
          builder: (context, _) => ChoiceChips(
            wraps: true,
            value: _reason.text,
            onChanged: _pick,
            options: [for (final words in _usual) Choice(words, words)],
          ),
        ),
        const SizedBox(height: Gap.m),
        AppField(
          controller: _reason,
          label: 'Message to customers',
          maxLines: 4,
          maxLength: 200,
          capitalization: TextCapitalization.sentences,
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.done,
          validator: (typed) => typed!.trim().isEmpty ? 'Enter a reason' : null,
        ),
        const SizedBox(height: Gap.l),
        _WhatHappens(product: widget.product, batchNo: widget.batchNo),
        const SizedBox(height: Gap.xl),
        CapsuleButton(
          label: 'Recall batch',
          tone: ButtonTone.danger,
          celebrate: false,
          onPressed: _recall,
        ),
      ],
    ),
  );
}

/// Whom and what it touches, so that nobody presses the button without knowing.
class _WhatHappens extends ConsumerWidget {
  const _WhatHappens({required this.product, required this.batchNo});

  final Product product;
  final String batchNo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final left = product.batches
        .where((b) => b.batchNo == batchNo)
        .fold(0, (sum, b) => sum + b.qty);
    final waiting = [
      for (final o in ref.watch(openOrdersProvider))
        if (o.packsOf(product.id, batchNo).isNotEmpty) o.number,
    ];
    final people = ref
        .watch(batchBuyersProvider((productId: product.id, batchNo: batchNo)))
        .value
        ?.where((b) => b.canHear(null))
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Gap.m,
      children: [
        _Line(
          Icons.inventory_2_outlined,
          left == 0 ? 'None in stock' : '${packs(left)} will be off sale',
        ),
        if (waiting.isNotEmpty)
          _Line(
            Icons.shopping_bag_outlined,
            '${waiting.length > 2 ? '${waiting.length} orders' : joinWords(waiting)} affected',
          ),
        _Line(Icons.people_outline_rounded, switch (people) {
          null => 'Customers will be informed',
          0 => 'No customers to inform',
          _ => '${count(people, 'customer')} to inform',
        }),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.icon, this.words);

  final IconData icon;
  final String words;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(icon, size: 22, color: context.pal.muted),
      const SizedBox(width: Gap.m),
      Expanded(
        child: Swap(
          duration: Motion.quick,
          alignment: Alignment.topLeft,
          child: Text(words, key: ValueKey(words)),
        ),
      ),
    ],
  );
}
