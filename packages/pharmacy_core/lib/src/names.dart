// Other words for what is on the shelves, so that the search understands people: brands, what a
// complaint is called in the languages of India, and the words that need help and not a product.
//
// They are for finding things only. What somebody is allergic to is never looked up here.

import 'enums.dart';
import 'text.dart';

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
      'temperature|high temperature|high fever|bukhar|bukhaar|tez bukhar|jwara|jvara|jwaram|'
      'kaichal|kaaichal|tej bukhar|taap|jwarakke|jwarada|juram|kaachal|jwaraniki|jwor|jorer|'
      'बुखार|ताप|ज्वर|तेज बुखार|तापावर|ಜ್ವರ|ಜ್ವರಕ್ಕೆ|ಜ್ವರದ|காய்ச்சல்|காய்ச்சலுக்கு|ஜுரம்|'
      'జ్వరం|జ్వరానికి|പനി|പനിക്ക്|പനിയുടെ|জ্বর|জ্বরের',
  'cough':
      'khansi|khaansi|khasi|kemmu|irumal|daggu|khokla|kemmige|irumalukku|kashi|chuma|'
      'खांसी|खोकला|कफ|खोकल्यावर|ಕೆಮ್ಮು|ಕೆಮ್ಮಿಗೆ|ಕೆಮ್ಮಿನ|இருமல்|இருமலுக்கு|'
      'దగ్గు|దగ్గుకు|ചുമ|ചുമയ്ക്ക്|কাশি|কাশির',
  'dry cough':
      'sukhi khansi|sookhi khansi|korda khokla|ona kemmu|varattu irumal|varanda chuma|'
      'shukno kashi|सूखी खांसी|कोरडा खोकला|ಒಣ ಕೆಮ್ಮು|வறட்டு இருமல்|'
      'పొడి దగ్గు|വരണ്ട ചുമ|শুকনো কাশি',
  'wet cough': 'balgam|sali irumal|बलगम|ಕಫ|சளி இருமல்|కఫం|കഫം|കഫക്കെട്ട്|কফ',
  'cold':
      'flu|zukam|zukaam|jukam|jukaam|sardi|negadi|nagadi|jalubu|nazla|sali|thanda|jukham|sheeta|'
      'jaladosham|ज़ुकाम|सर्दी|जुखाम|नजला|पडसे|सर्दीवर|ನೆಗಡಿ|ಶೀತ|ನೆಗಡಿಗೆ|ಶೀತಕ್ಕೆ|ಥಂಡಿ|'
      'சளி|சளிக்கு|ஜலதோஷம்|జలుబు|జలుబుకు|పడిశం|రొంప|ജലദോഷം|മൂക്കൊലിപ്പ്|'
      'সর্দি|ঠান্ডা লাগা|ঠান্ডা লেগেছে',
  'blocked nose':
      'naak band|nak band|बंद नाक|नाक बंद|ಕಟ್ಟಿದ ಮೂಗು|ಮೂಗು ಕಟ್ಟಿದೆ|'
      'மூக்கடைப்பு|ముక్కు దిబ్బడ|മൂക്കടപ്പ്|নাক বন্ধ',
  'sore throat':
      'throat pain|gala kharab|gantalu novu|thondai vali|gontu noppi|gale me kharash|kharash|'
      'gola betha|गला खराब|गले में दर्द|गले में खराश|खराश|घसा दुखणे|घसादुखी|'
      'ಗಂಟಲು ನೋವು|தொண்டை வலி|గొంతు నొప్పి|തൊണ്ടവേദന|തൊണ്ട വേദന|গলা ব্যথা|গলা ব্যাথা',
  'headache':
      'head ache|head pain|sar dard|sir dard|sardard|sirdard|tale novu|talenovu|thalaivali|'
      'thalai vali|tala noppi|talanoppi|doke dukhi|dokedukhi|sir me dard|sar me dard|doke dukhne|'
      'thale novu|thala vali|thala noppi|thalavedana|thala vedana|matha betha|matha batha|'
      'matha byatha|सिरदर्द|सिर दर्द|सरदर्द|डोकेदुखी|सर दर्द|सिर में दर्द|डोके दुखणे|डोके दुखी|'
      'ತಲೆನೋವು|ತಲೆ ನೋವು|ತಲೆನೋವಿಗೆ|தலைவலி|தலை வலி|தலைவலிக்கு|తలనొప్పి|తల నొప్పి|తలనొప్పికి|'
      'തലവേദന|തല വേദന|মাথাব্যথা|মাথা ব্যথা|মাথা ব্যাথা',
  'toothache':
      'tooth ache|tooth pain|teeth pain|dant dard|daant dard|hallu novu|pal vali|panti noppi|'
      'dant me dard|dant ka dard|datdukhi|dat dukhi|pallu vali|pallu vedana|palluvedana|dat betha|'
      'दांत दर्द|दांत में दर्द|दांतों का दर्द|दांतों में दर्द|दातदुखी|दात दुखणे|'
      'ಹಲ್ಲು ನೋವು|ಹಲ್ಲುನೋವು|பல் வலி|பல்வலி|பல்லு வலி|పంటి నొప్పి|పంటినొప్పి|పన్ను నొప్పి|'
      'దంతాల నొప్పి|പല്ലുവേദന|പല്ലു വേദന|പല്ല് വേദന|দাঁতে ব্যথা|দাঁত ব্যথা|দাঁতের ব্যথা',
  'body ache':
      'bodyache|body pain|badan dard|mai kai novu|badan me dard|angdukhi|ang dukhi|maikai novu|'
      'udal vali|udambu vali|ollu noppulu|ga betha|बदन दर्द|शरीर में दर्द|शरीर दर्द|बदन में दर्द|'
      'अंगदुखी|अंग दुखणे|ಮೈ ಕೈ ನೋವು|ಮೈಕೈ ನೋವು|ಮೈಕೈನೋವು|உடல் வலி|உடல்வலி|உடம்பு வலி|'
      'ఒళ్ళు నొప్పులు|ఒళ్లు నొప్పులు|ఒళ్లునొప్పులు|ఒంటి నొప్పులు|ശരീരവേദന|ശരീര വേദന|'
      'শরীর ব্যথা|শরীরে ব্যথা|গা ব্যথা',
  'body ache|headache':
      'dard|novu|noppi|vedana|betha|byatha|दर्द|ನೋವು|வலி|నొప్పి|నొప్పులు|'
      'വേദന|ব্যথা|ব্যাথা',
  'back pain':
      'backache|back ache|kamar dard|benu novu|bennu novu|mudhugu vali|nadumu noppi|'
      'कमर दर्द|पाठदुखी|कंबरदुखी|ಬೆನ್ನು ನೋವು|முதுகு வலி|నడుము నొప్పి|'
      'നടുവേദന|പുറംവേദന|কোমর ব্যথা|পিঠে ব্যথা',
  'joint pain': 'joint ache|जोड़ों का दर्द|सांधेदुखी|ಕೀಲು ನೋವು|மூட்டு வலி|కీళ్ల నొప్పులు|സന്ധിവേദന',
  'knee pain':
      'ghutne ka dard|mandi novu|घुटनों का दर्द|घुटनों में दर्द|घुटने का दर्द|गुडघेदुखी|'
      'ಮಂಡಿ ನೋವು|ಮೊಣಕಾಲು ನೋವು|முழங்கால் வலி|முட்டி வலி|మోకాళ్ల నొప్పులు|'
      'മുട്ടുവേദന|হাঁটু ব্যথা|হাঁটুর ব্যথা',
  'muscle pain': 'muscle ache',
  'stomach ache':
      'pet dard|pet me dard|potdukhi|pot dukhi|hotte novu|hottenovu|vayiru vali|vayitru vali|'
      'kadupu noppi|kadupunoppi|pet betha|pete betha|vayaruvedana|vayaru vedana|'
      'पेट दर्द|पेट में दर्द|पोटदुखी|पोटात दुखणे|ಹೊಟ್ಟೆ ನೋವು|ಹೊಟ್ಟೆನೋವು|'
      'வயிற்று வலி|வயிற்றுவலி|కడుపు నొప్పి|కడుపునొప్పి|വയറുവേദന|വയറു വേദന|'
      'পেট ব্যথা|পেটে ব্যথা',
  'diarrhoea':
      'diarhea|diarea|diarrea|diaria|loose motion|loose motions|loosemotion|dast|bhedi|patle dast|'
      'atisar|atisara|vayitru pokku|vayitrupokku|virechanalu|vayarilakkam|patla paikhana|'
      'दस्त|डायरिया|लूज मोशन|पतले दस्त|अतिसार|हगवण|ಭೇದಿ|ಅತಿಸಾರ|ಬೇಧಿ|'
      'வயிற்றுப்போக்கு|வயிற்றுப் போக்கு|வயிற்று போக்கு|విరేచనాలు|నీళ్ల విరేచనాలు|అతిసారం|మోషన్స్|'
      'വയറിളക്കം|അതിസാരം|ডায়রিয়া|পাতলা পায়খানা',
  'diarrhoea|constipation':
      'bhedi matre|bhedi mandu|bhedi tablet|pedhi mathirai|pedhi marundhu|'
      'ಭೇದಿ ಮಾತ್ರೆ|ಭೇದಿ ಔಷಧಿ|ಭೇದಿ ಔಷಧ|ಬೇಧಿ ಮಾತ್ರೆ|ಬೇಧಿ ಔಷಧಿ|ಬೇಧಿ ಔಷಧ|'
      'பேதி மாத்திரை|பேதி மருந்து|భేది మందు',
  'diarrhoea|indigestion': 'pet kharab|pet kharap|पेट खराब|পেট খারাপ',
  'vomiting':
      'ulti|vanti|vaanthi|vanthi|vaanti|vanthulu|bomi|उल्टी|उलटी|उल्टियां|उलट्या|'
      'ವಾಂತಿ|ವಾಂತಿಗೆ|வாந்தி|வாந்திக்கு|వాంతులు|వాంతి|വാന്തി|ഛർദ്ദി|ഛർദി|ഛർദ്ദിൽ|'
      'বমি|বমির',
  'nausea':
      'ji michlana|ji machalna|bomi bomi bhab|bomi bhab|जी मिचलाना|मतली|मळमळ|'
      'ವಾಕರಿಕೆ|குமட்டல்|వికారం|ഓക്കാനം|বমি বমি ভাব|বমি ভাব',
  'constipation':
      'kabz|kabj|malabaddhate|malachikkal|pet saaf|pet saaf karne|qabz|malasikkal|mala sikkal|'
      'malabaddhakam|malabandham|kosthokathinno|कब्ज|कब्जियत|पेट साफ|पेट साफ करने|बद्धकोष्ठता|'
      'मलावरोध|पोट साफ|ಮಲಬದ್ಧತೆ|ಮಲಬದ್ದತೆ|மலச்சிக்கல்|மலசிக்கல்|మలబద్ధకం|మలబద్దకం|'
      'മലബന്ധം|কোষ্ঠকাঠিন্য',
  'acidity':
      'acid reflux|gerd|pet me jalan|pet mein jalan|एसिडिटी|पेट में जलन|पेट की जलन|पित्त|'
      'आम्लपित्त|अॅसिडिटी|ಅಸಿಡಿಟಿ|அசிடிட்டி|புளித்த ஏப்பம்|అసిడిటీ|ఎసిడిటీ|'
      'അസിഡിറ്റി|অ্যাসিডিটি|এসিডিটি|অম্বল',
  'heartburn':
      'heart burn|edeyuri|ede uri|nenjerichal|nenjerichil|buk jala|'
      'सीने में जलन|सीने की जलन|छातीत जळजळ|ಎದೆಯುರಿ|ಎದೆ ಉರಿ|நெஞ்செரிச்சல்|நெஞ்சு எரிச்சல்|'
      'గుండెల్లో మంట|ఛాతీలో మంట|కడుపులో మంట|നെഞ്ചെരിച്ചിൽ|বুক জ্বালা',
  'gas':
      'gastric|pet me gas|pet ki gas|gas trouble|गैस|पेट में गैस|पेट की गैस|गॅस|गॅसेस|पोटात गॅस|'
      'ಗ್ಯಾಸ್|ಗ್ಯಾಸ್ಟ್ರಿಕ್|கேஸ்|வாயு தொல்லை|வாயுத் தொல்லை|గ్యాస్|గ్యాస్ ట్రబుల్|గ్యాస్ట్రిక్|'
      'ഗ്യാസ്|ഗ്യാസ് ട്രബിൾ|গ্যাস|গ্যাস্ট্রিক|গ্যাসের|গ্যাস্ট্রিকের',
  'indigestion': 'अपच|बदहजमी|अपचन|ಅಜೀರ್ಣ|அஜீரணம்|అజీర్తి|ദഹനക്കേട്|বদহজম',
  'mouth ulcers': 'मुंह के छाले|ಬಾಯಿ ಹುಣ್ಣು|வாய்ப்புண்|నోటి పూత|വായ്പ്പുണ്ണ്|মুখের ঘা|মুখে ঘা',
  'itchy':
      'itch|itching|khujli|turike|arippu|durada|kharish|khaj|chorichil|chulkani|'
      'खुजली|खारिश|खाज|ತುರಿಕೆ|ನವೆ|ತುರಿಕೆಗೆ|அரிப்பு|அரிப்புக்கு|நமைச்சல்|'
      'దురద|దురదలు|దురదకు|ചൊറിച്ചിൽ|ചൊറിച്ചിലിന്|চুলকানি|চুলকানির',
  'wound':
      'zakhm|ghav|gaaya|gaayam|murivu|kete geche|jakham|घाव|चोट|जखम|जखमेवर|'
      'ಗಾಯ|ಗಾಯಕ್ಕೆ|காயம்|புண்|வெட்டுக்காயம்|గాయం|గాయాలు|పుండు|മുറിവ്|മുറിവിന്|'
      'ক্ষত|ঘা|কেটে গেছে',
  'burns':
      'jal gaya|जल गया|जलने पर|भाजले|भाजणे|भाजल्यावर|ಸುಟ್ಟ ಗಾಯ|ಸುಟ್ಟಗಾಯ|'
      'தீக்காயம்|தீப்புண்|కాలిన గాయం|కాలిన గాయాలు|പൊള്ളൽ|തീപ്പൊള്ളൽ|'
      'পুড়ে গেছে|পুড়ে গেলে|পোড়া',
  'weakness':
      'kamzori|kamjori|thakan|thakva|sustu|sorvu|neerasam|balam|ksheenam|durbol|durbolota|'
      'कमजोरी|थकान|कमजोर|थकावट|अशक्तपणा|थकवा|ಸುಸ್ತು|ನಿಶ್ಯಕ್ತಿ|சோர்வு|உடல் சோர்வு|பலவீனம்|'
      'నీరసం|బలహీనత|ക്ഷീണം|തളർച്ച|দুর্বলতা|শরীর দুর্বল',
  'diabetes':
      'diabetic|madhumeh|sakkare kayile|sakkarai noi|madhumeham|prameham|'
      'मधुमेह|शुगर|ब्लड शुगर|डायबिटीज|डायबेटीस|ಮಧುಮೇಹ|ಶುಗರ್|ಸಕ್ಕರೆ ಕಾಯಿಲೆ|ಡಯಾಬಿಟಿಸ್|'
      'நீரிழிவு|சர்க்கரை நோய்|சர்க்கரை வியாதி|சுகர்|మధుమేహం|షుగర్|డయాబెటిస్|చక్కెర వ్యాధి|'
      'പ്രമേഹം|ഷുഗർ|ডায়াবেটিস|সুগার|ডায়াবেটিসের',
  'blood pressure':
      'बीपी|बी पी|ब्लड प्रेशर|हाई बीपी|रक्तचाप|रक्तदाब|उच्च रक्तदाब|'
      'ರಕ್ತದೊತ್ತಡ|ಬಿಪಿ|ಬಿ ಪಿ|ಅಧಿಕ ರಕ್ತದೊತ್ತಡ|ரத்த அழுத்தம்|இரத்த அழுத்தம்|பிபி|பி பி|'
      'రక్తపోటు|బీపీ|బి పి|രക്തസമ്മർദ്ദം|പ്രഷർ|ബിപി|ബി പി|রক্তচাপ|উচ্চ রক্তচাপ|প্রেসার|প্রেশার',
  'periods':
      'period|menstruation|mahwari|masik dharm|masik pali|mathavidai|nelasari|masik|'
      'माहवारी|मासिक धर्म|पीरियड|पीरियड्स|मासिक पाळी|पाळी|ಮುಟ್ಟು|ಋತುಸ್ರಾವ|ಪೀರಿಯಡ್ಸ್|'
      'மாதவிடாய்|மாதவிலக்கு|నెలసరి|పీరియడ్స్|బహిష్టు|ആർത്തവം|മാസമുറ|'
      'মাসিক|পিরিয়ড|ঋতুস্রাব',
  'period pain':
      'period cramps|menstrual pain|menstrual cramps|mahwari dard|period me dard|'
      'पीरियड का दर्द|पीरियड में दर्द|ಮುಟ್ಟಿನ ನೋವು|மாதவிடாய் வலி|నెలసరి నొప్పి|'
      'ആർത്തവ വേദന|মাসিকের ব্যথা|পিরিয়ডের ব্যথা',
  'pregnancy': 'pregnant|garbhavati|गर्भवती',
  'allergy': 'allergic|allergies|अलर्जी|एलर्जी|ಅಲರ್ಜಿ|அலர்ஜி|అలర్జీ',
  'anaemia': 'anemia|haemoglobin|hemoglobin',
  'dandruff': 'rusi|roosi|रूसी',
  'insect bites': 'mosquito bite|mosquito bites|insect bite|bug bite|bug bites',
  'moisturising': 'moisturizer|moisturiser|moisturizing',
  'monitor|glucometer|nebuliser|oximeter': 'machine',
  'bandage': 'patti|पट्टी',
  'syrup': 'सिरप|ಸಿರಪ್|சிரப்|సిరప్|സിറപ്പ്|সিরাপ',
  'sachet': 'powder',
  'paracetamol':
      'pcm|acetaminophen|पैरासिटामोल|पेरासिटामोल|ಪ್ಯಾರಸಿಟಮಾಲ್|பாராசிட்டமால்|பாரசிட்டமால்|'
      'పారాసెటమాల్|പാരസെറ്റമോൾ|প্যারাসিটামল',
  'salbutamol': 'albuterol',
};

/// What else the shelves call something, by what people say: [["fever"]] for "bukhar".
final sayings = {
  for (final MapEntry(key: meant, value: said) in _sayings.entries)
    for (final words in said.split('|'))
      comparable(words): [for (final one in meant.split('|')) one.split(' ')],
};

/// Complaints with a name of their own. Somebody can have two of them, and nothing for both. A
/// syrup is no complaint: for "itching syrup" cough syrup is no answer.
final complaints = {
  for (final said in _sayings.keys)
    if (!said.contains('|') && !const {'bandage', 'syrup', 'sachet'}.contains(said)) said,
};

/// Words that are only ever what they say, and neither the beginning of another word nor a slip in
/// one.
const asTyped = {
  // Everyday words of one language that look like a complaint in another. "Madhu" is honey and no
  // "madhumeh", "vanthu" is "came" and no "vanthi", and "Mala D" is for not getting pregnant and
  // has nothing to do with "malabaddhate".
  'mala', 'madhu', 'modhu', 'kallu', 'panty', 'malam', 'mahine', 'jalan', 'manta', 'vanthu', //
  'vantha', 'vandhu', 'sweet', 'sheet', 'mukham', 'sukham', 'mansik', 'মানসিক', 'vayasu',
  'chuna', 'kabhi', 'கஷாயம்', 'hone', 'sali',
  // The chest, the heart and blood. Whoever has only typed that far may need help at once, and
  // not something for heartburn or against high pressure.
  'heart', 'nenju', 'सीने', 'छाती', 'छातीत', 'நெஞ்சு', 'గుండె', 'గుండెల్లో', 'ఛాతీ', 'ఛాతి', //
  'ఛాతీలో', 'നെഞ്ച്', 'നെഞ്ചു', 'रक्त', 'রক্ত', 'ರಕ್ತ', 'ரத்த', 'இரத்த', 'రక్త', 'രക്ത',
};

/// The most words in one of these names.
const longestName = 3;

/// Words for somebody young, by the oldest they can be.
final youngAt = {
  for (final (age, said) in const [
    (11, 'child|children|childs|childrens|kid|kids|son|daughter|boy|girl|bachcha|baccha|bachche'),
    (11, 'bacche|bacha|bachi|makkalige|makkalu|makkala|kuzhanthaigal|kuzhandhaigal|pillalaki'),
    (11, 'pillalu|kutti|बच्चा|बच्चे|बच्चों|बच्ची|मुलांना|मुलांसाठी|मुलाला|मुलीला'),
    (11, 'ಮಕ್ಕಳು|ಮಕ್ಕಳ|ಮಕ್ಕಳಿಗೆ|குழந்தைகளுக்கு|குழந்தைகள்|పిల్లలకు|పిల్లలు'),
    (11, 'കുട്ടികൾക്ക്|കുട്ടിക്ക്|കുട്ടി|বাচ্চা|বাচ্চাদের|বাচ্চার|শিশুদের'),
    (1, 'baby|babies|babys|infant|infants|newborn|shishu|navjat|magu|kulanthai|kuzhanthai|kunju'),
    (1, 'kunjinu|शिशु|नवजात|बेबी|बाळ|बाळाला|बाळासाठी|ಮಗು|ಮಗುವಿಗೆ|ಶಿಶು|ಕೂಸು'),
    (1, 'குழந்தை|குழந்தைக்கு|கைக்குழந்தை|శిశువు|పసిపాప|పాపకు|బాబుకు|കുഞ്ഞ്|കുഞ്ഞിന്'),
    (1, 'শিশু|শিশুর|নবজাতক'),
  ])
    for (final word in said.split('|')) comparable(word): age,
};

/// Words that say nothing about what somebody is looking for.
///
/// Those for "not", "less", "stopped", "without" and "to cause" must never be here: whoever asks
/// for "dast karne ki dawa" wants the opposite of what helps with "dast".
final fillers = {
  for (final word
      in 'for|my|an|the|to|of|in|on|with|and|or|from|by|i|me|we|is|it|have|has|need|want|'
              'give|get|buy|please|some|any|good|best|fast|strong|old|aged|age|year|years|price|'
              'online|near|medicine|medicines|medication|drug|drugs|remedy|treatment|pill|pills|'
              'pack|packet|problem|problems|ki|ka|ke|ko|se|mein|liye|dawa|dawai|dava|davai|goli|'
              'aur|khane|khaane|peene|lagane|mujhe|hai|wali|wala|chahiye|acchi|achi|chote|chota|'
              'choti|patta|mattu|nanage|beku|matre|maatre|chikka|enakku|marundhu|marunthu|'
              'mathirai|maathirai|venum|vendum|nalla|chinna|ku|naaku|naku|mandu|mandhu|kosam|'
              'kavali|manchi|enikku|marunnu|gulika|oshudh|osudh|bhalo|की|का|के|को|से|में|लिए|दवा|'
              'दवाई|गोली|औषध|गोळी|और|खाने|पीने|लगाने|मुझे|है|वाली|वाला|चाहिए|अच्छी|छोटे|छोटा|छोटी|'
              'पत्ता|दवाइयां|गोलियां|टैबलेट|आणि|मला|आहे|साठी|पाहिजे|लहान|गोळ्या|औषधे|'
              'ಔಷಧಿ|ಮಾತ್ರೆ|ಮತ್ತು|ನನಗೆ|ಬೇಕು|ಔಷಧ|ಮಾತ್ರೆಗಳು|ಮದ್ದು|ಚಿಕ್ಕ|ಪುಟ್ಟ|ಸಣ್ಣ|ಒಳ್ಳೆಯ|'
              'மருந்து|மாத்திரை|மற்றும்|எனக்கு|வேண்டும்|மருந்துகள்|மாத்திரைகள்|நல்ல|சின்ன|'
              'మందు|మాత్ర|మాత్రలు|మరియు|నాకు|కావాలి|కోసం|మందులు|టాబ్లెట్|మంచి|చిన్న|'
              'മരുന്ന്|എനിക്ക്|വേണം|വേണ്ടി|ഗുളിക|മരുന്നുകൾ|നല്ല|ചെറിയ|ওষুধ|এবং|আর|আমার|জন্য|চাই|'
              'ঔষধ|ওষুধের|ট্যাবলেট|ছোট|ভালো'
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

/// What a pharmacy is too slow for. Nobody who types this should look at a list of products.
Help? helpFor(String query) {
  final plain = _plain(query);
  return _says(plain, _despair)
      ? _somebodyToTalkTo
      : _says(plain, _urgent)
      ? _emergency
      : null;
}

String _plain(String query) =>
    comparable(query.length > 200 ? query.substring(0, 200) : query).replaceAll(RegExp("['’]"), '');

/// What somebody says who may want to harm themselves. Here and in [urgent] "~" is any ending.
const despair = [
  'suicide|suicidal|kill myself|end my life|want to die|self harm|hurt myself|aatmahatya|'
      'atmahatya|marna chahta|marna chahti|jeena nahi chahta|jeena nahi chahti|'
      'आत्महत्या|मरना चाहता|मरना चाहती|मरना है|जीना नहीं चाहता|जीना नहीं चाहती|फांसी|मरायचं आहे|'
      'मरायचे आहे|ಆತ್ಮಹತ್ಯೆ~|ಸಾಯಬೇಕು|தற்கொலை~|சாக வேண்டும்|சாகணும்|'
      'ఆత్మహత్య~|చనిపోవాలని|చావాలని|చచ్చిపోవాలని|ആത്മഹത്യ~|മരിക്കണം|'
      'আত্মহত্যা~|মরতে চাই',
];

/// What somebody says who needs an ambulance, for themselves or for somebody else.
const urgent = [
  // Chest pain.
  'chest pain|chest pains|chest paining|chest is paining|pain in chest|pain in my chest|'
      'pain in the chest|heart pain|seene me dard|seene mein dard|sine me dard|chhati me dard|'
      'dil me dard|chhatit dukhat|chatit dukhat|ede novu|yede novu|nenju vali~|gunde noppi|'
      'nenju vedana|buke betha|buke batha|सीने में दर्द|सीने मे दर्द|छाती में दर्द|दिल में दर्द|'
      'छातीत दुखणे|छातीत दुखत|छातीत दुखू|ಎದೆ ನೋವ~|ಎದೆಯಲ್ಲಿ ನೋವ~|நெஞ்சு வலி~|நெஞ்சில் வலி~|'
      'மார்பு வலி~|ఛాతీ నొప్పి~|ఛాతి నొప్పి~|ఛాతీలో నొప్పి~|ఛాతిలో నొప్పి~|గుండె నొప్పి~|'
      'గుండెలో నొప్పి~|നെഞ്ചു വേദന~|നെഞ്ച് വേദന~|നെഞ്ചിൽ വേദന~|বুকে ব্যথা~|বুক ব্যথা~|বুকে ব্যাথা~',
  // A heart attack.
  'heart attack|dil ka daura|dil ka dora|hrudayaghata|maaradaippu|maradaippu|gunde potu|'
      'hridayaghatham|दिल का दौरा|हार्ट अटैक|हार्ट अटेक|हार्ट अटॅक|हृदयविकाराचा झटका|'
      'ಹೃದಯಾಘಾತ~|ಹಾರ್ಟ್ ಅಟ್ಯಾಕ್|மாரடைப்பு~|ஹார்ட் அட்டாக்|గుండె పోటు~|హార్ట్ ఎటాక్|హార్ట్ అటాక్|'
      'ഹൃദയാഘാത~|ഹാർട്ട് അറ്റാക്ക്|ഹാർട്ട് അറ്റാക്|হার্ট অ্যাটাক~|হার্ট এটাক~',
  // No air.
  'cannot breathe|cant breathe|can not breathe|not breathing|difficulty breathing|'
      'trouble breathing|choking|saans lene|sans lene|saans nahi|sans nahi|shwas gheta yet nahi|'
      'usiratada tondare|moochu vida|shash kosto|सांस लेने में|सांस नहीं|श्वास घेण्यास|'
      'श्वास घ्यायला|श्वास घेता येत नाही|ಉಸಿರಾಟದ ತೊಂದರೆ~|ಉಸಿರಾಟದ ಸಮಸ್ಯೆ~|ಉಸಿರಾಡಲು|'
      'மூச்சுத் திணறல்~|மூச்சு திணறல்~|மூச்சு விட~|ఊపిరాడక~|ఊపిరి ఆడక~|ఊపిరి ఆడటం లేదు|'
      'శ్వాస తీసుకోవడం~|ശ്വാസം മുട്ട~|ശ്വാസം കിട്ടുന്നില്ല|ശ്വാസതടസ്സം|'
      'শ্বাস কষ্ট~|শ্বাস নিতে|দম বন্ধ',
  // Poison.
  'poison|poisoned|poisoning|overdose|overdosed|zeher|zehar|jahar|zahar|vishbadha|visha|visham|'
      'bish kheye|ज़हर|विष|विषबाधा|ವಿಷ|விஷம்|நஞ்சு|విషం|పురుగుల మందు తాగి~|'
      'വിഷം|বিষ|বিষক্রিয়া',
  // A snake.
  'snake bite|saanp ne kata|sap chavla|saap chavla|haavu kachchide|paambu kadi~|paamu kaatu|'
      'pamu katu|sape kamreche|सांप ने काटा|सांप ने काट|सांप के काटने|साप चाव~|सर्पदंश~|'
      'ಹಾವು ಕಚ್ಚ~|ಹಾವು ಕಡಿ~|பாம்பு கடி~|பாம்புக்கடி~|పాము కాటు~|పాము కరిచ~|'
      'പാമ്പ് കടി~|പാമ്പു കടി~|সাপে কামড়~|সাপের কামড়~|সাপে কাট~',
  // Unconscious.
  'unconscious|fainted|behosh|behoshi|beshuddh|oggan|बेहोश|बेहोशी|बेशुद्ध|शुद्ध हरपली|'
      'ಪ್ರಜ್ಞೆ ತಪ್ಪ~|ಪ್ರಜ್ಞೆ ಇಲ್ಲ~|ಪ್ರಜ್ಞಾಹೀನ~|மயங்கி விழுந்~|சுயநினைவு இல்லை|நினைவு இல்லை|'
      'స్పృహ తప్ప~|స్పృహ కోల్పో~|స్పృహ లేదు|ബോധമില്ല~|ബോധം പോയി~|ബോധക്ഷയം|'
      'অজ্ঞান|জ্ঞান নেই|জ্ঞান হারিয়ে~',
  // And the rest.
  'stroke|seizure|seizures|convulsion|convulsions|heavy bleeding|bleeding heavily|vomiting blood|'
      'blood vomit|electric shock|drowning|drowned',
];

/// A few words that belong together: their `letters` in one piece, and where each word `ends` in
/// there. The last one can have any ending if the phrase is `open`.
typedef _Phrase = ({String letters, Set<int> ends, bool open});

final _despair = _phrasesIn(despair), _urgent = _phrasesIn(urgent);

List<_Phrase> _phrasesIn(List<String> some) => [
  for (final phrase in comparable(some.join('|')).split('|'))
    () {
      final words = phrase.replaceAll('~', '').split(' ');
      return (letters: words.join(), ends: _endsOf(words), open: phrase.endsWith('~'));
    }(),
];

/// After how many letters each of [words] ends when they are written in one piece.
Set<int> _endsOf(Iterable<String> words) {
  var length = 0;
  return {for (final word in words) length += word.length};
}

final _wordOrNumber = RegExp(r'[\p{L}\p{M}]+|\p{N}+', unicode: true);

/// Whether [text] has any of [phrases] as whole words, whatever language they are in and however
/// they are spaced: "snakebite" as well as "snake bite".
///
/// One pattern with all of them would do as well. But it takes so long to build that the screen
/// would stand still after the first letter that somebody types.
bool _says(String text, List<_Phrase> phrases) {
  final words = [for (final m in _wordOrNumber.allMatches(text)) m[0]!];
  for (var i = 0; i < words.length; i++) {
    final from = words.skip(i), letters = from.join(), ends = _endsOf(from);
    bool isHere(_Phrase p) {
      final length = p.letters.length;
      return letters.startsWith(p.letters) &&
          (p.open || ends.contains(length)) &&
          ends.every((end) => end > length || p.ends.contains(end));
    }

    if (phrases.any(isHere)) return true;
  }
  return false;
}
