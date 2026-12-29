import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:pharmacy_core/src/manners.dart';
import 'package:pharmacy_core/src/names.dart';
import 'package:pharmacy_core/src/seed/catalogue.dart';
import 'package:pharmacy_core/src/seed/demo_people.dart';
import 'package:test/test.dart';

import 'support.dart';

/// What is in no way rude in a pharmacy, however close it comes.
const _harmless = {
  'the body':
      'anus, arse, bottom, bowels, breast, bust, buttock, coccyx, crotch, faeces, genitals, groin, '
      'nipple, penis, perineum, pubic hair, rectum, scrotum, semen, stool, testicle, urine, vagina, '
      'vulva, wind',
  'what people have':
      'Asperger, bed wetting, Bitot spots, cockroach allergy, cold sore, constipation, cystitis, '
      'diarrhoea, discharge, dog bite, erectile dysfunction, fistula, flatulence, Fuchs dystrophy, '
      'gonorrhoea, haemorrhoids, herpes, HIV, impotence, itch, leprosy, mental retardation, '
      'miscarriage, piles, premature ejaculation, scabies, schizophrenia, shingles, shit jwar, '
      'shit pitta, Shit-pitta, shivering, spastic colon, stutter, syphilis, thrush, Tourette, '
      'warts',
  'medicines and what is in them':
      'Aspergillus niger, assay, bastard myrobalan, bastard saffron, bastard teak, bitter gourd, '
      'blackcurrant, cassia, cocktail, condom, '
      'Diclofenac SR 100 retard, finasteride, Fucidin, fucoidan, fusidic acid, glutamine, '
      'lubricant gel, niger seed oil, Nigella sativa, potassium, sachet, shiitake, Shilajit, '
      'shit pitta bhanjan ras, sildenafil, skin prick test, suppository, Viagra, waxing strips',
  'Hindi with Latin letters':
      'arandi ka tel, bawasir, chutki, chutney, chuttiya, dast, gaanth, gandh, gandhak, gandmala, '
      'garmi ki chhutiya, garmi ki chhuttiya, gund, harad, haram, It is haram!, jhaad, kutta kata, '
      'latrine, peshab, rendi oil, sharir, stan, tatti nahi hui',
  'Bengali with Latin letters': 'shiter cream, shit er din, shitkale thot fate',
  'Kannada and Telugu with Latin letters': 'gandu maguvige olleyadu, dayachesi randi',
  'places and names':
      'Bhosari, Cockburn, Dr. Bhosale, Dr. Chutia, Dr. Dick, Dr. Fuke, Dr. Gandhi, Dr. Randhir, '
      'Dr. Shital Shitole, Dr. Wankhede, Kunti, Lund, Nigar, Nigeria, Scunthorpe, Shiites, Sussex',
  'signs': '****, 5* for this, Shi. T., as/shole',
};

/// All text in [value], whatever it is a part of.
Iterable<String> _textsIn(Object? value) => switch (value) {
  final String text => [text],
  final Map<Object?, Object?> map => map.values.expand(_textsIn),
  final Iterable<Object?> all => all.expand(_textsIn),
  _ => const [],
};

void main() {
  group('a rude word', () {
    test('is found in English and in Hindi, wherever it stands', () {
      for (final text in [
        'shit',
        'What a bastard.',
        'Bullshit, does not work',
        'These people are assholes!',
        'Fucking expensive',
        'the rider is a chutiya',
        'Harami log hain sab',
        'saale bhenchod',
        'Good tablets.\nBad shop, gaandu',
      ]) {
        expect(hasRudeWord(text), isTrue, reason: text);
      }
    });

    test('is found with capitals, more letters or signs in it', () {
      for (final text in [
        'SHIT',
        'ShIt',
        'shiiiiit',
        'fuuuck',
        'gaaaandu',
        'sh1t',
        'sh!t!',
        'f*ck',
        r'a$$hole',
        'b@stard',
        'wh0re',
        'fu\u200Dck',
      ]) {
        expect(hasRudeWord(text), isTrue, reason: text);
      }
    });

    test('is not found in words that only look like one', () {
      _harmless.forEach((what, words) {
        for (final text in words.split(', ')) {
          expect(hasRudeWord(text), isFalse, reason: '$text, $what');
          expect(hasRudeWord(text.toUpperCase()), isFalse, reason: '$text, $what');
        }
      });
    });

    test('is not found in the name of a person, which is written like one', () {
      for (final text in ['Dr. Shit', 'Dr. Ashok K. Shit prescribed it', 'Shri Chutiya']) {
        expect(hasRudeWord(text), isFalse, reason: text);
      }
      for (final text in ['The Dr is shit', 'Dr. Rao sells shit', 'Shit, Mr. Rao', 'Total Shit']) {
        expect(hasRudeWord(text), isTrue, reason: text);
      }
    });

    test('is in nothing that the shop sells, or that people type to find it', () {
      final said = {
        for (final c in demoCategories()) ..._textsIn(c.toJson()),
        for (final p in demoProducts(DateTime(2026, 6, 15))) ..._textsIn(p.toJson()),
      };
      expect(said.length, greaterThan(500));
      expect(said.where(hasRudeWord), isEmpty);
      final typed = [for (final b in knownBrands.values) b.name, ...sayings.keys, ...complaints];
      expect(typed.length, greaterThan(900));
      expect(typed.where(hasRudeWord), isEmpty);
    });

    test('is in nothing that people in the demo write', () {
      final world = buildDemoWorld(DateTime(2026, 6, 15, 11));
      final reviews = world.db.all(Col.reviews).map((r) => r.text);
      expect(reviews, isNotEmpty);
      final said = [...reviews, ..._textsIn(demoComments), for (final q in demoQuestions) q.text];
      expect(said.where(hasRudeWord), isEmpty);
    });
  });

  test('a review with a rude word is not taken, and a message is', () async {
    final w = World(), cust = w.as('cust');
    final o = await w.orderAt(OrderStatus.delivered);
    final fault = await w.refuses(
      'bad-input',
      () => cust.reviewProduct('para', stars: 1, text: 'Total bullshit'),
    );
    expect(fault.message, 'Please say it without that word.');
    await cust.reviewProduct('para', stars: 1, text: 'It does not work');
    // Somebody in pain may swear at the pharmacy, which has to hear about it all the same.
    await cust.rateOrder(o.id, shopStars: 1, riderStars: 5, comment: 'My back hurts like shit');
    final chat = await cust.orderChat(o.id);
    await cust.sendMessage(chat.id, text: 'This fucking pain does not stop');
    await cust.openTicket(subject: 'Bullshit', text: 'Where is my order, bastards?');
  });
}
