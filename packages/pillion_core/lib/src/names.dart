import 'enums.dart';
import 'text.dart';

/// Other words for what is on the shelves, so that the search understands people.
///
/// They are for finding things only. What somebody is allergic to is never looked up here.

/// A name that is printed on a strip, a tube or a packet.
final class Brand {
  const Brand(this.name, {this.has = '', this.forms = const {}, this.like = const []});

  final String name;

  /// The active ingredients, all of them, as a pack lists them. A salt is only named where it
  /// makes another medicine. Empty for goods.
  final String has;

  /// Set when the brand only comes this way. A tablet does not do the work of a gel.
  final Set<DosageForm> forms;

  /// For what is not told apart by its ingredients, the words the shelf label has.
  final List<String> like;
}

const _skin = {DosageForm.cream, DosageForm.spray, DosageForm.care};
const _nose = {DosageForm.spray, DosageForm.drops};
const _eyes = {DosageForm.drops};
const _lungs = {DosageForm.inhaler};
const _mouth = {
  DosageForm.tablet,
  DosageForm.capsule,
  DosageForm.syrup,
  DosageForm.drops,
  DosageForm.sachet,
};

/// Well-known names in India, by what is in them. Looked up one by one in December 2026.
///
/// Only the plain product counts: "Crocin" is paracetamol, whatever else there is under that
/// name. A brand is left out when the same name stands for different things, like Otrivin, and
/// where another one or another strength can do harm: insulins, and vitamin D in high doses. So
/// are test strips, which fit one meter only.
const _medicines = <(String, Set<DosageForm>, String)>[
  (
    'paracetamol',
    _mouth,
    'Crocin|Crocin Advance|Dolo|Calpol|Metacin|Pacimol|Pyrigesic|Panadol|Tylenol',
  ),
  ('ibuprofen', _mouth, 'Brufen|Ibugesic|Advil|Nurofen'),
  ('ibuprofen + paracetamol', _mouth, 'Combiflam|Flexon'),
  ('aceclofenac', _mouth, 'Zerodol|Hifenac'),
  ('diclofenac', _mouth, 'Voveran|Voveran GE'),
  ('diclofenac + methyl salicylate + menthol + linseed oil', _skin, 'Volini'),
  ('mefenamic acid', _mouth, 'Meftal'),
  ('naproxen', _mouth, 'Naprosyn'),
  ('tramadol + paracetamol', _mouth, 'Ultracet'),
  ('aspirin', _mouth, 'Ecosprin'),
  ('paracetamol + phenylephrine + chlorpheniramine', _mouth, 'Sinarest|Sinarest New'),
  ('cetirizine', _mouth, 'Cetzine|Okacet|Alerid|Zyrtec'),
  ('levocetirizine', _mouth, 'Levocet|Xyzal'),
  ('fexofenadine', _mouth, 'Allegra'),
  ('loratadine', _mouth, 'Lorfast|Claritin'),
  ('montelukast + levocetirizine', _mouth, 'Montair LC|Montek LC'),
  ('montelukast', _mouth, 'Montair|Singulair'),
  ('oxymetazoline', _nose, 'Nasivion'),
  ('amylmetacresol + dichlorobenzyl alcohol', _mouth, 'Strepsils'),
  ('ambroxol', _mouth, 'Mucolite|Ambrodil'),
  ('pantoprazole', _mouth, 'Pantocid'),
  ('omeprazole', _mouth, 'Omez'),
  ('rabeprazole', _mouth, 'Razo'),
  ('esomeprazole', _mouth, 'Nexium|Neksium|Nexpro'),
  ('ranitidine', _mouth, 'Rantac|Zinetac|Aciloc'),
  ('famotidine', _mouth, 'Famocid'),
  ('ondansetron', _mouth, 'Emeset|Ondem|Vomikind'),
  ('domperidone', _mouth, 'Domstal|Motilium'),
  ('loperamide', _mouth, 'Imodium|Eldoper'),
  ('bisacodyl', _mouth, 'Dulcolax|Dulcoflex'),
  ('lactulose', _mouth, 'Duphalac'),
  ('saccharomyces boulardii', _mouth, 'Econorm'),
  ('bacillus clausii', _mouth, 'Enterogermina'),
  ('metformin', _mouth, 'Glycomet|Glyciphage|Glucophage'),
  ('glimepiride', _mouth, 'Amaryl'),
  ('sitagliptin', _mouth, 'Januvia'),
  ('vildagliptin', _mouth, 'Galvus'),
  ('dapagliflozin', _mouth, 'Forxiga'),
  ('empagliflozin', _mouth, 'Jardiance'),
  ('linagliptin', _mouth, 'Trajenta'),
  ('levothyroxine', _mouth, 'Thyronorm|Eltroxin|Thyrox'),
  ('amlodipine', _mouth, 'Amlong|Amlokind|Stamlo|Amlopres'),
  ('s-amlodipine', _mouth, 'S-Amlong'),
  ('telmisartan', _mouth, 'Telma|Telmikind'),
  ('losartan', _mouth, 'Losar|Repace'),
  ('ramipril', _mouth, 'Cardace'),
  ('enalapril', _mouth, 'Envas'),
  ('atenolol', _mouth, 'Aten|Tenormin'),
  ('metoprolol tartrate', _mouth, 'Metolar|Betaloc'),
  ('metoprolol succinate', _mouth, 'Met XL|Metolar XR'),
  ('bisoprolol', _mouth, 'Concor'),
  ('furosemide', _mouth, 'Lasix'),
  ('torsemide', _mouth, 'Dytor'),
  ('spironolactone', _mouth, 'Aldactone'),
  ('atorvastatin', _mouth, 'Atorva|Lipitor|Storvas'),
  ('rosuvastatin', _mouth, 'Crestor|Rosuvas|Rozavel'),
  ('clopidogrel', _mouth, 'Clopilet|Plavix|Deplatt'),
  ('isosorbide dinitrate', _mouth, 'Sorbitrate'),
  ('salbutamol', {}, 'Asthalin|Ventolin|Ventorlin'),
  ('levosalbutamol', {}, 'Levolin'),
  ('budesonide', _lungs, 'Budecort|Pulmicort'),
  ('formoterol + budesonide', _lungs, 'Foracort'),
  ('salmeterol + fluticasone', _lungs, 'Seroflo'),
  ('amoxicillin', _mouth, 'Mox|Novamox'),
  ('amoxicillin + clavulanic acid', _mouth, 'Augmentin|Clavam|Moxikind CV|Moxclav'),
  ('azithromycin', _mouth, 'Azithral|Azee|Zithromax'),
  ('cefixime', _mouth, 'Taxim O|Zifi'),
  ('cefotaxime', {DosageForm.injection}, 'Taxim'),
  ('ciprofloxacin', _mouth, 'Ciplox|Cifran'),
  ('ofloxacin', _mouth, 'Zenflox|Zanocin'),
  ('metronidazole', _mouth, 'Flagyl|Metrogyl'),
  ('clotrimazole', _skin, 'Candid|Canesten'),
  ('ketoconazole', _skin, 'Nizoral|Nizral|Ketomac'),
  ('povidone iodine', _skin, 'Betadine|Wokadine'),
  ('mupirocin', _skin, 'T-Bact'),
  ('framycetin', _skin, 'Soframycin'),
  ('carboxymethylcellulose', _eyes, 'Refresh Tears'),
  ('vitamin C', _mouth, 'Limcee|Celin'),
  ('calcium carbonate + vitamin D3', _mouth, 'Shelcal'),
  ('iron + folic acid', _mouth, 'Livogen|Livogen Captabs'),
  ('folic acid', _mouth, 'Folvite'),
  ('chlorhexidine + cetrimide', _skin, 'Savlon'),
  ('albendazole', _mouth, 'Zentel'),
];

/// The same by the words on the shelf label: for what is not a medicine, and for simple ones that
/// each maker mixes a little differently.
const _goods = {
  'antacid': 'Digene|Gelusil',
  'rehydration salts': 'Electral',
  'b complex': 'Becosules',
  'diaper pants': 'Pampers|Huggies|MamyPoko',
  'sanitary pads': 'Whisper|Stayfree|Sofy',
  'adhesive bandages': 'Band-Aid|Hansaplast',
  'antiseptic liquid': 'Dettol',
  'vapour rub': 'Vicks|VapoRub',
  'multivitamin': 'Supradyn|Zincovit',
};

/// Every brand by its name in small letters and without gaps: "bandaid".
final knownBrands = {
  for (final (has, forms, names) in _medicines)
    for (final name in names.split('|')) _joined(name): Brand(name, has: has, forms: forms),
  for (final MapEntry(key: label, value: names) in _goods.entries)
    for (final name in names.split('|')) _joined(name): Brand(name, like: label.split(' ')),
};

String _joined(String name) => comparable(name).replaceAll(RegExp('[ -]'), '');

/// What people call a complaint, by the words on the shelves. What is spoken into the phone
/// arrives in the letters of the language.
///
/// Somebody who speaks the language should read it before words are added.
const _sayings = {
  'fever':
      'temperature|high temperature|high fever|bukhar|bukhaar|tez bukhar|jwara|jvara|jwaram|kaichal|'
      'kaaichal|बुखार|ताप|ज्वर|ಜ್ವರ|காய்ச்சல்|జ్వరం|പനി|জ্বর',
  'cough':
      'khansi|khaansi|khasi|kemmu|irumal|daggu|khokla|'
      'खांसी|खाँसी|खोकला|ಕೆಮ್ಮು|இருமல்|దగ్గు|ചുമ|কাশি',
  'cold':
      'flu|zukam|zukaam|jukam|jukaam|sardi|negadi|nagadi|jalubu|'
      'ज़ुकाम|जुकाम|सर्दी|ನೆಗಡಿ|ಶೀತ|சளி|జలుబు|ജലദോഷം|সর্দি',
  'headache':
      'head ache|head pain|sar dard|sir dard|sardard|sirdard|tale novu|talenovu|thalaivali|'
      'thalai vali|tala noppi|talanoppi|doke dukhi|dokedukhi|'
      'सिरदर्द|सिर दर्द|सरदर्द|डोकेदुखी|ತಲೆನೋವು|ತಲೆ ನೋವು|தலைவலி|தலை வலி|తలనొప్పి|തലവേദന|'
      'মাথাব্যথা|মাথা ব্যথা',
  'toothache':
      'tooth ache|tooth pain|teeth pain|dant dard|daant dard|hallu novu|pal vali|panti noppi|'
      'दांत दर्द|दांत में दर्द|दाँत दर्द|दाँत में दर्द|ಹಲ್ಲು ನೋವು|ಹಲ್ಲುನೋವು|பல் வலி|பல்வலி|'
      'పంటి నొప్పి|പല്ലുവേദന|দাঁতে ব্যথা',
  'body ache':
      'bodyache|body pain|badan dard|mai kai novu|बदन दर्द|ಮೈ ಕೈ ನೋವು|உடல் வலி|ఒళ్ళు నొప్పులు',
  'back pain':
      'backache|back ache|kamar dard|benu novu|bennu novu|mudhugu vali|nadumu noppi|'
      'कमर दर्द|ಬೆನ್ನು ನೋವು|முதுகு வலி|నడుము నొప్పి',
  'joint pain': 'joint ache|जोड़ों का दर्द|ಕೀಲು ನೋವು|மூட்டு வலி|కీళ్ల నొప్పులు',
  'muscle pain': 'muscle ache',
  'period pain': 'period cramps|menstrual pain|menstrual cramps|mahwari dard',
  'sore throat':
      'throat pain|gala kharab|gantalu novu|thondai vali|gontu noppi|'
      'गला खराब|गले में दर्द|ಗಂಟಲು ನೋವು|தொண்டை வலி|గొంతు నొప్పి',
  'diarrhoea':
      'diarhea|diarea|diarrea|diaria|loose motion|loose motions|loosemotion|dast|julab|bhedi|'
      'दस्त|जुलाब|ಭೇದಿ|வயிற்றுப்போக்கு|విరేచనాలు|വയറിളക്കം|ডায়রিয়া',
  'vomiting': 'ulti|vanti|vaanthi|vanthi|vaanti|उल्टी|उलटी|ವಾಂತಿ|வாந்தி|వాంతులు|വാന്തി|ഛർദ്ദി|বমি',
  'constipation':
      'kabz|kabj|malabaddhate|malachikkal|कब्ज|कब्ज़|ಮಲಬದ್ಧತೆ|மலச்சிக்கல்|మలబద్ధకం|മലബന്ധം',
  'acidity': 'acid reflux|gerd|एसिडिटी|ಆಸಿಡಿಟಿ|அசிடிட்டி|అసిడిటీ',
  'heartburn': 'heart burn',
  'gas': 'gastric|गैस|ಗ್ಯಾಸ್|கேஸ்|గ్యాస్',
  'itchy': 'itch|itching|khujli|turike|arippu|durada|खुजली|ತುರಿಕೆ|அரிப்பு|దురద|ചൊറിച്ചിൽ',
  'weakness': 'kamzori|kamjori|कमजोरी|कमज़ोरी',
  'diabetes': 'diabetic|madhumeh|मधुमेह|ಮಧುಮೇಹ|நீரிழிவு|మధుమేహం',
  'pregnancy': 'pregnant|garbhavati|गर्भवती',
  'periods': 'period|menstruation|mahwari|माहवारी',
  'allergy': 'allergic|allergies|अलर्जी|एलर्जी|ಅಲರ್ಜಿ|அலர்ஜி|అలర్జీ',
  'anaemia': 'anemia|haemoglobin|hemoglobin',
  'dandruff': 'rusi|roosi|रूसी',
  'insect bites': 'mosquito bite|mosquito bites|insect bite|bug bite|bug bites',
  'moisturising': 'moisturizer|moisturiser|moisturizing',
  'monitor|glucometer|nebuliser|oximeter': 'machine',
  'sachet': 'powder',
  'paracetamol': 'pcm|acetaminophen',
  'salbutamol': 'albuterol',
};

/// What else the shelves call something, by what people say: [["fever"]] for "bukhar".
final sayings = {
  for (final MapEntry(key: meant, value: said) in _sayings.entries)
    for (final words in said.split('|'))
      comparable(words): [for (final one in meant.split('|')) one.split(' ')],
};

/// Complaints with a name of their own. Somebody can have two of them, and nothing for both.
final complaints = {
  for (final said in _sayings.keys)
    if (!said.contains('|')) said,
};

/// The most words in one of these names.
const longestName = 3;

/// Words for somebody young, by the oldest they can be.
final youngAt = {
  for (final (age, said) in const [
    (11, 'child|children|childs|childrens|kid|kids|son|daughter|boy|girl|bachcha|baccha|bachche'),
    (11, 'बच्चा|बच्चे|बच्चों|ಮಕ್ಕಳು|ಮಕ್ಕಳ'),
    (1, 'baby|babies|babys|infant|infants|newborn|शिशु|ಮಗು|குழந்தை'),
  ])
    for (final word in said.split('|')) comparable(word): age,
};

/// Words that say nothing about what somebody is looking for.
final fillers = {
  for (final word
      in 'for|my|an|the|to|of|in|on|with|and|or|from|by|i|me|we|is|it|have|has|need|want|give|get|'
              'buy|please|some|any|good|best|fast|strong|old|aged|age|year|years|price|online|near|'
              'medicine|medicines|medication|drug|drugs|remedy|treatment|pill|pills|pack|packet|'
              'problem|problems|ki|ka|ke|ko|se|me|mein|liye|dawa|dawai|dava|davai|goli|'
              'की|का|के|को|से|में|लिए|दवा|दवाई|गोली|औषध|गोळी|ಔಷಧಿ|ಮಾತ್ರೆ|மருந்து|மாத்திரை|'
              'మందు|మాత్ర|మాత్రలు|മരുന്ന്|ওষুধ'
          .split('|'))
    comparable(word),
};

/// Words that people add out of habit. They move up what has them, and leave nothing out. "Syrup"
/// and "drops" are different: a tablet is no answer to those.
const softWords = {
  'tablet', 'tablets', 'tab', 'tabs', 'capsule', 'capsules', 'cap', 'caps', //
  'strip', 'strips', 'relief', 'high',
};

/// Where to get help at once, and what to say about it.
typedef Help = ({String words, String number});

const Help _emergency = (words: 'If this is happening now, call 112.', number: '112');
const Help _somebodyToTalkTo = (
  words: 'You do not have to go through this alone. Tele-MANAS listens, day and night, for free.',
  number: '14416',
);

/// What a pharmacy is too slow for. Nobody who types this should look at a list of products first.
Help? helpFor(String query) => isDespair(query)
    ? _somebodyToTalkTo
    : _urgent.hasMatch(_plain(query))
    ? _emergency
    : null;

/// Whether somebody may want to harm themselves. A list of medicines is no answer to that.
bool isDespair(String query) => _despair.hasMatch(_plain(query));

String _plain(String query) =>
    comparable(query.length > 200 ? query.substring(0, 200) : query).replaceAll(RegExp("['’]"), '');

final _despair = _anyOf(
  'suicide|suicidal|kill myself|end my life|want to die|self harm|hurt myself|'
  'आत्महत्या|aatmahatya|atmahatya|ಆತ್ಮಹತ್ಯೆ|தற்கொலை|ఆత్మహత్య|ആത്മഹത്യ|আত্মহত্যা',
);

final _urgent = _anyOf(
  'chest pain|heart pain|heart attack|stroke|cannot breathe|cant breathe|can not breathe|not breathing|'
  'difficulty breathing|trouble breathing|choking|unconscious|fainted|seizures?|convulsions?|'
  'poison|poisoned|poisoning|overdose|overdosed|snake ?bite|heavy bleeding|bleeding heavily|'
  'vomiting blood|blood vomit|electric shock|drowning|drowned|'
  'seene me dard|seene mein dard|chhati me dard|dil ka daura|ede novu|nenju vali|gunde noppi|'
  'सीने में दर्द|छाती में दर्द|छातीत दुखणे|दिल का दौरा|ज़हर|जहर|ಎದೆ ?ನೋವು|ಹೃದಯಾಘಾತ|நெஞ்சு ?வலி|மாரடைப்பு|'
  'ఛాతీ నొప్పి|గుండెపోటు|നെഞ്ചുവേദന|ഹൃദയാഘാതം|বুকে ব্যথা',
);

/// Finds any of [words] as whole words, whatever language they are in.
RegExp _anyOf(String words) =>
    RegExp('(?<![\\p{L}\\p{M}])(?:${comparable(words)})(?![\\p{L}\\p{M}])', unicode: true);
