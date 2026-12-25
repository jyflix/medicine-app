import 'dart:math';

import 'package:pillion_core/pillion_core.dart';
import 'package:test/test.dart';

Product item(
  String name, {
  String salt = '',
  String strength = '',
  String maker = 'Maker',
  DosageForm form = DosageForm.tablet,
  List<String> uses = const [],
  String? barcode,
  int sold = 0,
}) => Product(
  id: name,
  name: name,
  salt: salt,
  strength: strength,
  maker: maker,
  form: form,
  uses: uses,
  barcode: barcode,
  sold: sold,
  categoryId: 'c',
  pack: 'Strip',
  mrp: Money.of(10),
  price: Money.of(9),
  createdAt: DateTime(2026),
);

void main() {
  final shelf = [
    item('Paracetamol 650', salt: 'Paracetamol', strength: '650 mg', uses: ['Fever', 'Headache']),
    item('Paracetamol 500', salt: 'Paracetamol', strength: '500 mg', uses: ['Fever'], sold: 90),
    item('Cold relief', salt: 'Paracetamol + Cetirizine', uses: ['Runny nose', 'Fever']),
    item('Metformin 500', salt: 'Metformin', strength: '500 mg', maker: 'Nilgiri Labs'),
    item(
      'Honey cough syrup',
      salt: 'Dextromethorphan',
      form: DosageForm.syrup,
      uses: ['Dry cough'],
    ),
    item('Vitamin D3', salt: 'Cholecalciferol', strength: '60000 IU', barcode: '8901234567890'),
  ];
  List<String> find(String query) => [for (final p in searchProducts(shelf, query)) p.name];

  test('the name wins, then what sells', () {
    expect(find('para'), ['Paracetamol 500', 'Paracetamol 650', 'Cold relief']);
    expect(find('paracetamol 650').first, 'Paracetamol 650');
    expect(find('650mg'), ['Paracetamol 650']);
  });

  test('finds by ingredient, use, maker and form', () {
    expect(find('cetirizine'), ['Cold relief']);
    expect(find('fever'), containsAll(['Paracetamol 650', 'Paracetamol 500', 'Cold relief']));
    expect(find('nilgiri'), ['Metformin 500']);
    expect(find('syrup cough'), ['Honey cough syrup']);
  });

  test('forgives slips only when nothing matches', () {
    expect(find('paracetmol'), containsAll(['Paracetamol 500', 'Paracetamol 650']));
    expect(find('metfromin'), ['Metformin 500']);
    expect(find('vitamn d3'), ['Vitamin D3']);
    expect(find('cough'), ['Honey cough syrup']);
  });

  test('every word has to match', () {
    expect(find('paracetamol syrup'), isEmpty);
    expect(find('zzzz'), isEmpty);
    expect(find('   '), isEmpty);
    expect(find('?!'), isEmpty);
  });

  test('a barcode finds exactly one product', () {
    expect(find('8901234567890'), ['Vitamin D3']);
    expect(find('\u200B8901234567890\n'), ['Vitamin D3']);
  });

  test('reads every script, with or without the marks that join letters', () {
    final shelf = [
      for (final name in ['ಅರಿಶಿನ ಪುಡಿ', 'हल्दी पाउडर', 'ರಾಜ್\u200Cಕುಮಾರ್ ತೈಲ', 'Dolo 650'])
        item(name),
    ];
    for (final (typed, name) in [
      for (final p in shelf) (p.name, p.name),
      ('ಅರಿ', 'ಅರಿಶಿನ ಪುಡಿ'),
      ('हलदी', 'हल्दी पाउडर'),
      ('ರಾಜ್ಕುಮಾರ್', 'ರಾಜ್\u200Cಕುಮಾರ್ ತೈಲ'),
    ]) {
      expect([for (final p in searchProducts(shelf, typed)) p.name], [name], reason: typed);
    }
  });

  test('a pasted page takes no longer than a few words', () {
    final shelf = [for (var i = 0; i < 500; i++) item('Medicine $i')];
    int quickest(String query) => Iterable.generate(5, (_) {
      final watch = Stopwatch()..start();
      searchProducts(shelf, query);
      return watch.elapsedMicroseconds;
    }).reduce(min);
    final words = quickest('medicine medicine medicine');
    expect(quickest('medicine ' * 4000), lessThan(words * 20 + 5000), reason: 'In µs');
  });
}
