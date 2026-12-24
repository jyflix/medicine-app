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

  test('creams and drops do not count as a second dose', () {
    expect(
      safetyNotes([item('Gel', 'Diclofenac', DosageForm.cream), item('Tab', 'Diclofenac')]),
      isEmpty,
    );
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

  test('stays quiet when there is nothing certain to say', () {
    final family = [
      person('Meera', 'Mother', ['Penicillin', 'Peanuts', 'x']),
    ];
    expect(safetyNotes([paracetamol, cetirizine, ibuprofen], patients: family), isEmpty);
    expect(safetyNotes([], patients: family), isEmpty);
    expect(safetyNotes([amoxicillin]), isEmpty);
  });
}
