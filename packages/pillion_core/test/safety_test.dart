import 'package:pillion_core/pillion_core.dart';
import 'package:test/test.dart';

Product item(String name, String salt, [DosageForm form = DosageForm.tablet]) => Product(
  id: name,
  name: name,
  salt: salt,
  form: form,
  maker: 'Maker',
  categoryId: 'c',
  pack: 'Strip',
  mrp: Money.of(10),
  price: Money.of(9),
  createdAt: DateTime(2026),
);

Patient person(String name, String relation, List<String> allergies) =>
    Patient(id: name, name: name, relation: relation, allergies: allergies);

void main() {
  final paracetamol = item('Paracetamol 650', 'Paracetamol');
  final coldRelief = item('Cold relief', 'Paracetamol 500 mg + Phenylephrine 10 mg');
  final amoxicillin = item('Amoxicillin 500', 'Amoxicillin', DosageForm.capsule);
  final ibuprofen = item('Ibuprofen 400', 'Ibuprofen');
  final cetirizine = item('Cetirizine 10', 'Cetirizine');

  test('reads ingredients out of combined names', () {
    expect(ingredientsOf(coldRelief), ['paracetamol', 'phenylephrine']);
    expect(ingredientsOf(item('A', 'Amoxicillin (as trihydrate) and Clavulanic acid')), [
      'amoxicillin',
      'clavulanic acid',
    ]);
    expect(ingredientsOf(item('T', 'Digital thermometer', DosageForm.device)), isEmpty);
  });

  test('uses the name people know, and leaves out what an ingredient is bound to', () {
    expect(ingredientsOf(item('D3', 'Cholecalciferol (vitamin D3) 60000 IU')), ['vitamin D3']);
    expect(ingredientsOf(item('Zinc', 'Zinc sulphate 20 mg')), ['zinc']);
    expect(ingredientsOf(item('Eno', 'Sodium bicarbonate')), ['sodium bicarbonate']);
    expect(
      safetyNotes([item('A', 'Metoprolol succinate'), item('B', 'Metoprolol tartrate')]),
      hasLength(1),
    );
  });

  test('the same ingredient in two medicines', () {
    final notes = safetyNotes([paracetamol, coldRelief, cetirizine]);
    expect(notes, hasLength(1));
    expect(notes.single.kind, SafetyKind.sameIngredient);
    expect(notes.single.title, 'Paracetamol twice');
    expect(
      notes.single.text,
      'Paracetamol 650 and Cold relief both contain paracetamol. '
      'Ask the pharmacist before taking them together.',
    );
    expect(notes.single.productIds, ['Paracetamol 650', 'Cold relief']);
  });

  test('two products sharing two ingredients give one note', () {
    final notes = safetyNotes([coldRelief, item('Flu', 'Phenylephrine + Paracetamol')]);
    expect(notes.single.title, 'Paracetamol and phenylephrine twice');
  });

  test('two forms of one medicine', () {
    final note = safetyNotes([cetirizine, item('Monty LC', 'Montelukast + Levocetirizine')]).single;
    expect(note.title, 'Nearly the same medicine');
    expect(
      note.text,
      'Cetirizine 10 and Monty LC contain cetirizine and levocetirizine, which work in the same '
      'way. Ask the pharmacist before taking them together.',
    );
  });

  test('a cream is not a second dose, but baby drops are', () {
    expect(
      safetyNotes([item('Gel', 'Diclofenac', DosageForm.cream), item('Tab', 'Diclofenac')]),
      isEmpty,
    );
    final drops = item('Baby drops', 'Paracetamol', DosageForm.drops);
    expect(safetyNotes([drops, paracetamol]).single.title, 'Paracetamol twice');
  });

  test('allergies match by family, not only by name', () {
    final notes = safetyNotes(
      [amoxicillin, cetirizine],
      patients: [
        person('Meera', 'Mother', ['Penicillin']),
      ],
    );
    expect(notes.single.kind, SafetyKind.allergy);
    expect(notes.single.title, 'Penicillin allergy');
    expect(
      notes.single.text,
      'Meera is allergic to penicillin. Check Amoxicillin 500 with the pharmacist first.',
    );
    expect(
      safetyNotes(
        [ibuprofen],
        patients: [
          person('Asha', 'Self', ['aspirin']),
        ],
      ).single.text,
      'Asha is allergic to aspirin. Check Ibuprofen 400 with the pharmacist first.',
    );
  });

  test('an antiseptic can cause an allergy too', () {
    final liquid = item('Antiseptic', 'Chlorhexidine and cetrimide', DosageForm.care);
    final family = [
      person('Ravi', 'Self', ['Chlorhexidine']),
    ];
    expect(safetyNotes([liquid], patients: family).single.productIds, ['Antiseptic']);
  });

  test('stays quiet when there is nothing certain to say', () {
    final family = [
      person('Meera', 'Mother', ['Penicillin', 'Peanuts', 'x']),
    ];
    expect(safetyNotes([paracetamol, cetirizine, ibuprofen], patients: family), isEmpty);
    expect(safetyNotes([], patients: family), isEmpty);
    expect(safetyNotes([amoxicillin]), isEmpty);
  });
}
