// Where to read more about a medicine: the pages of MedlinePlus, which the National Library of
// Medicine of the United States keeps for patients.

import 'package:pharmacy_core/pharmacy_core.dart';

/// A page about something that is in a medicine.
typedef Reading = ({
  /// What it is called here, such as "paracetamol".
  String about,

  /// What it is called there, if that is something else, such as "acetaminophen".
  String? there,
  String url,
});

/// The pages about what is in [product], in the order of its ingredients. There are none for what
/// the library does not write about, or not in this form: how to swallow something is of no use to
/// somebody who has to rub it in.
List<Reading> readingAbout(Product product) {
  final pages = switch (product.form) {
    DosageForm.tablet || DosageForm.capsule || DosageForm.syrup || DosageForm.sachet => _swallowed,
    DosageForm.cream || DosageForm.care => _onTheSkin,
    DosageForm.drops => _drops,
    DosageForm.spray => _nose,
    DosageForm.inhaler => _breathedIn,
    DosageForm.injection => _injected,
    DosageForm.device => const <String, String>{},
  };
  // Shops write "A and B", "A + B" and "A & B".
  var salt = product.salt.toLowerCase().replaceAll(RegExp(r'\s*[+&]\s*'), ' and ');
  final found = <int, Reading>{};
  // The longer names go first, so that a page about two together wins over one about each.
  for (final name in pages.keys.toList()..sort((a, b) => b.length - a.length)) {
    final at = RegExp('(?<![a-z])$name(?![a-z])').firstMatch(salt)?.start;
    if (at == null) continue;
    salt = salt.replaceRange(at, at + name.length, '.' * name.length);
    found[at] = (
      about: name,
      there: _americanNames[name],
      url: 'https://medlineplus.gov/druginfo/meds/${pages[name]}.html',
    );
  }
  return [for (final at in found.keys.toList()..sort()) found[at]!];
}

const _americanNames = {
  'aciclovir': 'acyclovir',
  'aluminium hydroxide': 'aluminum hydroxide',
  'ferrous fumarate': 'iron supplements',
  'ferrous sulphate': 'iron supplements',
  'glibenclamide': 'glyburide',
  'isabgol': 'psyllium',
  'paracetamol': 'acetaminophen',
  'salbutamol': 'albuterol',
};

const _swallowed = {
  'aciclovir': 'a681045',
  'alendronate': 'a601011',
  'allopurinol': 'a682673',
  'aluminium hydroxide': 'a699048',
  'amlodipine': 'a692044',
  'amoxicillin': 'a685001',
  'amoxicillin and clavulanic acid': 'a685024',
  'ascorbic acid': 'a682583',
  'aspirin': 'a682878',
  'atenolol': 'a684031',
  'atorvastatin': 'a600045',
  'azithromycin': 'a697037',
  'bisacodyl': 'a601027',
  'bisoprolol': 'a693024',
  'budesonide': 'a608007',
  'calcium carbonate': 'a601032',
  'cefixime': 'a690007',
  'cetirizine': 'a623043',
  'chlorpheniramine': 'a682543',
  'cholecalciferol': 'a620058',
  'ciprofloxacin': 'a688016',
  'clopidogrel': 'a601040',
  'colchicine': 'a682711',
  'cyanocobalamin': 'a625017',
  'dextromethorphan': 'a682492',
  'diclofenac': 'a689002',
  'doxycycline': 'a682063',
  'enalapril': 'a686022',
  'escitalopram': 'a603005',
  'esomeprazole': 'a699054',
  'famotidine': 'a687011',
  'ferrous fumarate': 'a682778',
  'ferrous sulphate': 'a682778',
  'fexofenadine': 'a697035',
  'fluconazole': 'a690002',
  'folic acid': 'a682591',
  'furosemide': 'a682858',
  'gabapentin': 'a694007',
  'glibenclamide': 'a684058',
  'glimepiride': 'a696016',
  'guaifenesin': 'a682494',
  'hydrochlorothiazide': 'a682571',
  'hydroxychloroquine': 'a601240',
  'ibuprofen': 'a682159',
  'isabgol': 'a601104',
  'ketoconazole': 'a682816',
  'lactulose': 'a682338',
  'levocetirizine': 'a607056',
  'levofloxacin': 'a697040',
  'levothyroxine': 'a682461',
  'loperamide': 'a682280',
  'loratadine': 'a697038',
  'losartan': 'a695008',
  'metformin': 'a696005',
  'metoprolol': 'a682864',
  'montelukast': 'a600014',
  'naproxen': 'a681029',
  'nystatin': 'a682758',
  'omeprazole': 'a693050',
  'ondansetron': 'a601209',
  'pantoprazole': 'a601246',
  'paracetamol': 'a681004',
  'phenylephrine': 'a606008',
  'prednisolone': 'a615042',
  'pregabalin': 'a605045',
  'psyllium': 'a601104',
  'rabeprazole': 'a699060',
  'ramipril': 'a692027',
  'ranitidine': 'a601106',
  'rosuvastatin': 'a603033',
  'salbutamol': 'a607004',
  'sertraline': 'a697048',
  'simethicone': 'a682683',
  'sitagliptin': 'a606023',
  'spironolactone': 'a682627',
  'telmisartan': 'a601249',
  'theophylline': 'a681006',
  'tranexamic acid': 'a612021',
  'warfarin': 'a682277',
};

const _onTheSkin = {
  'chlorhexidine': 'a625016',
  'clotrimazole': 'a618059',
  'diclofenac': 'a611002',
  'ketoconazole': 'a605014',
  'mupirocin': 'a688004',
  'nystatin': 'a618065',
};

/// Most are for the eyes. The one for babies is swallowed.
const _drops = {'ciprofloxacin': 'a605005', 'paracetamol': 'a681004', 'prednisolone': 'a682794'};

const _nose = {'budesonide': 'a601030', 'oxymetazoline': 'a608026'};

const _breathedIn = {
  'budesonide': 'a699056',
  'formoterol': 'a602023',
  'salbutamol': 'a682145',
  'salmeterol': 'a695001',
};

const _injected = {'human insulin': 'a682611'};
