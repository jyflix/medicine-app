import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/living_list.dart';
import '../../staff/shelves.dart';
import '../bill.dart';
import '../regulars.dart';
import 'is_it_them.dart';
import 'landing.dart';
import 'regular.dart';
import 'till_sheets.dart';

/// Whose bill it is: somebody with an account, found by a few letters or figures, or a name and
/// a number to write on it. Nobody has to give one.
Future<void> askForCustomer(BuildContext context, WidgetRef ref) => ref
    .read(tillSheetsProvider.notifier)
    .show<void>(context, title: 'Customer', body: const _Customer());

class _Customer extends ConsumerStatefulWidget {
  const _Customer();

  @override
  ConsumerState<_Customer> createState() => _CustomerState();
}

class _CustomerState extends ConsumerState<_Customer> {
  final _form = GlobalKey<FormState>();
  late final CounterBill _before = ref.read(counterBillProvider);
  late final _who = TextEditingController(
    text: _before.customer.isEmpty ? _before.phone : _before.customer,
  );

  /// The number that goes with the name, or the name that goes with the number.
  late final _more = TextEditingController(text: _before.customer.isEmpty ? '' : _before.phone);
  late bool _byNumber = _isNumber(_who.text);

  @override
  void dispose() {
    _who.dispose();
    _more.dispose();
    super.dispose();
  }

  static bool _isNumber(String typed) => RegExp(r'^[+\d][\d\s-]*$').hasMatch(typed.trim());

  void _type(String typed) => setState(() {
    if (_isNumber(typed) == _byNumber) return;
    // What goes with it is of the other kind now.
    _byNumber = !_byNumber;
    _more.clear();
  });

  /// The next pack may be scanned before anybody was chosen. It belongs on the bill, not in here.
  void _enter(String typed) {
    final product = byBarcode(ref.read(productsProvider), typed.trim());
    if (product == null) return _write();
    _who.clear();
    _type('');
    if (ref.read(counterBillProvider.notifier).add(product)) {
      Toast.show(context, '${product.name} added');
    } else {
      sayNoMore(context, ref, product);
    }
  }

  void _write() {
    if (!checkForm(_form)) return;
    final (name, phone) = _byNumber ? (_more.text, _who.text) : (_who.text, _more.text);
    ref.read(counterBillProvider.notifier).noteCustomer(name: name, phone: phone);
    Navigator.pop(context);
  }

  /// Their face goes from the list to the top of the bill.
  Future<void> _choose(AppUser person) async {
    final keeper = ref.read(counterBillProvider.notifier);
    final isThem = await askWhetherItIsThem(context, person);
    if (isThem == null || !mounted) return;
    if (!isThem) {
      keeper.noteCustomer(name: person.name, phone: person.phone);
      return Navigator.pop(context);
    }
    keeper.chooseCustomer(person);
    Haptics.snap();
    Landing.travel(
      context,
      from: _faceOf(person),
      to: customerFace,
      draw: (_) => FittedBox(
        child: Avatar(name: person.name, tint: person.tint, size: _face),
      ),
    );
    Navigator.pop(context);
  }

  static const _face = 42.0;

  static String _faceOf(AppUser person) => 'face/${person.id}';

  @override
  Widget build(BuildContext context) {
    final typed = _who.text.trim(), now = ref.watch(clockProvider)();
    final lastHere = ref.watch(lastHereProvider);
    final found = findRegulars(ref.watch(regularsProvider), typed, lastHere: lastHere);
    final had = _before.customer.isNotEmpty || _before.phone.isNotEmpty;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppField(
            controller: _who,
            label: 'Name or phone number',
            icon: Icons.person_search_rounded,
            autofocus: true,
            capitalization: TextCapitalization.words,
            textInputAction: TextInputAction.done,
            maxLength: 60,
            validator: (typed) => _isNumber(typed!) ? PhoneField.check(typed) : null,
            onChanged: _type,
            onSubmitted: _enter,
          ),
          LivingList(
            items: found,
            idOf: (person) => person.id,
            gap: 0,
            builder: (context, person) => PanelRow(
              leading: Landing(
                _faceOf(person),
                child: ExcludeSemantics(
                  child: Avatar(name: person.name, tint: person.tint, size: _face),
                ),
              ),
              title: person.name,
              subtitle: [
                phoneLabel(person.phone),
                if (lastHere[person.id] case final at?)
                  'last here ${midSentence(dayLabel(at, now))}',
              ].join(', '),
              onTap: () => _choose(person),
            ),
          ),
          Unfold(
            child: typed.length < 2 || found.isNotEmpty
                ? null
                : Padding(
                    key: ValueKey(_byNumber),
                    padding: const EdgeInsets.only(top: Gap.m),
                    child: _byNumber
                        ? AppField(
                            controller: _more,
                            label: 'Name',
                            icon: Icons.person_outline_rounded,
                            helper: 'You can leave it empty.',
                            capitalization: TextCapitalization.words,
                            textInputAction: TextInputAction.done,
                            maxLength: 60,
                            onSubmitted: (_) => _write(),
                          )
                        : PhoneField(
                            controller: _more,
                            helper: 'You can leave it empty.',
                            validator: (typed) =>
                                typed!.trim().isEmpty ? null : PhoneField.check(typed),
                            onSubmitted: (_) => _write(),
                          ),
                  ),
          ),
          const SizedBox(height: Gap.xl),
          CapsuleButton(
            label: typed.isEmpty && had ? 'Take the name off' : 'Write it on the bill',
            // With their face in sight, a tap on it is the thing to do.
            tone: found.isEmpty ? ButtonTone.primary : ButtonTone.soft,
            onPressed: typed.isEmpty && !had ? null : _write,
            celebrate: false,
          ),
        ],
      ),
    );
  }
}
