// Words that have no place in a review, which everybody can read.

import 'text.dart';

/// Whether [text] has a word in it that is only ever there to hurt or to swear. Capitals make no
/// difference, and neither do letters that somebody repeats or swaps for a sign that looks alike.
///
/// The list is short, and a word that can mean something else in a pharmacy is not on it: people
/// have to be able to write about their body, about tablets with "retard" in the name and about the
/// bite of a dog. Only whole words count, so nothing happens to Dr. Shital or to "arandi", which is
/// castor oil.
bool hasRudeWord(String text) =>
    _rude.hasMatch(comparable(text.replaceAll(_families, ' ')).replaceAll(_innocent, ' '));

/// In English, and in Hindi the way people type it with Latin letters. Somebody who speaks the
/// languages around the shop should read it before words are added: "gandu" with a short "a" is a
/// boy in Kannada, and "randi" asks people in Telugu to come in.
const _words =
    'fuck|motherfuck|shit|bullshit|bitch|bastard|asshole|arsehole|dickhead|cunt|whore|slut|wanker|'
    'nigger|nigga|faggot|'
    'madarchod|maderchod|behenchod|behnchod|bhenchod|benchod|bhosdi|bhosdike|bhosadike|chutiya|'
    'chutiye|gaandu|harami|haramzada|haramzade|haramzadi';

/// What is spelled like one of them and means something else: hives and a fever with chills
/// ("shit pitta" and "shit jwar" in Hindi), winter ("shiter" in Bengali), holidays ("chhuttiya" in
/// Hindi), plants like the bastard myrobalan in triphala, and people of a faith.
final _innocent = RegExp(
  r'\bshit(?:[ -]?(?:pitt|j[vw]ar)| ?er\b)|\bch(?:hut+|utt)iya|'
  r'\bbastard (?:myrobalan|teak|saffron)|\bshiites\b',
);

/// Two family names, one from Bengal and one from Assam. They show by the title before them and by
/// their capitals, so "Dr. Ashok Shit" is a person, and "the Dr is shit" is not.
final _families = RegExp(
  r'\b(?:Dr|Doctor|Mr|Mrs|Ms|Shri|Smt)\.? ?(?:[A-Z][\w.]* )*(?:Shit|Chutiya)\b',
);

/// What people put in the place of a letter to get a word past a list like this one.
const _signs = {'a': '@4*', 'e': '3*', 'i': '1!*', 'o': '0*', 's': r'$5', 't': '7', 'u': '*'};

final _rude = () {
  const letter = r'[\p{L}\p{M}\p{N}]';
  final spelled = _words.replaceAllMapped(
    RegExp(r'([a-z])\1*'),
    (run) => '[${run[1]}${_signs[run[1]] ?? ''}]{${run[0]!.length},}',
  );
  // A sign after a word is there for itself: "It is haram!" says something else than "harami".
  const ending = '(?<![!*])(?:s|es|ed|ers?|ing?|y)?';
  return RegExp('(?<!$letter)(?:$spelled)$ending(?!$letter)', unicode: true);
}();
